// Package tapecheck は tape の頁を本物の Chrome（GPU オフ）で開き、表（Cases・UISuites）の確かめを流す門（bin/fge tape check）。
package tapecheck

import (
	"encoding/json"
	"fmt"
	"io"
	"net/http"
	"os"
	"path/filepath"
	"reflect"
	"sort"
	"strings"
	"sync"
	"time"

	"github.com/ababup1192/flix_game_engine/go/internal/cdp"
)

// chromeJobs は同時に起こす Chrome の数。
// WhyNot: view の数だけ並べない。混んだ機械で Chrome を何十も起こすと rAF が遅れ、待ちの timeout で偽の赤が出る。
const chromeJobs = 3

// chunkRows は 1 つの Chrome に任せる行の数の上限。
const chunkRows = 25

// job は表の 1 行（Case でも uiCase でも）を流す形。
type job struct {
	name, was string
	v         view
	run       func(r *runner, f *fixtures) error
}

// Run は bin/fge tape check。root は engine の root。--dry は Chrome を起こさず、表と fixture と頁の組み立てだけを確かめる。
func Run(root string, args []string, stdout, stderr io.Writer) int {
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
	if err := validate(Cases, UISuites); err != nil {
		fmt.Fprintln(stderr, "tape check:", err)
		return 1
	}
	// 置き場は gates.json の writes（build/tape-check）の下。
	parent := filepath.Join(root, "build", "tape-check")
	if err := os.MkdirAll(parent, 0o755); err != nil {
		fmt.Fprintln(stderr, err)
		return 1
	}
	work, err := os.MkdirTemp(parent, "run-")
	if err != nil {
		fmt.Fprintln(stderr, err)
		return 1
	}
	defer os.RemoveAll(work)
	f := newFixtures(root, work)
	defer f.close()
	names := neededFixtures(Cases, UISuites)
	if dry {
		names = append(names, knownFixtures()...)
	}
	t0 := time.Now()
	if err := f.build(names); err != nil {
		fmt.Fprintln(stderr, "tape check:", err)
		return 1
	}
	fmt.Fprintf(stdout, "fixture %d 個を組んだ（%.1f 秒）\n", len(dedup(names)), time.Since(t0).Seconds())
	jobs := jobsOf(Cases, UISuites)
	if dry {
		return dryRun(stdout, stderr, f)
	}
	if err := checkRealFFmpeg(f); err != nil {
		fmt.Fprintln(stderr, "tape check: 本物の ffmpeg:", err)
		return 1
	}
	return runAll(stdout, stderr, f, jobs)
}

func dedup(names []string) []string {
	seen := map[string]bool{}
	var out []string
	for _, n := range names {
		if !seen[n] {
			seen[n] = true
			out = append(out, n)
		}
	}
	return out
}

func validate(cases []Case, suites []uiSuite) error {
	seen := map[string]bool{}
	checkView := func(name string, v view) error {
		if v.w <= 0 || v.h <= 0 {
			return fmt.Errorf("%s: view の大きさが 0", name)
		}
		return nil
	}
	checkPlace := func(name, fixture, page string) error {
		if !validFixture(fixture) {
			return fmt.Errorf("%s: 未知の Fixture %q", name, fixture)
		}
		for _, p := range fixturePages(fixture) {
			if p == page {
				return nil
			}
		}
		return fmt.Errorf("%s: Fixture %q に Page %q は無い", name, fixture, page)
	}
	for _, c := range cases {
		if seen[c.Name] {
			return fmt.Errorf("同じ名前の確かめが 2 つ: %s", c.Name)
		}
		seen[c.Name] = true
		if err := checkView(c.Name, c.View); err != nil {
			return err
		}
		if err := checkPlace(c.Name, c.Fixture, c.Page); err != nil {
			return err
		}
		if c.Open != openLoad && c.Open != openPlain && c.Open != openBare {
			return fmt.Errorf("%s: 未知の Open %q", c.Name, c.Open)
		}
		if !strings.HasPrefix(c.URL, "/") {
			return fmt.Errorf("%s: URL は / で始める: %q", c.Name, c.URL)
		}
		for _, s := range c.Steps {
			n := 0
			for _, set := range []bool{s.Eval != "", s.Wait != "", s.Reload} {
				if set {
					n++
				}
			}
			if n != 1 {
				return fmt.Errorf("%s: Step は Eval・Wait・Reload のどれか 1 つ", c.Name)
			}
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
	for _, s := range suites {
		if err := checkPlace(s.Name, s.Fixture, s.Page); err != nil {
			return err
		}
		// WhyNot: 名前の重なりは suite の中で見る。t.Run の名前が重なると片方が #01 になって読めない。
		inSuite := map[string]bool{}
		for _, c := range s.Cases {
			if inSuite[c.name] {
				return fmt.Errorf("%s: 同じ名前の確かめが 2 つ: %s", s.Name, c.name)
			}
			inSuite[c.name] = true
			if c.check == "" {
				return fmt.Errorf("%s/%s: check が空", s.Name, c.name)
			}
			if err := checkView(s.Name+"/"+c.name, c.v); err != nil {
				return err
			}
		}
	}
	return nil
}

func neededFixtures(cases []Case, suites []uiSuite) []string {
	var names []string
	for _, c := range cases {
		names = append(names, c.Fixture)
	}
	for _, s := range suites {
		names = append(names, s.Fixture)
	}
	return dedup(names)
}

// jobsOf は表を流す順の行にする。
func jobsOf(cases []Case, suites []uiSuite) []job {
	var jobs []job
	for _, c := range cases {
		jobs = append(jobs, job{name: c.Name, was: c.Was, v: c.View, run: func(r *runner, f *fixtures) error { return runCase(r, f, c) }})
	}
	for _, s := range suites {
		for _, c := range s.Cases {
			jobs = append(jobs, job{name: s.Name + " / " + c.name, v: c.v, run: func(r *runner, f *fixtures) error {
				return r.runUICase(f.origin(s.Fixture, s.Page), s.url(), c)
			}})
		}
	}
	return jobs
}

// dryRun は Chrome を起こさず、各確かめの URL を頁として取れ、頁が組めた印（pageMarker）を含むことまで見る。
func dryRun(stdout, stderr io.Writer, f *fixtures) int {
	bad, n := 0, 0
	each := func(name, fixture, page, url string, v view) {
		n++
		got, err := fetch(f.origin(fixture, page) + strings.SplitN(url, "#", 2)[0])
		switch {
		case err != nil:
			fmt.Fprintf(stderr, "NG %s: %v\n", name, err)
			bad++
		case !strings.Contains(got, pageMarker(fixture)):
			fmt.Fprintf(stderr, "NG %s: 頁に %s が無い\n", name, pageMarker(fixture))
			bad++
		default:
			fmt.Fprintf(stdout, "ok  %dx%d %s  %s\n", v.w, v.h, url, name)
		}
	}
	for _, c := range Cases {
		each(c.Name, c.Fixture, c.Page, c.URL, c.View)
	}
	for _, s := range UISuites {
		for _, c := range s.Cases {
			each(s.Name+" / "+c.name, s.Fixture, s.Page, s.url(), c.v)
		}
	}
	if bad > 0 {
		return 1
	}
	fmt.Fprintf(stdout, "dry: %d 行の頁を組み立てられた（Chrome は起こしていない）\n", n)
	return 0
}

// pageMarker は fixture の頁が組めた印の字。tape の頁は TAPE、fingers の頁は自分が立てる旗。
func pageMarker(fixture string) string {
	if fixture == fixFingers {
		return "fgeFingersReady"
	}
	return "TAPE"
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

// runAll は view ごとの行を chunkRows ずつの組にし、組ごとに goroutine を 1 つ立て（同時に chromeJobs まで）、その中で Chrome を 1 つ使い回して表の順に流す。
func runAll(stdout, stderr io.Writer, f *fixtures, jobs []job) int {
	byView := map[view][]job{}
	var order []view
	for _, j := range jobs {
		if _, ok := byView[j.v]; !ok {
			order = append(order, j.v)
		}
		byView[j.v] = append(byView[j.v], j)
	}
	// 行の多い view から起こす（最後に長い view が 1 つ残って全体が延びない）。
	sort.SliceStable(order, func(a, b int) bool { return len(byView[order[a]]) > len(byView[order[b]]) })
	// WhyNot: 1 つの view を 1 つの Chrome に全部任せない。行の多い view（desktop・phone）が最後まで 1 つ残り、他の Chrome が遊ぶ。
	type unit struct {
		v    view
		jobs []job
	}
	var units []unit
	for _, v := range order {
		js := byView[v]
		n := (len(js) + chunkRows - 1) / chunkRows
		for i := 0; i < n; i++ {
			units = append(units, unit{v, js[i*len(js)/n : (i+1)*len(js)/n]})
		}
	}
	var (
		mu      sync.Mutex
		wg      sync.WaitGroup
		red     int
		started = make(chan struct{}, chromeJobs)
	)
	t0 := time.Now()
	for _, u := range units {
		v := u.v
		wg.Add(1)
		started <- struct{}{}
		go func() {
			defer wg.Done()
			defer func() { <-started }()
			r := newRunner()
			defer r.close()
			vt := time.Now()
			for _, j := range u.jobs {
				t := time.Now()
				err := j.run(r, f)
				mu.Lock()
				if err != nil {
					red++
					fmt.Fprintf(stderr, "NG %s（%s）: %v\n", j.name, j.was, err)
				} else {
					fmt.Fprintf(stdout, "ok  %dx%d %.1fs %s\n", v.w, v.h, time.Since(t).Seconds(), j.name)
				}
				mu.Unlock()
			}
			mu.Lock()
			fmt.Fprintf(stdout, "view %dx%d: %d 行 %.1f 秒\n", v.w, v.h, len(u.jobs), time.Since(vt).Seconds())
			mu.Unlock()
		}()
	}
	wg.Wait()
	if red > 0 {
		fmt.Fprintf(stderr, "tape check: %d / %d 行が赤\n", red, len(jobs))
		return 1
	}
	fmt.Fprintf(stdout, "tape check: %d 行が緑（%.1f 秒）\n", len(jobs), time.Since(t0).Seconds())
	return 0
}

func runCase(r *runner, f *fixtures, c Case) error {
	return r.run(row{view: c.View, url: f.origin(c.Fixture, c.Page) + c.URL, open: c.Open, init: c.Init}, func(p *cdp.Page) error {
		for _, s := range c.Steps {
			switch {
			case s.Eval != "":
				if err := p.Eval(s.Eval, nil); err != nil {
					return err
				}
			case s.Wait != "":
				if err := p.WaitFor(s.Wait, 30*time.Second); err != nil {
					return err
				}
			case s.Reload:
				if err := reload(p, f.origin(c.Fixture, c.Page)+c.URL); err != nil {
					return err
				}
			}
		}
		if c.Expect.Op == "true" {
			if err := p.WaitFor(c.Expect.Expr, 30*time.Second); err != nil {
				return fmt.Errorf("%s が偽", c.Expect.Expr)
			}
			return nil
		}
		var got any
		if err := p.Eval(c.Expect.Expr, &got); err != nil {
			return err
		}
		return compare(got, c.Expect)
	})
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
		lo, hi := r[0].(float64), r[1].(float64)
		if f < lo || f > hi {
			return fmt.Errorf("got %v（want %v〜%v）", f, lo, hi)
		}
	}
	return nil
}
