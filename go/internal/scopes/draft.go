package scopes

import (
	"fmt"
	"io"
	"sort"
	"strings"
)

// Draft は今の規則で digest を振った結果（scope ごとの Mod 数・宣言数・Mod の一覧）を書く。
// 例外を決める時の下書きで、ファイルは書き換えない。
func (m *Manifest) Draft(w io.Writer, entries []Entry) {
	type tally struct {
		mods  []string
		decls int
	}
	by := map[string]*tally{}
	byOrigin := map[string]int{}
	for _, e := range entries {
		a := m.Assign(e)
		t := by[a.Scope]
		if t == nil {
			t = &tally{}
			by[a.Scope] = t
		}
		t.mods = append(t.mods, e.Mod)
		t.decls += len(e.Pubs)
		byOrigin[a.Origin]++
	}
	total := 0
	for _, e := range entries {
		total += len(e.Pubs)
	}
	fmt.Fprintf(w, "scope  Mod 数  宣言数（digest の pub・全体 %d・Mod %d）\n", total, len(entries))
	order := append([]string{}, m.Scopes...)
	for s := range by {
		if !contains(order, s) {
			order = append(order, s)
		}
	}
	for _, s := range order {
		t := by[s]
		if t == nil {
			fmt.Fprintf(w, "%-9s %4d  %5d\n", s, 0, 0)
			continue
		}
		fmt.Fprintf(w, "%-9s %4d  %5d\n", s, len(t.mods), t.decls)
	}
	origins := make([]string, 0, len(byOrigin))
	for o := range byOrigin {
		origins = append(origins, o)
	}
	sort.Strings(origins)
	for _, o := range origins {
		name := o
		if name == "" {
			name = "（origin 不明）"
		}
		fmt.Fprintf(w, "origin %s: %d Mod\n", name, byOrigin[o])
	}
	for _, s := range order {
		if s == Core || by[s] == nil {
			continue
		}
		sort.Strings(by[s].mods)
		fmt.Fprintf(w, "\n[%s] %s\n", s, strings.Join(by[s].mods, " "))
	}
}

func contains(xs []string, x string) bool {
	for _, y := range xs {
		if y == x {
			return true
		}
	}
	return false
}
