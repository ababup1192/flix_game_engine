package viewperf

// viewperf — 毎コマ通る View の中で、作ると遅い engine の関数を呼んでいないかを見る
// (docs/performance.md の 12 節「3D の View を書く前の表」)。
//
//	fge-go view-perf                       ステージした差分の + 行にある呼び出しだけ (コミット時はこれ)
//	fge-go view-perf --all                 全パッケージの全部 (今あるぶんの一覧)
//	fge-go view-perf [DIR ...]             そのパッケージ (flix.toml のある dir) の全部
//	fge-go view-perf --diff-base REV [path ...]  REV との差で足した行だけ (追跡外の .flix は全行)。path は絞り込み
//	fge-go view-perf --no-refresh ...      古い索引を作り直さず（JVM を起こさず）そのパッケージを飛ばす
//	fge-go view-perf --warn ...            出す物は同じで、終了コードだけ 0 にする
//	fge-go view-perf --root DIR ...        リポジトリのルートを差し替える
//
// 入口は名前でなく構造で決める: Resources.view に渡した式の中の def から、呼び出しの索引
// (bin/fge refactor の spans-resolved.tsv の def-use) を辿って届く def が「毎コマ通る」。
// 字だけでは View の関数名も呼び先の def も当てられない (ほかの mod の同名・use で入れた素の名前)。

import (
	"bufio"
	"encoding/json"
	"fmt"
	"os"
	"os/exec"
	"path/filepath"
	"regexp"
	"sort"
	"strconv"
	"strings"
	"time"

	"github.com/ababup1192/flix_game_engine/go/internal/diffadded"
	"github.com/ababup1192/flix_game_engine/go/internal/pxlib"
)

// RulesPath は規約データの置き場（リポジトリのルートからの相対）。
var RulesPath = filepath.Join("bin", "lint-rules", "view-perf.json")

// LocalPath はゲームが自分の除外だけを置く所（無くてよい）。
// WhyNot: 除外を RulesPath に書かせないのは、bin/lint-rules/ はエンジンが配るたびに上書きされ、
// ゲームの除外が次の追従で消えるため。
var LocalPath = filepath.Join("bin", "lint-rules", "view-perf.local.json")

// SpansPath はパッケージのルートからの、索引の置き場。
var SpansPath = filepath.Join("build", "refactor", "spans-resolved.tsv")

// Refresh は索引が無い・ソースより古い時に作り直す口（bin/fge の側が refactor を起こして差し込む）。
// WhyNot: この package で refactor を呼ばないのは、refactor の本体が main package にあり、ここから見えないため。
// nil なら作り直さない (テスト)。
var Refresh func(pkgDir string) error

// Rule は 1 つの「作ると遅い」関数の組。
type Rule struct {
	ID       string   `json:"id"`
	Severity string   `json:"severity"` // "stop" はコミットを止める・"warn" は知らせるだけ
	Names    []string `json:"names"`    // "Mod.name"
	What     string   `json:"what"`
	Instead  string   `json:"instead"`
}

type rulesFile struct {
	ScopeSuffixes *[]string          `json:"scopeSuffixes"`
	SkipPrefixes  *[]string          `json:"skipPrefixes"`
	SkipDirNames  *[]string          `json:"skipDirNames"`
	EngineMarkers []string           `json:"engineMarkers"`
	Entries       []string           `json:"entries"`
	Rules         []Rule             `json:"rules"`
	Exempt        *map[string]string `json:"exempt"`
}

// Rules は検査が使う規約。
type Rules struct {
	ScopeSuffixes []string
	SkipPrefixes  []string
	SkipDirNames  []string
	EngineMarkers []string
	Entries       []string
	Rules         []Rule
	Exempt        map[string]string
	byName        map[string]*Rule
}

// LoadRules は規約データを読む。
// WhyNot: 読めない時に空の規約で続けないのは、規約ファイルを消しただけで検査が黙って何も見つけなくなるため。
func LoadRules(root string) (*Rules, error) {
	path := filepath.Join(root, RulesPath)
	data, err := os.ReadFile(path)
	if err != nil {
		return nil, fmt.Errorf("規約ファイルを読めません: %v", err)
	}
	var f rulesFile
	if err := json.Unmarshal(data, &f); err != nil {
		return nil, fmt.Errorf("規約ファイルが JSON として壊れています (%s): %v", path, err)
	}
	switch {
	case f.ScopeSuffixes == nil:
		return nil, fmt.Errorf("規約ファイルに scopeSuffixes がありません (%s)", path)
	case f.SkipPrefixes == nil:
		return nil, fmt.Errorf("規約ファイルに skipPrefixes がありません (%s)", path)
	case f.SkipDirNames == nil:
		return nil, fmt.Errorf("規約ファイルに skipDirNames がありません (%s)", path)
	case f.Exempt == nil:
		return nil, fmt.Errorf("規約ファイルに exempt がありません (%s)", path)
	case len(f.Entries) == 0 || len(f.Rules) == 0:
		return nil, fmt.Errorf("規約ファイルに entries と rules が要ります (%s)", path)
	}
	r := &Rules{ScopeSuffixes: *f.ScopeSuffixes, SkipPrefixes: *f.SkipPrefixes, SkipDirNames: *f.SkipDirNames,
		EngineMarkers: f.EngineMarkers, Entries: f.Entries, Rules: f.Rules, Exempt: map[string]string{}, byName: map[string]*Rule{}}
	for i := range r.Rules {
		rule := &r.Rules[i]
		if rule.ID == "" || (rule.Severity != "stop" && rule.Severity != "warn") || len(rule.Names) == 0 || rule.Instead == "" {
			return nil, fmt.Errorf("規約ファイルの規則 %q は id・severity (stop か warn)・names・instead が要ります (%s)", rule.ID, path)
		}
		for _, n := range rule.Names {
			r.byName[n] = rule
		}
	}
	for key, reason := range *f.Exempt {
		if err := checkExempt(key, reason, path); err != nil {
			return nil, err
		}
		r.Exempt[key] = reason
	}
	if err := r.mergeLocal(filepath.Join(root, LocalPath)); err != nil {
		return nil, err
	}
	return r, nil
}

func checkExempt(key, reason, path string) error {
	if !strings.Contains(key, "::") || strings.TrimSpace(reason) == "" {
		return fmt.Errorf("除外 %q は \"パス::def の名前\" と理由 1 行の形にしてください (%s)", key, path)
	}
	return nil
}

func (r *Rules) mergeLocal(path string) error {
	data, err := os.ReadFile(path)
	if os.IsNotExist(err) {
		return nil
	}
	if err != nil {
		return fmt.Errorf("ゲームの除外を読めません: %v", err)
	}
	var local struct {
		Exempt *map[string]string `json:"exempt"`
	}
	if err := json.Unmarshal(data, &local); err != nil || local.Exempt == nil {
		return fmt.Errorf("ゲームの除外は {\"exempt\": {...}} の JSON にしてください (%s)", path)
	}
	for key, reason := range *local.Exempt {
		if err := checkExempt(key, reason, path); err != nil {
			return err
		}
		if _, dup := r.Exempt[key]; dup {
			return fmt.Errorf("除外 %q がエンジンの規約とゲームの除外の両方にあります (%s)", key, path)
		}
		r.Exempt[key] = reason
	}
	return nil
}

// InScope は報告するファイルか（パッケージのルートからの相対）。
func (r *Rules) InScope(rel string) bool {
	ok := false
	for _, s := range r.ScopeSuffixes {
		ok = ok || strings.HasSuffix(rel, s)
	}
	if !ok {
		return false
	}
	for _, p := range r.SkipPrefixes {
		if strings.HasPrefix(rel, p) {
			return false
		}
	}
	parts := strings.Split(rel, "/")
	for _, dir := range parts[:len(parts)-1] {
		for _, name := range r.SkipDirNames {
			if dir == name {
				return false
			}
		}
	}
	return true
}

// Hit は鳴らす 1 件。
type Hit struct {
	Path  string // リポジトリのルートからの相対
	Line  int
	Def   string
	Rule  *Rule
	Fn    string // 呼んでいる関数 (Mod.name)
	Entry string // 届いた入口の def ("" は Resources.view の引数の式の中)
}

func (h Hit) key() string { return h.Path + "::" + h.Def }

type useRow struct {
	file           string
	sl, sc, el, ec int
	sym, owner     string
}

// normalize は mount した engine の名前 ($pkg$github$….Mod.name) から前置きを外す。
func normalize(sym string) string {
	if strings.HasPrefix(sym, "$pkg$") {
		if i := strings.Index(sym, "."); i >= 0 {
			return sym[i+1:]
		}
	}
	return sym
}

func isOwnDef(sym string) bool { return !strings.HasPrefix(sym, "$") && sym != "" }

func atoi(s string) int { n, _ := strconv.Atoi(s); return n }

type span struct {
	file           string
	sl, sc, el, ec int
}

// readSpans は索引から def-use と、入口の arg の範囲を読む。頭の行が stage=resolved の物だけ。
func readSpans(path string, entries []string) (uses []useRow, args []span, err error) {
	f, err := os.Open(path)
	if err != nil {
		return nil, nil, err
	}
	defer f.Close()
	sc := bufio.NewScanner(f)
	sc.Buffer(make([]byte, 1<<20), 1<<20)
	first := true
	seen := map[span]bool{}
	for sc.Scan() {
		line := sc.Text()
		if first {
			first = false
			h := strings.Fields(line)
			if len(h) < 4 || h[0] != "#" || h[1] != "flixlint-spans" || h[3] != "stage=resolved" {
				return nil, nil, fmt.Errorf("索引の頭の行が flixlint-spans の resolved ではありません (%s)", path)
			}
			continue
		}
		c := strings.Split(line, "\t")
		if len(c) < 8 {
			continue
		}
		switch c[0] {
		case "def-use":
			uses = append(uses, useRow{c[1], atoi(c[2]), atoi(c[3]), atoi(c[4]), atoi(c[5]), normalize(c[6]), c[7]})
		case "arg":
			sym := normalize(c[6])
			// App.withView(view, app) の app は初期化時の式。パイプの場合は同じ範囲の synth が 2 個来る。
			if sym == "App.withView" && (len(c) < 9 || !strings.Contains(" "+c[8]+" ", " i=0 ")) {
				continue
			}
			if isEntry(sym, entries) {
				s := span{c[1], atoi(c[2]), atoi(c[3]), atoi(c[4]), atoi(c[5])}
				if !seen[s] {
					seen[s] = true
					args = append(args, s)
				}
			}
		}
	}
	return uses, args, sc.Err()
}

func isEntry(sym string, entries []string) bool {
	for _, e := range entries {
		if sym == e || strings.HasSuffix(sym, "."+e) {
			return true
		}
	}
	return false
}

func inside(u useRow, s span) bool {
	return u.file == s.file &&
		(u.sl > s.sl || (u.sl == s.sl && u.sc >= s.sc)) &&
		(u.el < s.el || (u.el == s.el && u.ec <= s.ec))
}

// Scan は 1 パッケージの索引から当たりを返す。ファイルのパスは pkgRel を頭に付けて返す。
func (r *Rules) Scan(uses []useRow, args []span, pkgRel string) []Hit {
	// 入口 (Resources.view の引数の式の中で使われている自分の def) と、その式の中の直接の呼び出し。
	entry := map[string]string{} // def → 入口
	var direct []useRow
	for _, s := range args {
		for _, u := range uses {
			if !inside(u, s) || isEntry(u.sym, r.Entries) {
				continue
			}
			if r.byName[u.sym] != nil {
				direct = append(direct, u)
			} else if isOwnDef(u.sym) {
				entry[u.sym] = u.sym
			}
		}
	}
	adj := map[string][]string{}
	for _, u := range uses {
		if isOwnDef(u.sym) {
			adj[u.owner] = append(adj[u.owner], u.sym)
		}
	}
	reach := map[string]string{}
	var names []string
	for e := range entry {
		names = append(names, e)
	}
	sort.Strings(names)
	for _, e := range names {
		stack := []string{e}
		for len(stack) > 0 {
			x := stack[len(stack)-1]
			stack = stack[:len(stack)-1]
			if _, ok := reach[x]; ok {
				continue
			}
			reach[x] = e
			stack = append(stack, adj[x]...)
		}
	}
	var hits []Hit
	add := func(u useRow, entry string) {
		rule := r.byName[u.sym]
		if rule == nil {
			return
		}
		path := filepath.ToSlash(filepath.Join(pkgRel, u.file))
		if !r.InScope(u.file) {
			return
		}
		hits = append(hits, Hit{Path: path, Line: u.sl, Def: u.owner, Rule: rule, Fn: u.sym, Entry: entry})
	}
	for _, u := range uses {
		if e, ok := reach[u.owner]; ok {
			add(u, e)
		}
	}
	for _, u := range direct {
		if _, ok := reach[u.owner]; !ok {
			add(u, "")
		}
	}
	sort.SliceStable(hits, func(i, j int) bool {
		if hits[i].Path != hits[j].Path {
			return hits[i].Path < hits[j].Path
		}
		return hits[i].Line < hits[j].Line
	})
	return hits
}

// ── パッケージの見つけ方 ──

func exists(path string) bool { _, err := os.Stat(path); return err == nil }

// isEngineRepo は root が engine のリポか (そのルートの flix.toml は層をまとめる物で、View を持たない)。
func (r *Rules) isEngineRepo(root string) bool {
	for _, m := range r.EngineMarkers {
		if exists(filepath.Join(root, m)) {
			return true
		}
	}
	return false
}

// pkgOf は root からの相対パス rel の .flix を持つパッケージの dir (root からの相対) を返す。見るべきでなければ ok=false。
func (r *Rules) pkgOf(root, rel string) (string, bool) {
	for _, p := range r.SkipPrefixes {
		if strings.HasPrefix(rel, p) {
			return "", false
		}
	}
	dir := filepath.ToSlash(filepath.Dir(rel))
	for {
		if exists(filepath.Join(root, filepath.FromSlash(dir), "flix.toml")) {
			if dir == "." && r.isEngineRepo(root) {
				return "", false
			}
			return dir, true
		}
		if dir == "." || dir == "/" {
			return "", false
		}
		dir = filepath.ToSlash(filepath.Dir(dir))
	}
}

// allPackages は --all で見るパッケージ。ゲームは root 自身、engine のリポは templates と bench。
func (r *Rules) allPackages(root string) []string {
	if !r.isEngineRepo(root) {
		return []string{"."}
	}
	var out []string
	for _, sub := range []string{"templates", "bench"} {
		tomls, _ := filepath.Glob(filepath.Join(root, sub, "*", "flix.toml"))
		for _, t := range tomls {
			if exists(filepath.Join(filepath.Dir(t), "src")) {
				out = append(out, filepath.ToSlash(filepath.Join(sub, filepath.Base(filepath.Dir(t)))))
			}
		}
	}
	sort.Strings(out)
	return out
}

// newestFlix は pkg の src と test の .flix の更新時刻の最新 (と flix.toml)。
func newestFlix(dir string) time.Time {
	var newest time.Time
	if info, err := os.Stat(filepath.Join(dir, "flix.toml")); err == nil {
		newest = info.ModTime()
	}
	_ = filepath.WalkDir(dir, func(p string, d os.DirEntry, err error) error {
		if err != nil {
			return nil
		}
		if d.IsDir() {
			switch d.Name() {
			case "build", "lib", ".git", "node_modules":
				if p != dir {
					return filepath.SkipDir
				}
			}
			return nil
		}
		if strings.HasSuffix(d.Name(), ".flix") {
			if info, err := d.Info(); err == nil && info.ModTime().After(newest) {
				newest = info.ModTime()
			}
		}
		return nil
	})
	return newest
}

// ensureSpans は索引を返す。ソースより古ければ Refresh で作り直す。作れなければ理由。
// noRefresh なら古い索引を作り直さず（JVM を起こさず）理由を返す。
func ensureSpans(dir string, noRefresh bool) (string, string) {
	p := filepath.Join(dir, SpansPath)
	info, err := os.Stat(p)
	fresh := err == nil && !info.ModTime().Before(newestFlix(dir))
	if fresh {
		return p, ""
	}
	if noRefresh {
		if err == nil {
			return "", "索引が古いので作り直さない（--no-refresh）"
		}
		return "", "索引がありません（--no-refresh）"
	}
	if Refresh == nil {
		if err == nil {
			return p, ""
		}
		return "", "索引がありません"
	}
	if err := Refresh(dir); err != nil {
		return "", err.Error()
	}
	if !exists(p) {
		return "", "索引を作れませんでした"
	}
	return p, ""
}

// ── ステージした差分 ──

var hunkLine = regexp.MustCompile(`\+(\d+)`)

func git(root string, args ...string) (string, error) {
	cmd := exec.Command("git", append([]string{"-C", root}, args...)...)
	var out, errOut strings.Builder
	cmd.Stdout = &out
	cmd.Stderr = &errOut
	if err := cmd.Run(); err != nil {
		return "", fmt.Errorf("git %s が失敗しました: %v %s", strings.Join(args, " "), err, errOut.String())
	}
	return out.String(), nil
}

// addedLines はステージした差分で足された行 (root からの相対のパス → 行番号)。
func addedLines(root string) (map[string]map[int]string, error) {
	diff, err := git(root, "diff", "--cached", "-U0", "--diff-filter=ACMR")
	if err != nil {
		return nil, err
	}
	added := map[string]map[int]string{}
	path, lineno := "", 0
	for _, line := range pxlib.SplitLines(diff) {
		switch {
		case strings.HasPrefix(line, "+++ b/"):
			path = line[6:]
		case strings.HasPrefix(line, "@@"):
			lineno = 0
			if m := hunkLine.FindStringSubmatch(line); m != nil {
				lineno, _ = strconv.Atoi(m[1])
			}
		case path != "" && strings.HasPrefix(line, "+") && !strings.HasPrefix(line, "+++"):
			if added[path] == nil {
				added[path] = map[int]string{}
			}
			added[path][lineno] = line[1:]
			lineno++
		}
	}
	return added, nil
}

// ── 実行 ──

// Run は fge view-perf の本体。
func Run(out, errOut *strings.Builder, root string, args []string) (int, error) {
	rules, err := LoadRules(root)
	if err != nil {
		return 2, err
	}
	all, warn := false, false
	base := ""
	noRefresh := false
	var named []string
	for i := 0; i < len(args); i++ {
		a := args[i]
		switch {
		case a == "--all":
			all = true
		case a == "--warn":
			warn = true
		case a == "--no-refresh":
			noRefresh = true
		case a == "--diff-base" && i+1 < len(args):
			i++
			base = args[i]
		case strings.HasPrefix(a, "--"):
		default:
			named = append(named, a)
		}
	}
	var added map[string]map[int]string
	var pkgs []string
	switch {
	case all:
		pkgs = rules.allPackages(root)
	case len(named) > 0 && base == "":
		for _, n := range named {
			pkgs = append(pkgs, filepath.ToSlash(filepath.Clean(n)))
		}
	default:
		if base != "" {
			added, err = diffadded.Lines(root, base, named)
		} else {
			added, err = addedLines(root)
		}
		if err != nil {
			return 2, err
		}
		set := map[string]bool{}
		short := rules.shortNames()
		for path, lines := range added {
			if !rules.InScope(path) || !mentionsAny(lines, short) {
				continue
			}
			if pkg, ok := rules.pkgOf(root, path); ok {
				set[pkg] = true
			}
		}
		for p := range set {
			pkgs = append(pkgs, p)
		}
		sort.Strings(pkgs)
	}

	var hits []Hit
	for _, pkg := range pkgs {
		dir := filepath.Join(root, filepath.FromSlash(pkg))
		spans, why := ensureSpans(dir, noRefresh)
		if why != "" {
			// WhyNot: 索引を作れない時に止めないのは、型が通らない途中の差分でコミットを止めると
			// 型の誤りの知らせがこの lint に隠れるため (型は別の門が見る)。
			fmt.Fprintf(out, "[lint-view-perf] %s は索引を作れないので飛ばしました (%s)\n", pkg, why)
			continue
		}
		uses, args, err := readSpans(spans, rules.Entries)
		if err != nil {
			return 2, err
		}
		for _, h := range rules.Scan(uses, args, pkg) {
			if _, ok := added[h.Path][h.Line]; added != nil && !ok {
				continue
			}
			hits = append(hits, h)
		}
	}
	return report(out, errOut, rules, hits, all, warn), nil
}

func report(out, errOut *strings.Builder, rules *Rules, hits []Hit, all, warn bool) int {
	var stop, info []Hit
	for _, h := range hits {
		if _, ok := rules.Exempt[h.key()]; ok {
			continue
		}
		if h.Rule.Severity == "stop" {
			stop = append(stop, h)
		} else {
			info = append(info, h)
		}
	}
	line := func(h Hit) string {
		from := "View に渡した式の中"
		if h.Entry != "" {
			from = "毎コマ通る View（入口 " + h.Entry + "）から届く所"
		}
		return fmt.Sprintf("%s:%d (%s) %s を呼んでいます（%s）", h.Path, h.Line, h.Def, h.Fn, from)
	}
	for _, h := range info {
		fmt.Fprintf(out, "-- %s\n", line(h))
	}
	if len(info) > 0 {
		fmt.Fprintf(out, "[lint-view-perf] 知らせ %d 件（止めません）。毎コマ変わる値なら正しい形です。変わらないなら:\n", len(info))
		for _, r := range uniqueRules(info) {
			fmt.Fprintf(out, "  %s: %s\n", r.What, r.Instead)
		}
	}
	if len(stop) == 0 {
		if all || len(info) == 0 {
			fmt.Fprintf(out, "[lint-view-perf] OK (止める当たり 0 件・除外 %d 件)\n", len(rules.Exempt))
		}
		return 0
	}
	for _, h := range stop {
		fmt.Fprintf(errOut, "!! %s\n", line(h))
	}
	fmt.Fprintf(errOut, "[lint-view-perf] %d 件。View は毎コマ呼ばれるので、作る重い仕事を毎コマやり直します。\n", len(stop))
	for _, r := range uniqueRules(stop) {
		fmt.Fprintf(errOut, "  %s の代わりに: %s\n", r.What, r.Instead)
	}
	fmt.Fprintln(errOut, "  毎コマ作っても軽いと決まっている (値が変わらない・数が小さい) なら bin/lint-rules/view-perf.local.json (ゲーム) か view-perf.json (エンジン) の exempt へ \"パス::def の名前\" と理由 1 行")
	if warn {
		fmt.Fprintln(errOut, "[lint-view-perf] --warn なので止めません")
		return 0
	}
	return 1
}

// shortNames は規則の関数の短い名前 (Mod.name の name)。
func (r *Rules) shortNames() []string {
	var out []string
	for n := range r.byName {
		out = append(out, n[strings.LastIndex(n, ".")+1:])
	}
	return out
}

// mentionsAny は足した行のどれかに名前が出るか。
// WhyNot: 索引を作り直す前にこれで絞る — 当たりの行は必ず足した行で、そこに規約の関数の名前が無ければ
// 当たりようが無い。絞らないと .flix を足すたびに java（数秒〜20 秒）が走る。
func mentionsAny(lines map[int]string, names []string) bool {
	for _, text := range lines {
		for _, n := range names {
			if strings.Contains(text, n) {
				return true
			}
		}
	}
	return false
}

func uniqueRules(hits []Hit) []*Rule {
	seen := map[string]bool{}
	var out []*Rule
	for _, h := range hits {
		if !seen[h.Rule.ID] {
			seen[h.Rule.ID] = true
			out = append(out, h.Rule)
		}
	}
	return out
}
