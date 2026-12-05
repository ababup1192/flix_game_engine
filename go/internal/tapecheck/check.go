// Package tapecheck は tape の頁を本物の Chrome で開き、表（Cases）の確かめを流す門（bin/fge tape check）。
package tapecheck

import (
	"embed"
	"encoding/json"
	"fmt"
	"io"
	"net/http"
	"net/http/httptest"
	"os"
	"os/exec"
	"path/filepath"
	"reflect"
	"strings"
	"time"

	"github.com/ababup1192/flix_game_engine/go/internal/cdp"
	"github.com/ababup1192/flix_game_engine/go/internal/tape"
)

//go:embed testdata
var testdata embed.FS

// WhyNot: 頁のどの script より先に流す。後だと起動中の例外を拾えず、頁が壊れていても「エラー無し」になる。
const initScript = `
window.__errs = [];
addEventListener("error", e => window.__errs.push("error: " + e.message));
addEventListener("unhandledrejection", e => window.__errs.push("rejection: " + e.reason));
const __ce = console.error; console.error = (...a) => { window.__errs.push("console: " + a.join(" ")); __ce(...a); };
`

type viewSize struct {
	w, h          int
	mobile, touch bool
}

var views = map[string]viewSize{
	"phone":   {375, 667, true, false},
	"desktop": {1440, 900, false, false},
	"tablet":  {820, 1180, true, true},
}

// Run は bin/fge tape check。--dry は Chrome を起こさず、表と fixture と頁の組み立てだけを確かめる。
func Run(args []string, stdout, stderr io.Writer) int {
	dry := false
	for _, a := range args {
		switch a {
		case "--dry":
			dry = true
		default:
			fmt.Fprintln(stderr, "usage: tape check [--dry]")
			return 2
		}
	}
	if err := validate(Cases); err != nil {
		fmt.Fprintln(stderr, "tape check:", err)
		return 1
	}
	root, err := os.MkdirTemp("", "tape-check-")
	if err != nil {
		fmt.Fprintln(stderr, err)
		return 1
	}
	defer os.RemoveAll(root)
	base, err := buildFixtures(root)
	if err != nil {
		fmt.Fprintln(stderr, "tape check:", err)
		return 1
	}
	// WhyNot: 1 つのサーバの下に fixture を並べない。リンクで移った先の location.pathname が /forkGroup/dark/… になり、頁の中の絶対 path の期待が必ず偽になる。
	origins := map[string]string{}
	for name := range base {
		srv := httptest.NewServer(http.FileServer(http.Dir(filepath.Join(root, name))))
		defer srv.Close()
		origins[name] = srv.URL
	}
	if dry {
		return dryRun(stdout, stderr, origins)
	}
	return runAll(stdout, stderr, origins)
}

func validate(cases []Case) error {
	seen := map[string]bool{}
	for _, c := range cases {
		if seen[c.Name] {
			return fmt.Errorf("同じ名前の確かめが 2 つ: %s", c.Name)
		}
		seen[c.Name] = true
		if _, ok := views[c.View]; !ok {
			return fmt.Errorf("%s: 未知の View %q", c.Name, c.View)
		}
		if c.Fixture != forkGroup && c.Fixture != forkSolo {
			return fmt.Errorf("%s: 未知の Fixture %q", c.Name, c.Fixture)
		}
		switch c.Expect.Op {
		case "eq", "has", "suffix", "between", "true":
		default:
			return fmt.Errorf("%s: 未知の Op %q", c.Name, c.Expect.Op)
		}
		if c.Expect.Expr == "" {
			return fmt.Errorf("%s: Expr が空", c.Name)
		}
	}
	return nil
}

// buildFixtures は fixture を root の下に作り、fixture 名ごとの置き場（root からの path の頭）を返す。
// 動画は ffmpeg の試験用の絵（本物の flow の動画は要らない: 頁が読むのは長さとコマだけ）。
func buildFixtures(root string) (map[string]string, error) {
	ff, err := exec.LookPath("ffmpeg")
	if err != nil {
		return nil, fmt.Errorf("ffmpeg が無い: %w", err)
	}
	mp4 := filepath.Join(root, "src.mp4")
	if out, err := exec.Command(ff, "-hide_banner", "-loglevel", "error", "-y", "-f", "lavfi",
		"-i", "testsrc2=size=540x960:rate=30:duration=6.2", "-pix_fmt", "yuv420p", mp4).CombinedOutput(); err != nil {
		return nil, fmt.Errorf("試験の動画を作れない: %v\n%s", err, out)
	}
	base := map[string]string{}
	for _, f := range []struct {
		name  string
		names []string
		picks []int
	}{{forkGroup, []string{"light", "dark"}, []int{0, 1}}, {forkSolo, []string{"solo"}, []int{0}}} {
		dir := filepath.Join(root, f.name)
		if err := writeGame(dir); err != nil {
			return nil, err
		}
		var dirs []string
		for i, n := range f.names {
			d := filepath.Join(dir, n)
			if err := os.MkdirAll(d, 0o755); err != nil {
				return nil, err
			}
			if err := copyFile(mp4, filepath.Join(d, tape.VideoFile)); err != nil {
				return nil, err
			}
			raw, err := forkTape(f.picks[i])
			if err != nil {
				return nil, err
			}
			if err := os.WriteFile(filepath.Join(d, tape.TapeFile), raw, 0o644); err != nil {
				return nil, err
			}
			dirs = append(dirs, d)
		}
		var err error
		if len(dirs) > 1 {
			_, err = tape.BuildGroup(tape.Options{Group: dirs, Commit: "abc1234"}, nil)
		} else {
			_, err = tape.Build(tape.Options{Dir: dirs[0], Commit: "abc1234"})
		}
		if err != nil {
			return nil, fmt.Errorf("%s を組めない: %w", f.name, err)
		}
		base[f.name] = "/" + f.name
	}
	return base, nil
}

func copyFile(src, dst string) error {
	b, err := os.ReadFile(src)
	if err != nil {
		return err
	}
	return os.WriteFile(dst, b, 0o644)
}

// writeGame は dir をゲームのルートにする（project.json と、fork.tape.json の yarn が指すシナリオ）。
func writeGame(dir string) error {
	talk := filepath.Join(dir, "assets", "talk")
	if err := os.MkdirAll(talk, 0o755); err != nil {
		return err
	}
	if err := os.WriteFile(filepath.Join(dir, "project.json"), []byte(`{"title": "灯台守の夜"}`), 0o644); err != nil {
		return err
	}
	yarn, err := testdata.ReadFile("testdata/night.yarn")
	if err != nil {
		return err
	}
	return os.WriteFile(filepath.Join(talk, "night.yarn"), yarn, 0o644)
}

// forkTape は分岐の見本を picked で選んだ物にする。2 つ目（眠る）を選んだテープは、4 秒から Sleep のノードの行が映る。
func forkTape(picked int) ([]byte, error) {
	raw, err := testdata.ReadFile("testdata/fork.tape.json")
	if err != nil {
		return nil, err
	}
	var m map[string]any
	if err := json.Unmarshal(raw, &m); err != nil {
		return nil, err
	}
	m["choices"].([]any)[0].(map[string]any)["picked"] = picked
	if picked == 1 {
		m["lines"].(map[string]any)["22"] = map[string]any{"who": "地の文", "text": "灯台守は眠った", "node": "Sleep"}
		m["timeline"] = []any{[]any{0, nil}, []any{1.5, 3}, []any{2, 4}, []any{3.2, 10}, []any{4, 22}, []any{5.5, nil}}
	}
	return json.Marshal(m)
}

// dryRun は Chrome を起こさず、各確かめの URL を頁として取れ、頁が表の式の使う関数と TAPE を含むことまで見る。
func dryRun(stdout, stderr io.Writer, origins map[string]string) int {
	bad := 0
	for _, c := range Cases {
		url := origins[c.Fixture] + c.URL
		page, err := fetch(strings.SplitN(url, "#", 2)[0])
		switch {
		case err != nil:
			fmt.Fprintf(stderr, "NG %s: %v\n", c.Name, err)
			bad++
		case !strings.Contains(page, "const TAPE") && !strings.Contains(page, "TAPE ="):
			fmt.Fprintf(stderr, "NG %s: 頁に TAPE が無い\n", c.Name)
			bad++
		default:
			v := views[c.View]
			fmt.Fprintf(stdout, "ok  %-4s %dx%d %s  %s\n", c.View, v.w, v.h, c.URL, c.Name)
		}
	}
	if bad > 0 {
		return 1
	}
	fmt.Fprintf(stdout, "dry: %d 本の頁を組み立てられた（Chrome は起こしていない）\n", len(Cases))
	return 0
}

func fetch(url string) (string, error) {
	resp, err := http.Get(url)
	if err != nil {
		return "", err
	}
	defer resp.Body.Close()
	b, _ := io.ReadAll(resp.Body)
	if resp.StatusCode != 200 {
		return "", fmt.Errorf("%s: %d", url, resp.StatusCode)
	}
	return string(b), nil
}

// runAll は view ごとに Chrome を 1 つ起こして使い回し、1 本ごとに頁を開き直す。
// WhyNot: 1 本ごとに Chrome を起こさない — 起動が 3 秒ほどかかり、本数の分だけ門が延びる。
func runAll(stdout, stderr io.Writer, origins map[string]string) int {
	pages := map[string]*cdp.Page{}
	defer func() {
		for _, p := range pages {
			p.Close()
		}
	}()
	red := 0
	for _, c := range Cases {
		p := pages[c.View]
		if p == nil {
			v := views[c.View]
			var err error
			p, err = cdp.OpenPage(cdp.PageOptions{Width: v.w, Height: v.h, Mobile: v.mobile, Touch: v.touch, InitScript: initScript, ExtraArgs: []string{"--disable-gpu"}})
			if err != nil {
				fmt.Fprintln(stderr, "tape check: Chrome を起こせない:", err)
				return 1
			}
			pages[c.View] = p
		}
		t0 := time.Now()
		if err := runCase(p, origins[c.Fixture], c); err != nil {
			fmt.Fprintf(stderr, "NG %s（%s）: %v\n", c.Name, c.Was, err)
			red++
		} else {
			fmt.Fprintf(stdout, "ok  %.1fs %s\n", time.Since(t0).Seconds(), c.Name)
		}
	}
	if red > 0 {
		fmt.Fprintf(stderr, "tape check: %d / %d 本が赤\n", red, len(Cases))
		return 1
	}
	fmt.Fprintf(stdout, "tape check: %d 本が緑\n", len(Cases))
	return 0
}

const loaded = `document.readyState === "complete" && typeof video !== "undefined" && video.readyState >= 1`

func runCase(p *cdp.Page, base string, c Case) error {
	// WhyNot: 前の 1 本の localStorage（注釈・直し）を持ち越さない。同じ origin の頁は同じ鍵を読み、たまたま通る本が出る。
	if err := p.Navigate(base + "/"); err == nil {
		_ = p.Eval(`localStorage.clear(), true`, nil)
	}
	if err := p.Navigate(base + c.URL); err != nil {
		return err
	}
	if err := p.WaitFor(loaded, 30*time.Second); err != nil {
		return err
	}
	for _, s := range c.Steps {
		if s.Eval != "" {
			if err := p.Eval(s.Eval, nil); err != nil {
				return err
			}
		}
		if s.Wait != "" {
			if err := p.WaitFor(s.Wait, 30*time.Second); err != nil {
				return err
			}
		}
	}
	if c.Expect.Op == "true" {
		if err := p.WaitFor(c.Expect.Expr, 30*time.Second); err != nil {
			return fmt.Errorf("%s が偽", c.Expect.Expr)
		}
	} else {
		var got any
		if err := p.Eval(c.Expect.Expr, &got); err != nil {
			return err
		}
		if err := compare(got, c.Expect); err != nil {
			return err
		}
	}
	var errs []string
	if err := p.Eval(`window.__errs`, &errs); err != nil {
		return fmt.Errorf("initScript が流れていない（window.__errs が無い）: %w", err)
	}
	if len(errs) > 0 {
		return fmt.Errorf("console にエラー: %v", errs)
	}
	return nil
}

func compare(got any, e Expect) error {
	switch e.Op {
	case "eq":
		// JSON の数は float64 になるので、Want も JSON を一度通して型をそろえる。
		var want any
		b, _ := json.Marshal(e.Want)
		_ = json.Unmarshal(b, &want)
		if !reflect.DeepEqual(got, want) {
			return fmt.Errorf("got %v（want %v）", got, want)
		}
	case "has", "suffix":
		s, ok := got.(string)
		if !ok {
			return fmt.Errorf("文字列でない: %v", got)
		}
		w := fmt.Sprint(e.Want)
		if (e.Op == "has" && !strings.Contains(s, w)) || (e.Op == "suffix" && !strings.HasSuffix(s, w)) {
			return fmt.Errorf("%s: %q（want %q）", e.Op, s, w)
		}
	case "between":
		f, ok := got.(float64)
		r, rok := e.Want.([]any)
		if !ok || !rok || len(r) != 2 {
			return fmt.Errorf("between は数と [lo, hi]: %v", got)
		}
		if f < r[0].(float64) || f > r[1].(float64) {
			return fmt.Errorf("got %v（want %v〜%v）", f, r[0], r[1])
		}
	}
	return nil
}
