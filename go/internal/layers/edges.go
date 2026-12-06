package layers

import (
	"fmt"
	"path/filepath"
	"sort"
	"strings"
)

// EdgeRow は逆向きの組 1 つ。
type EdgeRow struct {
	From, To string
	Refs     int
	Top      []string // 「参照元 → 参照先 件数」の上位
}

// EdgeReport は役をまたぐ参照の数え方の結果。
type EdgeReport struct {
	AllCross     int // 役（区画）をまたぐ参照の総数
	Reverse      []EdgeRow
	TotalReverse int
	RoleBoundary int // 逆向きのうち役の境をまたぐ物
	SectionOnly  int // 逆向きのうち同じ役の区画の間の物
}

// Edges は src の参照を「ファイル → 振り先」に振り、許した向き（直接依存の推移閉包）と逆の組を数える。
// 同じ振り先の中の参照は数えない・test からの参照は見ない（test は何でも引ける）。
func Edges(m *Manifest, ix *Index, files []File) (*EdgeReport, error) {
	closure, cyc := m.Closure()
	if cyc != "" {
		return nil, fmt.Errorf("役の依存に循環があります（%s）", cyc)
	}
	node := map[string]string{}
	for _, f := range files {
		if f.Kind != Src {
			continue
		}
		if a := m.Assign(f); a.Rule != -2 {
			node[f.Path] = a.Node
		}
	}
	type key struct{ a, b string }
	pairs := map[key]int{}
	labels := map[key]map[string]int{}
	rep := &EdgeReport{}
	for _, r := range ix.Refs {
		t, ok := ix.DeclFile[r.Sym]
		if !ok {
			continue
		}
		a, okA := node[r.File]
		b, okB := node[t]
		if !okA || !okB || a == b {
			continue
		}
		rep.AllCross++
		if closure[a][b] {
			continue
		}
		k := key{a, b}
		pairs[k]++
		if labels[k] == nil {
			labels[k] = map[string]int{}
		}
		labels[k][ix.label(r.File)+" → "+ix.label(t)]++
	}
	for k, n := range pairs {
		row := EdgeRow{From: k.a, To: k.b, Refs: n}
		type lc struct {
			s string
			n int
		}
		var ls []lc
		for s, c := range labels[k] {
			ls = append(ls, lc{s, c})
		}
		sort.Slice(ls, func(i, j int) bool {
			if ls[i].n != ls[j].n {
				return ls[i].n > ls[j].n
			}
			return ls[i].s < ls[j].s
		})
		for i := 0; i < len(ls) && i < 6; i++ {
			row.Top = append(row.Top, fmt.Sprintf("%s %d", ls[i].s, ls[i].n))
		}
		rep.Reverse = append(rep.Reverse, row)
		rep.TotalReverse += n
		if RoleOf(k.a) == RoleOf(k.b) {
			rep.SectionOnly += n
		} else {
			rep.RoleBoundary += n
		}
	}
	sort.Slice(rep.Reverse, func(i, j int) bool {
		if rep.Reverse[i].Refs != rep.Reverse[j].Refs {
			return rep.Reverse[i].Refs > rep.Reverse[j].Refs
		}
		return rep.Reverse[i].From+rep.Reverse[i].To < rep.Reverse[j].From+rep.Reverse[j].To
	})
	return rep, nil
}

func (ix *Index) label(file string) string {
	top := ix.TopMod(file)
	base := strings.TrimSuffix(filepath.Base(file), ".flix")
	if base == top {
		return top
	}
	return top + ":" + base
}

// CompareFrozen は数えた逆向きを、manifest の frozen と組ごとに照らす。食い違いの文を返す（無ければ空）。
func CompareFrozen(m *Manifest, rep *EdgeReport) []string {
	want := map[string]int{}
	for _, e := range m.Frozen.ReverseEdges {
		want[e.From+" → "+e.To] = e.Refs
	}
	got := map[string]int{}
	for _, r := range rep.Reverse {
		got[r.From+" → "+r.To] = r.Refs
	}
	var diffs []string
	for _, k := range sortedKeys(want) {
		if got[k] != want[k] {
			diffs = append(diffs, fmt.Sprintf("%s: frozen %d・数えた %d", k, want[k], got[k]))
		}
	}
	for _, k := range sortedKeys(got) {
		if _, ok := want[k]; !ok {
			diffs = append(diffs, fmt.Sprintf("%s: frozen に無い組（数えた %d）", k, got[k]))
		}
	}
	return diffs
}

// TestRoles は test ごとに、引く物の振り先のうち一番深い物（同じ深さなら manifest の並びで後ろ）を返す。
// 引く物が無い test は ""。
func TestRoles(m *Manifest, ix *Index, files []File) map[string]string {
	lv := m.Levels()
	order := map[string]int{}
	for i, n := range m.Nodes() {
		order[n] = i
	}
	node := map[string]string{}
	for _, f := range files {
		if f.Kind == Src {
			if a := m.Assign(f); a.Rule != -2 {
				node[f.Path] = a.Node
			}
		}
	}
	best := map[string]string{}
	for _, r := range ix.Refs {
		t, ok := ix.DeclFile[r.Sym]
		if !ok {
			continue
		}
		n, ok := node[t]
		if !ok {
			continue
		}
		cur, has := best[r.File]
		if !has || lv[n] > lv[cur] || (lv[n] == lv[cur] && order[n] > order[cur]) {
			best[r.File] = n
		}
	}
	out := map[string]string{}
	for _, f := range files {
		if f.Kind == Test {
			out[f.Path] = best[f.Path]
		}
	}
	return out
}
