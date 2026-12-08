package precommit

// precommit --early — commit の前に、作業ツリーで変えた .flix へ門の検査（速い Go の物）を先に流す。
//
// WhyNot: 子の検査の出力を整形しない。畳み方（行数・字数の上限）は読む側（hooks の checknudge）が持つ。
// WhyNot: project.json の precommit・Makefile の precommit-local・docs-sync は流さない。JVM と make を起こさず、速さを保つため。
// WhyNot: build/precommit.log へ止めなかった検査の出力を書かない。commit の門が最後に書いた物を上書きしてしまうため。

import (
	"encoding/json"
	"fmt"
	"io"
	"os/exec"
	"regexp"
	"strings"
	"time"

	"github.com/ababup1192/flix_game_engine/go/internal/diffadded"
	"github.com/ababup1192/flix_game_engine/go/internal/pxlib"
)

// earlyDiffBase は quadratic・view-perf（pass none）へ渡す --diff-base の版。
const earlyDiffBase = "HEAD"

// earlyDefaultIDs は early 欄が 1 つも無い古い precommit.json（配った写し）で early とみなす検査の id。
// engine-upgrade で写しが更新されたら、欄が優先される。
var earlyDefaultIDs = []string{"value-discard", "forbid", "quadratic", "view-perf", "doc-refs", "flix-reserved", "state-shape"}

// EarlyChecks は --early で流す検査（並びは checks のまま）。
func (r *Rules) EarlyChecks() []Check {
	declared := false
	for _, c := range r.Checks {
		if c.Early != nil {
			declared = true
		}
	}
	var out []Check
	for _, c := range r.Checks {
		switch {
		case declared && c.Early != nil && *c.Early:
			out = append(out, c)
		case !declared && containsPath(earlyDefaultIDs, c.ID):
			out = append(out, c)
		}
	}
	return out
}

// EarlyStop は止めた検査 1 本（forbid は規則の id ごとに分ける）。
type EarlyStop struct {
	ID    string   `json:"id"`
	Count int      `json:"count"`
	Sites []string `json:"sites"`
	Hint  string   `json:"hint"`
}

// EarlyReport は --early --json の出力。
type EarlyReport struct {
	Stops   []EarlyStop `json:"stops"`
	Seconds float64     `json:"seconds"`
	// Notes は検査が飛ばした知らせ（古い索引で view-perf を飛ばした、など）。止めた物ではない。
	Notes []string `json:"notes,omitempty"`
	// Files は見た .flix などの数。
	Files int `json:"files"`
}

// changedFiles は HEAD との差にある物と追跡外の物（作業ツリーで変えた全部）。
func (r *runner) changedFiles() []string {
	seen := map[string]bool{}
	var out []string
	base := diffadded.ResolveBase(r.root, earlyDiffBase)
	for _, args := range [][]string{
		{"diff", base, "--name-only", "--diff-filter=ACMR", "-z"},
		{"ls-files", "--others", "--exclude-standard", "-z"},
	} {
		b, err := exec.Command("git", append([]string{"-C", r.root}, args...)...).Output()
		if err != nil {
			continue
		}
		for _, p := range strings.Split(string(b), "\x00") {
			if p != "" && !seen[p] && !pxlib.InTestdata(p) {
				seen[p] = true
				out = append(out, p)
			}
		}
	}
	return out
}

func (r *runner) earlyFiles() []string {
	if args := r.opts.Args; len(args) > 1 && args[0] == "--files" {
		return r.splitFiles(args[1:])
	}
	return r.changedFiles()
}

// runEarly は early の検査を流し、止めた物を書く。止めた物があれば 1。
func (r *runner) runEarly() int {
	start := time.Now()
	files := r.earlyFiles()
	for _, c := range r.rules.EarlyChecks() {
		matched := selectPaths(files, c.When)
		if len(matched) == 0 {
			continue
		}
		args := append([]string{}, c.Flags...)
		if c.Pass == "none" {
			// WhyNot: --no-refresh を付けない — 書いた直後の .flix は必ず索引より新しく、付けると view-perf が毎回飛ぶ。
			// 作り直しの JVM は、足した行に規則の関数名が出た時だけ起きる。
			args = append(args, "--diff-base", earlyDiffBase)
		}
		args = append(args, matched...)
		if _, err := r.runLint(c, args); err != nil {
			r.stops = append(r.stops, section{c.ID, 2, err.Error() + "\n"})
		}
	}
	rep := EarlyReport{Stops: []EarlyStop{}, Seconds: time.Since(start).Seconds(), Files: len(files)}
	for _, s := range r.stops {
		rep.Stops = append(rep.Stops, earlyStopsOf(s)...)
	}
	for _, q := range r.quiet {
		for _, l := range strings.Split(q.body, "\n") {
			if strings.Contains(l, "飛ばしました") {
				rep.Notes = append(rep.Notes, headPrefix.ReplaceAllString(strings.TrimSpace(l), ""))
			}
		}
	}
	if r.opts.JSON {
		data, _ := json.Marshal(rep)
		fmt.Fprintln(r.opts.Stdout, string(data))
	} else {
		writeEarlyText(r.opts.Stdout, r.stops)
	}
	if len(r.stops) > 0 {
		return 1
	}
	return 0
}

func writeEarlyText(w io.Writer, stops []section) {
	if len(stops) == 0 {
		fmt.Fprintln(w, "[early] 止める当たりは 0 件")
		return
	}
	for _, s := range stops {
		fmt.Fprintf(w, "── %s\n%s", s.id, strings.TrimRight(s.body, "\n")+"\n")
	}
}

var (
	// siteLine は検査の 1 件の頭（`!! path:行 …` か `path:行: …`）。
	siteLine = regexp.MustCompile(`^(?:!! )?(\S+?\.[A-Za-z]+):(\d+)\b`)
	// forbidRule は forbid の当たりの規則 id（`!! path:行 [id] コード`）。
	forbidRule = regexp.MustCompile(`^!! \S+?:\d+ \[([a-z0-9-]+)\]`)
	// headPrefix は検査の見出しの `[lint-xxx] `。
	headPrefix = regexp.MustCompile(`^\[[a-z0-9-]+\] `)
	// countPrefix は見出しの `N 件。` 。
	countPrefix = regexp.MustCompile(`^\d+ 件。`)
)

// earlyStopsOf は止めた検査の出力を、規則 id・件数・場所・直し方 1 行へ縮める。
func earlyStopsOf(s section) []EarlyStop {
	var order []string
	by := map[string]*EarlyStop{}
	cur := ""
	get := func(id string) *EarlyStop {
		if by[id] == nil {
			by[id] = &EarlyStop{ID: id, Sites: []string{}}
			order = append(order, id)
		}
		return by[id]
	}
	var firstText string
	fixText := false
	for _, raw := range strings.Split(s.body, "\n") {
		l := strings.TrimSpace(raw)
		if l == "" {
			continue
		}
		if m := siteLine.FindStringSubmatch(l); m != nil {
			id := s.id
			if f := forbidRule.FindStringSubmatch(l); f != nil {
				id = f[1]
			}
			cur = id
			st := get(id)
			st.Count++
			st.Sites = append(st.Sites, m[1]+":"+m[2])
			continue
		}
		if strings.HasPrefix(l, "代わりに:") && cur != "" && by[cur].Hint == "" {
			by[cur].Hint = strings.TrimSpace(strings.TrimPrefix(l, "代わりに:"))
			continue
		}
		if strings.HasPrefix(l, "fix:") {
			if !fixText {
				firstText, fixText = strings.TrimSpace(strings.TrimPrefix(l, "fix:")), true
			}
			continue
		}
		text := countPrefix.ReplaceAllString(headPrefix.ReplaceAllString(l, ""), "")
		if i := strings.Index(text, "代わりに: "); i >= 0 {
			text = text[i+len("代わりに: "):]
			if !fixText {
				firstText, fixText = text, true
			}
		}
		if firstText == "" {
			firstText = text
		}
	}
	if len(order) == 0 {
		st := get(s.id)
		st.Count = 1
		st.Hint = firstText
		return []EarlyStop{*st}
	}
	out := make([]EarlyStop, 0, len(order))
	for _, id := range order {
		st := by[id]
		if st.Hint == "" {
			st.Hint = firstText
		}
		out = append(out, *st)
	}
	return out
}
