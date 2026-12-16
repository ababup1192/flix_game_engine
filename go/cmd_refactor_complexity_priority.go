package main

import (
	"encoding/json"
	"fmt"
	"github.com/ababup1192/flixlint/go/refactor"
	"os"
	"os/exec"
	"strings"
)

// Recognize a single direct recursive edge consuming the tail of a formal list.
// This bounds chain length, not the work done by each activation.
func consumesTail(a *refactor.Ast, d, n int32) bool {
	args := a.ChildrenIn(n, "exps")
	spec := a.Child(d, "spec")
	if spec < 0 {
		return false
	}
	params := a.ChildrenIn(spec, "fparams")
	sym := func(i int32) string {
		if i < 0 {
			return ""
		}
		s, _ := a.Attr(i, "sym")
		return s
	}
	for p := a.Parent[n]; p >= 0 && p != d; p = a.Parent[p] {
		switch a.KindOf(p) {
		case "Expr.Lambda", "Expr.LocalDef", "Expr.Lazy":
			return false
		case "MatchRule":
			pat := a.Child(p, "pat")
			if pat < 0 {
				continue
			}
			tag, _ := a.Attr(pat, "symUse")
			parts := a.ChildrenIn(pat, "pats")
			if tag != "List.Cons" || len(parts) != 2 {
				continue
			}
			input := sym(a.Child(a.Parent[p], "exp"))
			tail := sym(parts[1])
			if input == "" || tail == "" {
				continue
			}
			for i, f := range params {
				if i < len(args) && sym(f) == input && a.KindOf(args[i]) == "Expr.Var" && sym(args[i]) == tail {
					return true
				}
			}
		}
	}
	return false
}

func buildsCollection(name string) bool {
	switch name {
	case "List.map", "List.flatMap", "List.filter", "List.filterMap", "List.reverse", "List.partition", "List.append", "List.distinct", "List.range", "Vector.map", "Vector.range", "Vector.toList", "List.toVector", "Array.repeat":
		return true
	}
	return false
}

type costFacts struct {
	Nested, Quadratic, Collections, InLoop int
}

func factsOfCost(r costRow) costFacts {
	var f costFacts
	for _, s := range r.Sites {
		if !strings.HasPrefix(s.Model, "O(") {
			continue
		}
		if len(s.Loops) > 0 {
			f.Nested++
		}
		if s.Call == "List.distinct" {
			f.Quadratic++
		}
		if buildsCollection(s.Call) {
			f.Collections++
			if len(s.Loops) > 0 {
				f.InLoop++
			}
		}
	}
	return f
}

type costSnapshot struct {
	Version   int
	Revision  string
	Functions map[string]costFacts
}

func snapshotCosts(root string, rows map[string]costRow) costSnapshot {
	rev, _ := exec.Command("git", "-C", root, "rev-parse", "HEAD").Output()
	b := costSnapshot{1, strings.TrimSpace(string(rev)), map[string]costFacts{}}
	for name, r := range rows {
		b.Functions[name] = factsOfCost(r)
	}
	return b
}
func readCostJSON(path string, out any) error {
	b, e := os.ReadFile(path)
	if e != nil {
		return e
	}
	return json.Unmarshal(b, out)
}
func costWarnings(now, old costFacts) []string {
	var w []string
	if now.Quadratic > old.Quadratic {
		w = append(w, "List.distinct の二乗走査候補が増加")
	}
	if now.Nested > old.Nested {
		w = append(w, "ループ内の走査候補が増加")
	}
	if now.InLoop > old.InLoop {
		w = append(w, "ループ内のコレクション生成候補が増加")
	}
	return w
}

type costCounter struct{ Calls, Input, Iterations int64 }

func readCounters(path string, rows map[string]costRow) (map[string]costCounter, error) {
	var counters map[string]costCounter
	if err := readCostJSON(path, &counters); err != nil {
		return nil, err
	}
	if len(counters) == 0 {
		return nil, fmt.Errorf("空のカウンタ")
	}
	for k, c := range counters {
		if _, ok := rows[k]; !ok || c.Calls <= 0 || c.Input < 0 || c.Iterations < 0 {
			return nil, fmt.Errorf("カウンタが不正です %s", k)
		}
	}
	return counters, nil
}
func higherCost(x, y costRow, inclusive bool) bool {
	if (x.Time == nil) != (y.Time == nil) {
		return x.Time != nil
	}
	if x.Time != nil {
		if inclusive && x.Time.InclusiveMS != y.Time.InclusiveMS {
			return x.Time.InclusiveMS > y.Time.InclusiveMS
		}
		if x.Time.SelfMS != y.Time.SelfMS {
			return x.Time.SelfMS > y.Time.SelfMS
		}
	}
	if x.Counter != nil && y.Counter != nil && x.Counter.Iterations != y.Counter.Iterations {
		return x.Counter.Iterations > y.Counter.Iterations
	}
	if (x.Counter == nil) != (y.Counter == nil) {
		return x.Counter != nil
	}
	if x.rank != y.rank {
		return x.rank > y.rank
	}
	if x.Facts.InLoop != y.Facts.InLoop {
		return x.Facts.InLoop > y.Facts.InLoop
	}
	if x.Facts.Nested != y.Facts.Nested {
		return x.Facts.Nested > y.Facts.Nested
	}
	return x.Def < y.Def
}
