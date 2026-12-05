package layers

import (
	"fmt"
	"os"
	"path/filepath"
	"regexp"
	"slices"
	"sort"
	"strings"
)

// AddFile は一覧に無い新しいファイルを役に振る 1 行を manifest へ足す。
// 同じフォルダの頭の語の規則（Heads）が同じ役にあればその語を足し、無ければ例外表へ書く。
// role が空なら字で引いた候補（索引があれば）を使う。
func AddFile(root string, m *Manifest, ix *Index, path, role string) (string, error) {
	path = filepath.ToSlash(path)
	if _, err := os.Stat(filepath.Join(root, filepath.FromSlash(path))); err != nil {
		return "", fmt.Errorf("%s がありません", path)
	}
	kind := kindOf(m, path)
	covered := false
	for _, d := range append(append([]string{}, m.Sources.Src...), m.Sources.Test...) {
		if strings.HasPrefix(path, d+"/") {
			covered = true
		}
	}
	if !covered || !strings.HasSuffix(path, ".flix") {
		return "", fmt.Errorf("%s は manifest の sources の下の .flix ではありません", path)
	}
	f := File{Path: path, Kind: kind}
	if a := m.Assign(f); a.Rule != -2 {
		return fmt.Sprintf("%s は既に %s に当たっています（足す物はありません）", path, a.Node), nil
	}
	if role == "" && ix != nil {
		role = candidateRole(root, m, ix, f)
	}
	if role == "" {
		return "", fmt.Errorf("%s の候補の役を字から引けません。bin/fge layers add %s <役> と書いてください", path, path)
	}
	if !m.IsNode(role) {
		return "", fmt.Errorf("%q は役（振り先）にありません（%s）", role, strings.Join(m.Nodes(), "・"))
	}
	for i := range m.Rules {
		r := &m.Rules[i]
		if r.Role != role || len(r.Heads) == 0 || r.Regex != "" || !strings.HasPrefix(path, r.Where) {
			continue
		}
		head := HeadWord(path[len(r.Where):], kind == Test)
		if head == "" {
			continue
		}
		r.Heads = append(r.Heads, head)
		sort.Strings(r.Heads)
		r.Heads = slices.Compact(r.Heads)
		if got := m.Assign(f); got.Node != role {
			return "", fmt.Errorf("頭の語 %s を足しても %s は %s になります（先の規則に隠れている）。例外表へ手で書いてください", head, path, got.Node)
		}
		return fmt.Sprintf("%s → %s（rules[%d] の頭の語に %s を足した）", path, role, i, head), nil
	}
	if m.Exceptions == nil {
		m.Exceptions = map[string]string{}
	}
	m.Exceptions[path] = role
	return fmt.Sprintf("%s → %s（例外表へ 1 行）", path, role), nil
}

// FreezeResult は freeze の結果。
type FreezeResult struct {
	Grew    []string // 増える物（--init でなければ書かずに止める）
	Changed int
}

// Freeze は今の値を凍結へ書く。減る方向にだけ書き換える（増える・新しい物は init の時だけ）。
func Freeze(root string, m *Manifest, edges *EdgeReport, st *State, init bool) FreezeResult {
	var res FreezeResult
	toEdges := func(got map[string]int) []FrozenEdge {
		var out []FrozenEdge
		for _, k := range sortedKeys(got) {
			a, b, _ := strings.Cut(k, " → ")
			out = append(out, FrozenEdge{From: a, To: b, Refs: got[k]})
		}
		sort.SliceStable(out, func(i, j int) bool { return out[i].Refs > out[j].Refs })
		return out
	}
	rev := map[string]int{}
	for _, r := range edges.Reverse {
		rev[edgeKey(r.From, r.To)] = r.Refs
	}
	edgeSet := func(label string, got map[string]int, cur *[]FrozenEdge) {
		grew, _ := ratchetEdges(got, *cur)
		if len(grew) > 0 && !init {
			for _, g := range grew {
				res.Grew = append(res.Grew, label+" "+g)
			}
			return
		}
		next := toEdges(got)
		if fmt.Sprint(next) != fmt.Sprint(*cur) {
			res.Changed++
		}
		*cur = next
	}
	edgeSet("L1 逆向き", rev, &m.Frozen.ReverseEdges)
	edgeSet("L1 effect の逆向き", st.Effect, &m.Frozen.EffectEdges)
	edgeSet("L6 Internal", st.Internal, &m.Frozen.InternalEdges)
	setSet := func(label string, got []string, cur *[]string) {
		added, _ := ratchetSet(got, *cur)
		if len(added) > 0 && !init {
			for _, a := range added {
				res.Grew = append(res.Grew, label+" "+a)
			}
			return
		}
		if fmt.Sprint(got) != fmt.Sprint(*cur) {
			res.Changed++
		}
		*cur = got
	}
	setSet("L3 IO", st.IOFiles, &m.Frozen.IOFiles)
	setSet("L4 pub", st.Unused, &m.Frozen.UnusedPub)
	return res
}

var searchLineRe = regexp.MustCompile(`^(\s+)(\S+?):(\d+)(\s.*)?$`)

// FilterSearch は bin/fge refactor search の出力を、役（または役:区画）に当たる宣言の行だけに絞る。
// 頭の「search 語: N 件」の件数も絞った数に直す。
// limit が正なら宣言の行をその数までに切り、残りを「ほか N 件」にする（0 は切らない）。
func FilterSearch(root string, m *Manifest, layer, text string, limit int) (string, error) {
	if !m.IsNode(layer) && m.role(layer) == nil {
		return "", fmt.Errorf("--layer %q は役にありません（%s）", layer, strings.Join(m.Nodes(), "・"))
	}
	match := func(node string) bool { return node == layer || RoleOf(node) == layer }
	var out []string
	kept := 0
	countAt := -1
	for _, line := range strings.Split(strings.TrimRight(text, "\n"), "\n") {
		sm := searchLineRe.FindStringSubmatch(line)
		if sm == nil {
			if countAt < 0 && strings.Contains(line, " 件") && strings.HasPrefix(line, "search ") {
				countAt = len(out)
			}
			out = append(out, line)
			continue
		}
		p := realPath(sm[2])
		a := m.Assign(File{Path: p, Kind: kindOf(m, p)})
		if a.Rule == -2 || !match(a.Node) {
			continue
		}
		kept++
		if limit > 0 && kept > limit {
			continue
		}
		out = append(out, line)
	}
	if limit > 0 && kept > limit {
		out = append(out, fmt.Sprintf("  …ほか %d 件（--all で全部）", kept-limit))
	}
	if countAt >= 0 {
		head := out[countAt]
		if i := strings.LastIndex(head, ": "); i >= 0 {
			out[countAt] = fmt.Sprintf("%s: %d 件（--layer %s）", head[:i], kept, layer)
		}
	}
	return strings.Join(out, "\n") + "\n", nil
}
