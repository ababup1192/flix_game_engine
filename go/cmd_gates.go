package main

import (
	"errors"
	"fmt"
	"io/fs"
	"os"
	"os/exec"
	"path/filepath"
	"strconv"
	"strings"
	"time"

	"github.com/ababup1192/flix_game_engine/go/internal/gates"
	"github.com/ababup1192/flix_game_engine/go/internal/testselect"
)

func init() {
	registerEngineOnly("gates", "engine のリポの門の一覧（--files で当たる門・--suite で流す・--check で Makefile との食い違い）", cmdGates)
}

type gateRow struct {
	ID    string   `json:"id"`
	About string   `json:"about"`
	Run   string   `json:"run"`
	Runs  []string `json:"runs"`
	Time  string   `json:"time"`
	From  string   `json:"from"`
}

func rowsOf(list []gates.Gate) []gateRow {
	rows := []gateRow{}
	for _, g := range list {
		rows = append(rows, gateRow{g.ID, g.About, g.Display(), orEmpty(g.Runs), g.Time, g.From})
	}
	return rows
}

func writeRows(out *strings.Builder, list []gates.Gate) {
	for _, g := range list {
		fmt.Fprintf(out, "%-30s %-24s %-7s %s\n    %s\n", g.ID, strings.Join(g.Runs, ","), g.Time, g.Display(), g.About)
	}
}

// argAfter は flag の次の引数（無ければ空）。
func argAfter(args []string, flag string) string {
	for i, a := range args {
		if a == flag && i+1 < len(args) {
			return args[i+1]
		}
	}
	return ""
}

func cmdGates(out, errOut *strings.Builder, rest []string, asJSON bool) int {
	root := repoRoot()
	f, err := gates.Load(root)
	if errors.Is(err, fs.ErrNotExist) {
		errOut.WriteString("[gates] gates.json がありません（engine のリポでだけ使う道具です）\n")
		return 2
	}
	if err != nil {
		return orAbort(errOut, 2, err)
	}
	switch {
	case hasFlag(rest, "--check"):
		facts, err := gates.LoadFacts(root, os.Environ())
		if err != nil {
			return orAbort(errOut, 2, err)
		}
		errs := gates.Check(root, f, facts)
		tracked, links, err := testselect.TrackedAndLinks(root)
		if err != nil {
			return orAbort(errOut, 2, err)
		}
		errs = append(errs, testselect.CheckTable(root, testselect.NewTable(f), facts.TestPkgs, tracked, links)...)
		for _, e := range errs {
			fmt.Fprintf(errOut, "[gates] NG: %s\n", e)
		}
		if len(errs) > 0 {
			errOut.WriteString("[gates] 直すのは根の gates.json（書き方はその note）か Makefile\n")
			return 1
		}
		fmt.Fprintf(out, "[gates] OK: gates.json は Makefile とそろっています（門 %d・suite %d）\n", len(f.Gates), len(f.Suites))
		return 0
	case hasFlag(rest, "--suites"):
		for _, s := range f.Suites {
			what := strings.Join(s.Gates, " → ")
			if s.Select {
				what = "（bin/fge test-select の答え。SINCE=<ref>・GUI=1）"
			}
			if s.Fallback != "" {
				what = "（今は " + s.Fallback + " を流す）"
			}
			fmt.Fprintf(out, "  make verify SUITE=%-9s %s\n      %s\n", s.Name, s.About, what)
		}
		return 0
	case hasFlag(rest, "--suite"), hasFlag(rest, "--run"):
		return runSuite(errOut, root, f, rest)
	}
	all, err := gates.All(root, f)
	if err != nil {
		return orAbort(errOut, 2, err)
	}
	if hasFlag(rest, "--files") {
		var paths []string
		for _, a := range dropJSONFlag(rest) {
			if a != "--files" {
				paths = append(paths, strings.TrimPrefix(a, "./"))
			}
		}
		if len(paths) == 0 {
			errOut.WriteString("usage: bin/fge gates --files <パス…>\n")
			return 2
		}
		var hit []gates.Gate
		for _, g := range all {
			if g.Hits(paths) {
				hit = append(hit, g)
			}
		}
		all = hit
		if !asJSON {
			defer fmt.Fprintf(out, "（パッケージと go の門（select: package・go）は表の packages と go から選ぶので、ここには出ません。下流まで: bin/fge test-select --files %s）\n", strings.Join(paths, " "))
		}
	}
	if asJSON {
		emitJSON(out, rowsOf(all))
		return 0
	}
	writeRows(out, all)
	return 0
}

// runSuite は流す道。出力は流しながら stdout / stderr へ直に書く（長い門の出力を貯めない）。
func runSuite(errOut *strings.Builder, root string, f *gates.File, rest []string) int {
	name := argAfter(rest, "--suite")
	if s, ok := f.FindSuite(name); ok && s.Select {
		return runSelected(errOut, root, f, rest)
	}
	all, err := gates.All(root, f)
	if err != nil {
		return orAbort(errOut, 2, err)
	}
	var list []gates.Gate
	var note string
	if names := argAfter(rest, "--run"); names != "" {
		list = gates.ByMakeNames(all, strings.Fields(names))
	} else if list, note, err = gates.Resolve(f, all, name); err != nil {
		return orAbort(errOut, 2, err)
	}
	var extra []string
	for i, a := range rest {
		if a == "--" {
			extra = rest[i+1:]
			break
		}
	}
	r := newRunner(root, f, all, rest)
	code := r.Run(list, note, extra, hasFlag(rest, "--dry-run"))
	writeReport(r, argAfter(rest, "--report"))
	return code
}

// newRunner はledger（同じ木で緑の門を飛ばす）と並べる数を付けた Runner。
// FRESH=1（環境）か --fresh はledgerを読まずに流し直す。--jobs <数> は同時に流す門の上限。
func newRunner(root string, f *gates.File, all []gates.Gate, rest []string) *gates.Runner {
	r := gates.NewRunner(os.Stdout, os.Stderr, root)
	r.Ledger = gates.NewLedger(root, f.LedgerIgnoresUntracked.Match)
	r.Load = gates.SystemLoad
	r.SetNoReuse(all)
	r.Fresh = hasFlag(rest, "--fresh") || os.Getenv("FRESH") != ""
	r.FailFast = hasFlag(rest, "--fail-fast")
	if n, err := strconv.Atoi(argAfter(rest, "--jobs")); err == nil {
		r.Jobs = n
	}
	return r
}

// writeReport は流した門とledgerから使った門を path へ書く（release-verify の印が読む）。
func writeReport(r *gates.Runner, path string) {
	if path == "" {
		return
	}
	body := "used " + strings.Join(r.UsedIDs(), " ") + "\nran " + strings.Join(r.RanIDs(), " ") + "\n" + tookLines(r.Results)
	_ = os.MkdirAll(filepath.Dir(path), 0o755)
	if err := os.WriteFile(path, []byte(body), 0o644); err != nil {
		fmt.Fprintf(os.Stderr, "[verify] --report を書けません: %v\n", err)
	}
}

// tookLines は流した門の秒と同時に流した本数、前の緑との比（並べて混んだ度合いを次の組の調整の根拠にする）。
// WhyNot: 偽の赤を自動で流し直さない — 並べたせいで落ちたのか門が本当に赤なのかを人が秒の比から読む。
func tookLines(results []gates.Result) string {
	var b strings.Builder
	for _, x := range results {
		if x.Used {
			continue
		}
		fmt.Fprintf(&b, "took %s %ds with=%d", x.ID, int(x.Took.Round(time.Second)/time.Second), max(x.With, 1))
		if x.HasPrev && x.Prev.Secs > 0 {
			fmt.Fprintf(&b, " prev=%ds x%.2f", x.Prev.Secs, x.Took.Seconds()/float64(x.Prev.Secs))
		}
		b.WriteString("\n")
	}
	return b.String()
}

// runSelected は suite affected: test-select の答えを Runner へ渡す。--dry-run は答え（理由つき）を出すだけ。
func runSelected(errOut *strings.Builder, root string, f *gates.File, rest []string) int {
	var opts []string
	var extra []string
	for i, a := range rest {
		if a == "--" {
			extra = rest[i+1:]
			break
		}
		opts = append(opts, a)
	}
	a := parseTestSelectArgs(opts)
	plan, err := buildPlan(root, a)
	if err != nil {
		return orAbort(errOut, 2, err)
	}
	if hasFlag(opts, "--dry-run") {
		var out strings.Builder
		writePlan(&out, plan, a.gui, false)
		os.Stdout.WriteString(out.String())
		return 0
	}
	if len(plan.Run) == 0 {
		os.Stdout.WriteString("[verify] 差分が無いので流す門がありません\n")
		return 0
	}
	var list []gates.Gate
	for _, l := range plan.Run {
		list = append(list, l.Gate())
	}
	note := fmt.Sprintf("[verify] 差分 %d ファイルから門 %d 本を選びました（なぜは make verify SUITE=affected DRY=1・bin/fge test-select --explain）", len(plan.Files), len(list))
	if len(plan.AllBecause) > 0 {
		note += "\n[verify] 全部にしたファイル（安全側）: " + strings.Join(plan.AllBecause, "・")
	}
	all, err := gates.All(root, f)
	if err != nil {
		return orAbort(errOut, 2, err)
	}
	r := newRunner(root, f, all, rest)
	r.NotRun = plan.NotRun(a.gui)
	if !a.isFiles && !r.Fresh {
		useBaseTree(root, a, plan, r, extra)
	}
	code := r.Run(list, note, extra, false)
	writeReport(r, argAfter(rest, "--report"))
	return code
}

// baseTreeCandidates は前の木の候補に見るledgerの木の数。
const baseTreeCandidates = 10

// baseTreeMaxAge より古い緑は前の木から引き継がない。
// WhyNot: 引き継ぎを無期限にしない — 引き継いだ行は元の時刻のまま次の木へ渡るので、木の外の物（bin/flix.jar・lib/cache・fpkg）の変化と
// test-select の表の穴を、別の理由で選ばれた門が拾い直す機会が無くなる。1 日で一度は流し直す。
const baseTreeMaxAge = 24 * time.Hour

// useBaseTree は、ledgerの最近の木のうち今の plan の門の緑を一番多く持つ木（同じ数なら今の木との差が小さい木）を前の木に選び、
// その木からの差で選び直す。前の木で緑だった門は、差で選ばれなければ「済み」（r.Covered）、選ばれれば差の分の引数で流す（r.Narrow）。
// WhyNot: 前の木が今の木の祖先かは見ない — 木どうしの差は rebase で入った他人の変更も含むので、その分の門は差から選ばれる。
// WhyNot: release では使わない — 出す版の確かめは同じ木の緑だけを信じる（runSelected は affected だけの道）。
func useBaseTree(root string, a testSelectArgs, plan *testselect.Plan, r *gates.Runner, extra []string) {
	tree, clean, err := r.Ledger.State()
	if err != nil || !clean {
		return
	}
	greens := map[string]map[string]gates.Entry{}
	for _, e := range r.Ledger.Entries() {
		if time.Since(e.At) > baseTreeMaxAge {
			continue
		}
		if greens[e.Tree] == nil {
			greens[e.Tree] = map[string]gates.Entry{}
		}
		greens[e.Tree][e.Gate+"\t"+e.Args] = e
	}
	keyOf := func(g gates.Gate) string { return g.ID + "\t" + gates.ArgsKey(g.MakeLine(extra), r.Env) }
	base, bestHits, bestDiff := "", 0, -1
	for _, t := range r.Ledger.RecentTrees(baseTreeCandidates) {
		if t == tree {
			continue
		}
		hits := 0
		for _, l := range plan.Run {
			if _, ok := greens[t][keyOf(l.Gate())]; ok {
				hits++
			}
		}
		if hits == 0 {
			continue
		}
		out, err := exec.Command("git", "-C", root, "diff", "--name-only", t, tree).Output()
		if err != nil {
			continue
		}
		diff := strings.Count(string(out), "\n")
		if hits > bestHits || (hits == bestHits && diff < bestDiff) {
			base, bestHits, bestDiff = t, hits, diff
		}
	}
	if base == "" {
		return
	}
	fromBase := a
	fromBase.baseTree = base
	basePlan, err := buildPlanTo(root, fromBase, false)
	if err != nil {
		fmt.Fprintf(os.Stderr, "[verify] 前の木 %.9s からの差を選べないので、前の木の緑は使いません: %v\n", base, err)
		return
	}
	again := map[string]gates.Gate{}
	againMake := map[string]bool{}
	for _, l := range basePlan.Run {
		again[l.ID] = l.Gate()
		againMake[l.Make] = true
	}
	r.Covered, r.Narrow, r.BaseTree, r.CoveredFor = map[string]gates.Entry{}, map[string]gates.Gate{}, base, tree
	for _, l := range plan.Run {
		g := l.Gate()
		e, ok := greens[base][keyOf(g)]
		if !ok {
			continue
		}
		ng, selected := again[g.ID]
		switch {
		// WhyNot: 前の木からの差で同じ make の口を選んだ門があれば、covers で落ちた側でも「選ばれた」と数える — 落とした側を済みにすると、その口を誰も流さない。
		case !selected && againMake[g.Make]:
		case !selected:
			r.Covered[g.ID] = e
		case gates.ShellLine(ng.MakeLine(extra)) != gates.ShellLine(g.MakeLine(extra)):
			r.Narrow[g.ID] = ng
		}
	}
	if len(r.Covered)+len(r.Narrow) > 0 {
		fmt.Fprintf(os.Stdout, "[verify] 前の木 %.9s（差 %d ファイル）で緑だった門: 済みにする %d 本・差の分だけ流す %d 本\n", base, bestDiff, len(r.Covered), len(r.Narrow))
	}
}
