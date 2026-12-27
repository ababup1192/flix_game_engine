package layers

import (
	"bufio"
	"crypto/sha256"
	"encoding/hex"
	"fmt"
	"os"
	"path"
	"path/filepath"
	"regexp"
	"slices"
	"sort"
	"strings"

	"github.com/ababup1192/flix_game_engine/go/internal/maxlines"
)

// basePackage は全部の package から見える package（Makefile の sync-layers の張り方。各作業場に engine が入る）。
const basePackage = "engine"

// assemblyPackages は組み立ての package（全部の package のソースを束ねるので、どの役のファイルも見える）。
var assemblyPackages = []string{"engine_full", "engine_web"}

// State は索引から数えた、凍結の対象になる値の今。
type State struct {
	Reverse  map[string]int // 逆向き（索引の参照）
	Effect   map[string]int // 逆向き（effect の字）
	Internal map[string]int // 別の役の Internal を引く参照
	IOFiles  []string
	Unused   []string
	// 情報（止めない）
	HighPlaced []string
}

func (m *Manifest) srcNodes(files []File) map[string]string {
	node := map[string]string{}
	for _, f := range files {
		if f.Kind != Src {
			continue
		}
		if a := m.Assign(f); a.Rule != -2 {
			node[f.Path] = a.Node
		}
	}
	return node
}

func edgeKey(a, b string) string { return a + " → " + b }

// Measure は L1（effect の補い）・L3・L4・L6 の今の値を数える。逆向き（索引の参照）は Edges が数える。
func Measure(root string, m *Manifest, ix *Index, files []File) (*State, error) {
	closure, cyc := m.Closure()
	if cyc != "" {
		return nil, fmt.Errorf("役の依存に循環があります（%s）", cyc)
	}
	node := m.srcNodes(files)
	st := &State{Effect: map[string]int{}, Internal: map[string]int{}}

	// L6: 別の役の Internal を引く参照。
	for _, r := range ix.Refs {
		if !strings.Contains("."+r.Sym+".", ".Internal.") {
			continue
		}
		t, ok := ix.DeclFile[r.Sym]
		if !ok {
			continue
		}
		a, okA := node[r.File]
		b, okB := node[t]
		if !okA || !okB || RoleOf(a) == RoleOf(b) {
			continue
		}
		st.Internal[edgeKey(RoleOf(a), RoleOf(b))]++
	}

	// L1 の補い: effect を使う辺。
	effs, err := FindEffects(root, files)
	if err != nil {
		return nil, err
	}
	declNode := map[string]string{}
	declFile := map[string]string{}
	for _, e := range effs {
		declNode[e.Name] = node[e.File]
		declFile[e.Name] = e.File
	}
	for _, f := range files {
		if f.Kind != Src {
			continue
		}
		a, ok := node[f.Path]
		if !ok {
			continue
		}
		uses, err := EffectUses(root, f, effs)
		if err != nil {
			return nil, err
		}
		for name, n := range uses {
			b := declNode[name]
			if b == "" || a == b || closure[a][b] {
				continue
			}
			st.Effect[edgeKey(a, b)] += n
		}
	}

	// L3 (a): 純粋な役にある `\ IO` を持つ宣言。
	io := map[string]bool{}
	cache := map[string][]string{}
	for _, d := range ix.Decls {
		if d.Kind != "def-decl" || d.ExtLine == 0 {
			continue
		}
		n, ok := node[d.File]
		if !ok {
			continue
		}
		if !slices.Contains(m.IOForbidden, RoleOf(n)) {
			continue
		}
		lines, ok := cache[d.File]
		if !ok {
			lines, _ = readCode(root, d.File)
			cache[d.File] = lines
		}
		if hasIO(lines, d.ExtLine, d.ExtCol) {
			io[d.File] = true
		}
	}
	st.IOFiles = sortedKeys(io)

	// L4: 参照が 0 の pub。
	lv := m.Levels()
	un := map[string]bool{}
	for _, d := range ix.Decls {
		// `$` 付きは Flix が作る名前（instance の def など）で、索引を作るたびに番号が変わる。
		// instance の def（inst）は、呼び手の参照が trait の sig の名前に付くので、def の側の数は 0 のままになる。
		if !d.Pub || d.Inst || d.Kind == "case-decl" || ix.RefCount[d.Sym] > 0 || strings.Contains(d.Sym, "$") {
			continue
		}
		if _, ok := node[d.File]; !ok {
			continue
		}
		if m.isPublicAPI(d.Sym) {
			continue
		}
		un[d.Sym] = true
	}
	st.Unused = sortedKeys(un)

	// L3 (b): 引く先が全部自分の役より 2 つ以上下の役だけのファイル（情報）。
	targets := map[string]map[string]bool{}
	for _, r := range ix.Refs {
		a, ok := node[r.File]
		if !ok {
			continue
		}
		t, ok := ix.DeclFile[r.Sym]
		if !ok {
			continue
		}
		b, ok := node[t]
		if !ok || a == b {
			continue
		}
		if targets[r.File] == nil {
			targets[r.File] = map[string]bool{}
		}
		targets[r.File][b] = true
	}
	for p, set := range targets {
		a := node[p]
		high := true
		for b := range set {
			if lv[a]-lv[b] < 2 {
				high = false
				break
			}
		}
		if high {
			st.HighPlaced = append(st.HighPlaced, fmt.Sprintf("%s（%s・引く先 %s）", p, a, strings.Join(sortedKeys(set), "・")))
		}
	}
	sort.Strings(st.HighPlaced)
	return st, nil
}

var ioRe = regexp.MustCompile(`\\[^=]*\bIO\b`)

// hasIO は宣言の始まり（1 起点の行・列）から最初の `=` までの字に `\ IO` があるか。
func hasIO(lines []string, line, col int) bool {
	var sb strings.Builder
	for i := line - 1; i < len(lines) && i < line+30; i++ {
		l := lines[i]
		if i == line-1 && col-1 > 0 && col-1 <= len(l) {
			l = l[col-1:]
		}
		if k := strings.IndexByte(l, '='); k >= 0 {
			sb.WriteString(l[:k])
			break
		}
		sb.WriteString(l)
		sb.WriteByte('\n')
	}
	return ioRe.MatchString(sb.String())
}

func (m *Manifest) isPublicAPI(sym string) bool {
	for k := range m.PublicAPI {
		if sym == k || strings.HasPrefix(sym, k+".") {
			return true
		}
	}
	return false
}

// ratchetEdges は数えた組ごとの件数を凍結の件数と照らす。増えた物（新しい組を含む）と減った物の文を返す。
func ratchetEdges(got map[string]int, want []FrozenEdge) (grew, shrank []string) {
	w := map[string]int{}
	for _, e := range want {
		w[edgeKey(e.From, e.To)] = e.Refs
	}
	for _, k := range sortedKeys(got) {
		if got[k] > w[k] {
			grew = append(grew, fmt.Sprintf("%s: 凍結 %d・今 %d", k, w[k], got[k]))
		}
	}
	for _, k := range sortedKeys(w) {
		if got[k] < w[k] {
			shrank = append(shrank, fmt.Sprintf("%s: 凍結 %d・今 %d", k, w[k], got[k]))
		}
	}
	return
}

// ratchetSet は数えた名前の集まりを凍結の名前の集まりと照らす。新しい物と、もう無い物を返す。
func ratchetSet(got, want []string) (added, gone []string) {
	w := map[string]bool{}
	for _, s := range want {
		w[s] = true
	}
	g := map[string]bool{}
	for _, s := range got {
		g[s] = true
		if !w[s] {
			added = append(added, s)
		}
	}
	for _, s := range want {
		if !g[s] {
			gone = append(gone, s)
		}
	}
	return
}

// CheckOptions は layers check の旗。
type CheckOptions struct {
	Info    bool // 情報（L3 の b）も 1 件ずつ出す
	IfFresh bool // 索引が無い・古い時は索引を読む検査を飛ばして知らせる（コミット時）
}

// IndexStale は索引が無い・今のソースと合わない時に、その理由を返す（合っていれば ""）。
// 索引の decl.tsv が持つ #file の中身のハッシュを、今の .flix と比べる。
// WhyNot: 更新時刻で比べない。usages・search が作り直すのは spans-resolved.tsv だけで decl.tsv・refs.tsv は書き替えないため、
// 作り直した直後でも「古い」と出て L1・L3・L4・L6 が飛んでいた。git の切り替えで時刻だけ新しくなる偽の「古い」も出ていた。
func IndexStale(root string, files []File) string {
	dir := filepath.Join(root, "build", "refactor")
	declSrc, hashes, err := readDeclHashes(filepath.Join(dir, "spans-resolved.decl.tsv"))
	if err != nil {
		return "索引（build/refactor/spans-resolved.decl.tsv）がありません"
	}
	refsSrc, err := readRefsSrc(filepath.Join(dir, "spans-resolved.refs.tsv"))
	if err != nil {
		return "索引（build/refactor/spans-resolved.refs.tsv）がありません"
	}
	if declSrc == "" || declSrc != refsSrc {
		return "索引の decl.tsv と refs.tsv が別の走行の物です"
	}
	indexed := map[string]bool{}
	indexedDirs := map[string]bool{}
	var stale []string
	for p, h := range hashes {
		real := realPath(p)
		indexed[real] = true
		indexedDirs[path.Dir(real)] = true
		if fileHash16(filepath.Join(root, filepath.FromSlash(real))) != h {
			stale = append(stale, real)
		}
	}
	for _, f := range files {
		// 索引に入らない区画（engine_web など）は見ない。入る区画のフォルダに新しく足したファイルは古い扱い。
		if !indexed[f.Path] && indexedDirs[path.Dir(f.Path)] {
			stale = append(stale, f.Path)
		}
	}
	if len(stale) > 0 {
		sort.Strings(stale)
		return fmt.Sprintf("索引を作った後に中身が替わった・足された .flix が %d 本あります（例 %s）", len(stale), stale[0])
	}
	return ""
}

// fileHash16 は flixlint の decl.tsv の #file と同じハッシュ（中身の sha256 の頭 8 バイト。読めなければ ""）。
func fileHash16(p string) string {
	data, err := os.ReadFile(p)
	if err != nil {
		return ""
	}
	h := sha256.Sum256(data)
	return hex.EncodeToString(h[:8])
}

// headSrc は索引の頭の行の src=<鍵> の鍵（無ければ ""）。
func headSrc(line string) string {
	for _, w := range strings.Fields(line) {
		if v, ok := strings.CutPrefix(w, "src="); ok {
			return v
		}
	}
	return ""
}

// readDeclHashes は decl.tsv の頭の行の鍵と #file の行（パス → ハッシュ）を読む。
func readDeclHashes(p string) (string, map[string]string, error) {
	f, err := os.Open(p)
	if err != nil {
		return "", nil, err
	}
	defer f.Close()
	hashes := map[string]string{}
	src := ""
	sc := bufio.NewScanner(f)
	sc.Buffer(make([]byte, 1<<20), 1<<24)
	for first := true; sc.Scan(); first = false {
		line := sc.Text()
		if first {
			src = headSrc(line)
			continue
		}
		if !strings.HasPrefix(line, "#file ") {
			break // #file の行は宣言の行より前にまとまっている
		}
		if name, h, ok := strings.Cut(line[len("#file "):], " "); ok {
			hashes[name] = h
		}
	}
	return src, hashes, sc.Err()
}

// readRefsSrc は refs.tsv の頭の行の鍵を読む。
func readRefsSrc(p string) (string, error) {
	f, err := os.Open(p)
	if err != nil {
		return "", err
	}
	defer f.Close()
	sc := bufio.NewScanner(f)
	sc.Buffer(make([]byte, 1<<20), 1<<24)
	sc.Scan()
	return headSrc(sc.Text()), sc.Err()
}

// StaleIndex は manifest が覆う .flix に対して索引が古い・無い時の理由（合っていれば ""）。コミット時に作り直すかを決める。
func StaleIndex(root string) (string, error) {
	m, err := Load(root)
	if err != nil {
		return "", err
	}
	files, err := ListFiles(root, m)
	if err != nil {
		return "", err
	}
	return IndexStale(root, files), nil
}

// Check は L1〜L7 を流す。止める物があれば 1。
func Check(out, errOut *strings.Builder, root string, m *Manifest, opt CheckOptions) (int, error) {
	var problems []string
	bad := func(format string, a ...any) { problems = append(problems, fmt.Sprintf(format, a...)) }
	note := func(format string, a ...any) { fmt.Fprintf(out, "  "+format+"\n", a...) }

	files, err := ListFiles(root, m)
	if err != nil {
		return 2, err
	}
	// L2・L7: 覆いと manifest 自身。
	rep, err := Cover(root, m)
	if err != nil {
		return 2, err
	}
	problems = append(problems, rep.Problems...)
	m.validatePackages(bad)
	fmt.Fprintf(out, "[layers check] L2・L7 覆い: src %d 本・test %d 本・規則 %d/%d が効く・例外 %d 件\n",
		rep.SrcFiles, rep.TestFiles, rep.RulesUsed, len(m.Rules), rep.Exceptions)

	// L5: 行数の上限（既にある max-lines の規約）。
	if _, serr := os.Stat(filepath.Join(root, "bin", "lint-rules", "max-lines.json")); serr == nil {
		var mo, me strings.Builder
		code, err := maxlines.Run(&mo, &me, root, []string{"--all"})
		if err != nil {
			return 2, err
		}
		if code != 0 {
			bad("L5 行数の上限（bin/fge max-lines --all）: %s", strings.TrimSpace(me.String()+mo.String()))
		} else {
			fmt.Fprintln(out, "[layers check] L5 行数: max-lines の規約どおり")
		}
	}

	// L2 の docs: 生成した表が今の manifest と合うか。
	if want, err := GenDocs(m); err == nil {
		got, rerr := os.ReadFile(filepath.Join(root, DocsPath))
		if rerr != nil {
			bad("%s がありません（bin/fge layers docs で作る）", DocsPath)
		} else if string(got) != want {
			bad("%s が manifest と食い違っています（bin/fge layers docs で作り直す）", DocsPath)
		}
	}

	if why := IndexStale(root, files); why != "" {
		if opt.IfFresh {
			fmt.Fprintf(out, "[layers check] 索引を読む検査（L1・L3・L4・L6）を飛ばします: %s。bin/fge refactor index --decls で作り直して通す\n", why)
			return finish(out, errOut, problems), nil
		}
		fmt.Fprintf(out, "[layers check] 注意: %s（bin/fge refactor index --decls で作り直す）\n", why)
	}

	ix, err := LoadIndex(root)
	if err != nil {
		return 2, err
	}
	for _, f := range files {
		if f.Kind == Src && m.Assign(f).Rule == -2 {
			if c := candidateRole(root, m, ix, f); c != "" {
				note("L2 候補: %s は %s が自然です（bin/fge layers add %s）", f.Path, c, f.Path)
			}
		}
	}

	edges, err := Edges(m, ix, files)
	if err != nil {
		return 2, err
	}
	got := map[string]int{}
	for _, r := range edges.Reverse {
		got[edgeKey(r.From, r.To)] = r.Refs
	}
	st, err := Measure(root, m, ix, files)
	if err != nil {
		return 2, err
	}

	report := func(label string, got map[string]int, want []FrozenEdge, total string) {
		grew, shrank := ratchetEdges(got, want)
		for _, g := range grew {
			bad("%s が増えました（凍結の物だけ通します）%s", label, g)
		}
		if len(shrank) > 0 {
			note("%s が減りました。bin/fge layers freeze で凍結を縮めてください: %s", label, strings.Join(shrank, "・"))
		}
		if len(grew) == 0 {
			fmt.Fprintf(out, "[layers check] %s %s（凍結 %d 組・増えていない）\n", label, total, len(want))
		}
	}
	report("L1 逆向き", got, m.Frozen.ReverseEdges, fmt.Sprintf("%d 件・%d 組（役の境 %d・区画の間 %d）", edges.TotalReverse, len(edges.Reverse), edges.RoleBoundary, edges.SectionOnly))
	report("L1 effect の逆向き", st.Effect, m.Frozen.EffectEdges, fmt.Sprintf("%d 組", len(st.Effect)))
	report("L6 別の役の Internal", st.Internal, m.Frozen.InternalEdges, fmt.Sprintf("%d 組", len(st.Internal)))

	added, gone := ratchetSet(st.IOFiles, m.Frozen.IOFiles)
	for _, a := range added {
		bad("L3 純粋な役のファイルに新しく `\\ IO` が入りました: %s（役の kind を見直すか、effect を引数から外す）", a)
	}
	if len(gone) > 0 {
		note("L3 `\\ IO` が無くなりました。bin/fge layers freeze で縮めてください: %s", strings.Join(gone, "・"))
	}
	if len(added) == 0 {
		fmt.Fprintf(out, "[layers check] L3 (a) 純粋な役の `\\ IO`: %d ファイル（凍結 %d）\n", len(st.IOFiles), len(m.Frozen.IOFiles))
	}
	fmt.Fprintf(out, "[layers check] L3 (b) 置き場が高い疑い: %d ファイル（情報・止めない）\n", len(st.HighPlaced))
	if opt.Info {
		for _, h := range st.HighPlaced {
			note("%s", h)
		}
	}

	added, gone = ratchetSet(st.Unused, m.Frozen.UnusedPub)
	for _, a := range added {
		bad("L4 参照が 0 の pub が増えました: %s（使う所を足すか、公開 API として layers.json の publicApi へ 1 行）", a)
	}
	if len(gone) > 0 {
		note("L4 使われるようになった・消えた pub が %d 本。bin/fge layers freeze で縮めてください", len(gone))
	}
	if len(added) == 0 {
		fmt.Fprintf(out, "[layers check] L4 参照が 0 の pub: %d 本（凍結 %d・publicApi %d）\n", len(st.Unused), len(m.Frozen.UnusedPub), len(m.PublicAPI))
	}
	return finish(out, errOut, problems), nil
}

func finish(out, errOut *strings.Builder, problems []string) int {
	if len(problems) == 0 {
		fmt.Fprintln(out, "[layers check] OK")
		return 0
	}
	sort.Strings(problems)
	// 同じ種類（頭の 2 語）は 8 件まで出して、残りは件数にする（凍結を入れる前の初回に何百行も出さない）。
	shown, hidden := map[string]int{}, map[string]int{}
	var order []string
	for _, p := range problems {
		f := strings.Fields(p)
		tag := p
		if len(f) >= 2 {
			tag = f[0] + " " + f[1]
		}
		if shown[tag] >= 8 {
			hidden[tag]++
			continue
		}
		if shown[tag] == 0 {
			order = append(order, tag)
		}
		shown[tag]++
		fmt.Fprintf(errOut, "!! %s\n", p)
	}
	for _, tag := range order {
		if n := hidden[tag]; n > 0 {
			fmt.Fprintf(errOut, "!! %s … ほか %d 件\n", tag, n)
		}
	}
	return 1
}

// validatePackages は L7 の package の列の検査: 役の依存の先に、その役の package から見える package のファイルがあるか。
// 見える向きは Makefile の作業場の張り方どおり（自分の package と engine）。
func (m *Manifest) validatePackages(bad func(string, ...any)) {
	visible := func(p, q string) bool { return p == q || q == basePackage || slices.Contains(assemblyPackages, p) }
	for _, r := range m.Roles {
		for _, d := range r.Deps {
			for _, dn := range m.expand(d) {
				dr := m.role(RoleOf(dn))
				if dr == nil || dr.Name == r.Name {
					continue
				}
				for _, p := range r.Packages {
					ok := false
					for _, q := range dr.Packages {
						if visible(p, q) {
							ok = true
						}
					}
					if !ok {
						bad("L7 役 %s の package %s から、依存先 %s（packages %v）が見えません", r.Name, p, dr.Name, dr.Packages)
					}
				}
			}
		}
	}
}

var useModRe = regexp.MustCompile(`\b([A-Z][A-Za-z0-9_]*)\.`)

// candidateRole は新しいファイルの振り先の候補（字で引いた mod の振り先のうち一番深い物）。
func candidateRole(root string, m *Manifest, ix *Index, f File) string {
	modNode := map[string]string{}
	for _, d := range ix.Decls {
		if d.Kind == "case-decl" {
			continue
		}
		top := strings.SplitN(d.Sym, ".", 2)[0]
		if _, ok := modNode[top]; ok {
			continue
		}
		a := m.Assign(File{Path: d.File, Kind: kindOf(m, d.File)})
		if a.Rule != -2 {
			modNode[top] = a.Node
		}
	}
	lines, err := readCode(root, f.Path)
	if err != nil {
		return ""
	}
	lv := m.Levels()
	best := ""
	for _, mm := range useModRe.FindAllStringSubmatch(strings.Join(lines, "\n"), -1) {
		if n, ok := modNode[mm[1]]; ok && (best == "" || lv[n] > lv[best]) {
			best = n
		}
	}
	return best
}
