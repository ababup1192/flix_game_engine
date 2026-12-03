// Package texfetch は、取り先（Poly Haven・ambientCG）から PBR の絵の組を取ってきて、teximport に渡すだけの薄い差し込み口。
//
// 取り先ごとの違い（API の形・名前・規約の記録）は取り先のファイル（polyhaven.go・ambientcg.go）に閉じ、
// 絵の選び方・チャンネルの詰め方・出典の書き出しは teximport が持つ。取り先を足すには Source を 1 つ書いて sources に入れる。
package texfetch

import (
	"fmt"
	"io"
	"net/http"
	"path/filepath"
	"regexp"
	"sort"
	"strconv"
	"strings"
	"time"

	"github.com/ababup1192/flix_game_engine/go/internal/teximport"
)

// WhyNot: 人の名前・メール・プロジェクト名は名乗らない（汎用の名前だけ）。
const userAgent = "flix-game-engine-texture-fetch"

// Getter は URL の中身を取る。試験はこれを差し替えてネットに出ない。
type Getter func(url string) ([]byte, error)

// Deps は外へ出る所。
type Deps struct {
	Get Getter
	Now func() time.Time
}

// HTTPGetter は net/http で取る既定の Getter。
func HTTPGetter() Getter {
	client := &http.Client{
		Timeout: 5 * time.Minute,
		// https 以外へのリダイレクトにはついて行かない（取り先が http へ誘導しても平文で取らない）。
		// WhyNot: 試験の httptest は http なので、最初のリクエストの URL には掛けない。
		CheckRedirect: func(req *http.Request, via []*http.Request) error {
			if req.URL.Scheme != "https" {
				return fmt.Errorf("https 以外へのリダイレクト %s には従わない", req.URL)
			}
			if len(via) >= 10 {
				return fmt.Errorf("リダイレクトが多すぎる")
			}
			return nil
		},
	}
	return func(url string) ([]byte, error) {
		req, err := http.NewRequest("GET", url, nil)
		if err != nil {
			return nil, err
		}
		req.Header.Set("User-Agent", userAgent)
		resp, err := client.Do(req)
		if err != nil {
			return nil, err
		}
		defer resp.Body.Close()
		if resp.StatusCode != http.StatusOK {
			return nil, fmt.Errorf("%s: HTTP %d", url, resp.StatusCode)
		}
		return io.ReadAll(resp.Body)
	}
}

// RemoteFile は取り先が配る絵 1 つ。Name は teximport が役を当てる名前（拡張子付き）。
type RemoteFile struct {
	Name string
	URL  string
	MD5  string
}

// Remote は取り先が 1 つの材質について答えた物。
// Files は絵を 1 枚ずつ配る取り先、Archive は zip 1 つで配る取り先の URL（どちらか一方）。
type Remote struct {
	Meta    teximport.Meta
	Files   []RemoteFile
	Archive string
}

// Source は取り先。
type Source interface {
	// Plan は API で id の材質の出典と配布物を引く（絵そのものは落とさない）。
	Plan(get Getter, id, res string) (Remote, error)
}

// 取り先の表。
var sources = map[string]Source{
	"polyhaven": polyHaven{},
	"ambientcg": ambientCG{},
}

// SourceNames は対応している取り先の名前。
func SourceNames() []string {
	names := make([]string, 0, len(sources))
	for n := range sources {
		names = append(names, n)
	}
	sort.Strings(names)
	return names
}

type options struct {
	provider string
	id       string
	res      string
	out      string
	credits  string
	force    bool
}

// maxResK は --force なしで取れる大きさの上限（k）。
const maxResK = 4

var (
	idRe  = regexp.MustCompile(`^[A-Za-z0-9_]+$`)
	resRe = regexp.MustCompile(`^[0-9]+[kK]$`)
)

// Usage は引数の誤りの時に出す使い方。
const Usage = `使い方: bin/fge texture-fetch <取り先>:<id> [--res 1k|2k] [--out <dir>] [--credits <CREDITS.md>] [--force]
  --out・--credits が無ければゲームの根（flix.toml のある所）の assets/textures/<id> と CREDITS.md（根が無ければ止める）。--res は 4k まで（超えるなら --force）
  取り先: polyhaven・ambientcg（例 polyhaven:rock_boulder_dry・ambientcg:Rock030）
  取り先が対応していない物や、手で落とした zip・フォルダは bin/fge texture-import <フォルダか zip>`

func parseArgs(args []string) (options, error) {
	o := options{res: "1k"}
	spec := ""
	for i := 0; i < len(args); i++ {
		a := args[i]
		next := func() (string, error) {
			if i+1 >= len(args) {
				return "", fmt.Errorf("%s の値が無い", a)
			}
			i++
			return args[i], nil
		}
		var err error
		switch a {
		case "--res":
			o.res, err = next()
		case "--out":
			o.out, err = next()
		case "--credits":
			o.credits, err = next()
		case "--force":
			o.force = true
		default:
			if strings.HasPrefix(a, "-") || spec != "" {
				return o, fmt.Errorf("分からない引数 %q", a)
			}
			spec = a
		}
		if err != nil {
			return o, err
		}
	}
	provider, id, ok := strings.Cut(spec, ":")
	if !ok || id == "" {
		return o, fmt.Errorf("<取り先>:<id> の形で渡す")
	}
	o.provider = strings.ToLower(provider)
	if _, ok := sources[o.provider]; !ok {
		return o, fmt.Errorf("取り先 %q は未対応（対応: %s）。手で落とした物は texture-import で取り込める", provider, strings.Join(SourceNames(), "・"))
	}
	if !idRe.MatchString(id) {
		return o, fmt.Errorf("id %q は英数字・_ だけ", id)
	}
	if !resRe.MatchString(o.res) {
		return o, fmt.Errorf("--res %q は 1k・2k のような形で渡す", o.res)
	}
	o.id = id
	o.res = strings.ToLower(o.res)
	if n, _ := strconv.Atoi(strings.TrimSuffix(o.res, "k")); n > maxResK && !o.force {
		return o, fmt.Errorf("--res %s は %dk を超える（GB 級の zip になる。取るなら --force）", o.res, maxResK)
	}
	var pathsOK bool
	if o.out, o.credits, pathsOK = teximport.DefaultPaths(o.out, o.credits, strings.ToLower(id)); !pathsOK {
		return o, fmt.Errorf("--out と --credits を渡す（ゲームの根 flix.toml が見つからないので、今いるフォルダには書かない）")
	}
	return o, nil
}

// Run は texture-fetch の本体。終了コードを返す。
func Run(args []string, out, errOut io.Writer, d Deps) int {
	o, err := parseArgs(args)
	if err != nil {
		fmt.Fprintf(errOut, "texture-fetch: %v\n%s\n", err, Usage)
		return 2
	}
	if err := fetch(o, out, d); err != nil {
		fmt.Fprintf(errOut, "texture-fetch: %v\n", err)
		return 1
	}
	return 0
}

func fetch(o options, out io.Writer, d Deps) error {
	remote, err := sources[o.provider].Plan(d.Get, o.id, o.res)
	if err != nil {
		return err
	}
	remote.Meta.Provider = o.provider
	remote.Meta.ID = o.id
	remote.Meta.Res = o.res
	remote.Meta.FetchedAt = d.Now().Format("2006-01-02")

	var files []teximport.File
	if remote.Archive != "" {
		if prev, ok := teximport.ReadSource(filepath.Join(o.out, "source.json")); ok && !o.force && unchangedArchive(prev, o, remote) {
			return skipped(out, o.out)
		}
		zipBytes, err := d.Get(remote.Archive)
		if err != nil {
			return err
		}
		files, err = teximport.LoadZipBytes(zipBytes)
		if err != nil {
			return err
		}
		remote.Meta.ArchiveURL = remote.Archive
	} else {
		byName := map[string]RemoteFile{}
		names := make([]string, len(remote.Files))
		for i, f := range remote.Files {
			byName[f.Name] = f
			names[i] = f.Name
		}
		sel, err := teximport.Select(names)
		if err != nil {
			return err
		}
		if prev, ok := teximport.ReadSource(filepath.Join(o.out, "source.json")); ok && !o.force && unchangedFiles(prev, o, sel, byName) {
			return skipped(out, o.out)
		}
		remote.Meta.Remote = map[string]teximport.Remote{}
		for _, f := range remote.Files {
			remote.Meta.Remote[f.Name] = teximport.Remote{URL: f.URL, MD5: f.MD5}
			rf := f
			files = append(files, teximport.File{Name: rf.Name, Read: func() ([]byte, error) { return download(d.Get, rf) }})
		}
	}

	res, err := teximport.Import(files, teximport.Options{OutDir: o.out, CreditsPath: o.credits, AllowLarge: o.force}, remote.Meta)
	if err != nil {
		return err
	}
	s := res.Source
	fmt.Fprintf(out, "%s: albedo.png・normal.png・orm.png・source.json を書いた（%s:%s・%s）\n", o.out, o.provider, o.id, o.res)
	fmt.Fprintf(out, "  %s\n  %s\n", s.Packing, s.NormalConvention)
	fmt.Fprintf(out, "  出典: %s に 1 行足した（%s・%s）\n", o.credits, s.License, s.Page)
	for _, c := range res.Choices {
		fmt.Fprintf(out, "  選んだ絵: %s\n", c)
	}
	for _, w := range res.Warnings {
		fmt.Fprintf(out, "  注意: %s\n", w)
	}
	fmt.Fprint(out, teximport.Snippet(o.out))
	return nil
}

func skipped(out io.Writer, dir string) error {
	fmt.Fprintf(out, "%s: 取り先の元のファイルが前と同じなので取りに行かない（--force で取り直す）\n", dir)
	fmt.Fprint(out, teximport.Snippet(dir))
	return nil
}

func download(get Getter, f RemoteFile) ([]byte, error) {
	b, err := get(f.URL)
	if err != nil {
		return nil, err
	}
	if f.MD5 != "" {
		if got := md5Hex(b); got != f.MD5 {
			return nil, fmt.Errorf("%s の md5 が API の答えと違う（途中で切れた可能性。もう一度）", f.URL)
		}
	}
	return b, nil
}

func sameIdentity(prev teximport.Source, o options) bool {
	return prev.Provider == o.provider && prev.ID == o.id && prev.Res == o.res && teximport.OutputsIntact(o.out, prev)
}

func unchangedFiles(prev teximport.Source, o options, sel teximport.Selection, by map[string]RemoteFile) bool {
	if !sameIdentity(prev, o) || len(prev.Files) != len(sel.Picks) {
		return false
	}
	for i, p := range sel.Picks {
		f := prev.Files[i]
		r := by[p.Name]
		if f.Role != p.Role || f.Name != p.Name || f.URL != r.URL || f.MD5 != r.MD5 {
			return false
		}
	}
	return true
}

// WhyNot: zip 1 つで配る取り先は md5 を答えないので、zip の URL が同じかだけで見る（中身の差し替えは --force）。
func unchangedArchive(prev teximport.Source, o options, r Remote) bool {
	if !sameIdentity(prev, o) || len(prev.Files) == 0 {
		return false
	}
	for _, f := range prev.Files {
		if f.URL != r.Archive {
			return false
		}
	}
	return true
}
