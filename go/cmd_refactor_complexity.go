package main

import (
	"encoding/json"
	"fmt"
	"github.com/ababup1192/flixlint/go/refactor"
	"sort"
	"strconv"
	"strings"
)

type costSite struct {
	Call  string
	Line  int32
	Loops []string
	Model string
}
type costRow struct {
	Def, File    string
	Sites        []costSite
	Time         *complexityTime
	rank         int
	Priority     int
	Facts        costFacts
	Counter      *costCounter
	Warnings     []string
	TailChain    bool
	LeafFilter   string   `json:"leafFilter,omitempty"`
	AttributedMS *float64 `json:"attributedMs,omitempty"`
}
type costRule struct {
	work     string
	callback bool
}

func operationRule(name string) costRule {
	switch name {
	case "List.partition", "List.map", "List.filter", "List.foldLeft", "List.foldRight", "List.exists", "List.forAll", "List.count", "List.find", "List.forEach", "List.flatMap", "List.filterMap", "Vector.map", "Vector.forEach", "Array.forEach":
		return costRule{"n", true}
	case "List.range", "Vector.range", "Vector.toList", "List.toVector", "Array.repeat", "List.memberOf", "List.length", "List.reverse", "List.append", "List.last", "List.sum":
		return costRule{"n", false}
	case "List.distinct":
		return costRule{"n²", false}
	case "Map.get", "Map.insert", "Set.memberOf", "Set.insert":
		return costRule{"log(n+1)", false}
	case "Option.map", "Option.flatMap":
		return costRule{"", true}
	}
	return costRule{}
}

func siteModel(loops []string, work string) string {
	var factors []string
	for i := 0; i <= len(loops); i++ {
		f := "n"
		if i == len(loops) {
			f = work
		}
		factors = append(factors, strings.ReplaceAll(f, "n", fmt.Sprintf("n%d", i+1)))
	}
	return "O(" + strings.Join(factors, " × ") + ")"
}

// A closure is visited at its invocation, never at its creation.
func inspectCost(a *refactor.Ast, d int32) costRow {
	row := costRow{Def: a.RootName(d), File: a.File(d)}
	bindings := map[string]int32{}
	sym := func(n int32) string {
		if n < 0 {
			return ""
		}
		s, _ := a.Attr(n, "sym")
		return s
	}
	budget := 20000
	var recursive int
	var tail bool
	var walk func(int32, []string)
	add := func(n int32, loops []string, name, model string) {
		row.Sites = append(row.Sites, costSite{name, a.Line[n], loops, model})
	}
	invoke := func(n, arg int32, loops []string, curried bool) {
		for i := 0; i < 64 && n >= 0; i++ {
			switch a.KindOf(n) {
			case "Expr.Let":
				n = a.Child(n, "exp2")
			case "Expr.Var":
				v, ok := bindings[sym(n)]
				if !ok {
					add(n, loops, "callback", "unknown")
					return
				}
				n = v
			case "Expr.Lambda":
				key := sym(a.Child(n, "fparam"))
				old, ok := bindings[key]
				if arg >= 0 && key != "" {
					bindings[key] = arg
				}
				body := a.Child(n, "exp")
				for curried && body >= 0 && a.KindOf(body) == "Expr.Lambda" {
					body = a.Child(body, "exp")
				}
				walk(body, loops)
				if ok {
					bindings[key] = old
				} else {
					delete(bindings, key)
				}
				return
			default:
				add(n, loops, "callback", "unknown")
				return
			}
		}
		add(d, loops, "callback", "unknown")
	}
	walk = func(n int32, loops []string) {
		if n < 0 {
			return
		}
		budget--
		if budget <= 0 {
			if budget == 0 {
				add(n, loops, "budget", "unknown")
			}
			return
		}
		switch a.KindOf(n) {
		case "Expr.LocalDef":
			add(n, loops, "local definition", "unknown")
			walk(a.Child(n, "exp2"), loops)
			return
		case "Expr.Lambda", "Expr.Lazy":
			return
		case "Expr.Let":
			bindings[sym(n)] = a.Child(n, "exp1")
		case "Expr.ApplyLocalDef", "Expr.ApplySig", "Expr.ApplyClo":
			add(n, loops, a.KindOf(n), "unknown")
		case "Expr.ApplyOp":
			name, _ := a.Attr(n, "symUse")
			add(n, loops, name, "unknown")
		case "Expr.ApplyDef":
			name, _ := a.Attr(n, "symUse")
			args := a.ChildrenIn(n, "exps")
			if name == row.Def {
				recursive++
				tail = len(loops) == 0 && consumesTail(a, d, n)
			}
			for _, v := range args {
				walk(v, loops)
			}
			if name == "|>" && len(args) == 2 {
				invoke(args[1], args[0], loops, false)
				return
			}
			rule := operationRule(name)
			if rule.work != "" {
				add(n, loops, name, siteModel(loops, rule.work))
			} else if !rule.callback {
				add(n, loops, name, "unknown")
			}
			if rule.callback && len(args) > 0 {
				if rule.work != "" {
					loops = append(loops[:len(loops):len(loops)], fmt.Sprintf("%s@%d", name, a.Line[n]))
				}
				invoke(args[0], -1, loops, name == "List.foldLeft" || name == "List.foldRight")
			}
			return
		}
		for _, c := range a.Children(n) {
			walk(c, loops)
		}
	}
	walk(a.Child(d, "exp"), nil)
	if recursive == 1 && tail && budget > 0 {
		row.TailChain = true
		for i, s := range row.Sites {
			if s.Call == row.Def {
				row.Sites[i].Model = "O(n1)"
				continue
			}
			row.Sites[i].Loops = append([]string{"List.tail recursion"}, s.Loops...)
		}
	}
	row.Facts = factsOfCost(row)
	return row
}

func expandCost(rows map[string]costRow, name string, depth int) costRow {
	row := rows[name]
	row.Sites = nil
	stack := map[string]bool{}
	var visit func(string, int, []string, string)
	visit = func(key string, left int, outer []string, path string) {
		stack[key] = true
		defer delete(stack, key)
		for _, s := range rows[key].Sites {
			if len(row.Sites) >= 512 {
				if len(row.Sites) == 512 {
					row.Sites = append(row.Sites, costSite{Call: "truncated", Model: "unknown"})
				}
				return
			}
			s.Loops = append(outer[:len(outer):len(outer)], s.Loops...)
			if s.Call == key && rows[key].TailChain {
				s.Model = siteModel(s.Loops, "n")
				row.rank = max(row.rank, len(s.Loops)+1)
			} else if stack[s.Call] {
				s.Model = "recursive/unknown"
			} else if _, ok := rows[s.Call]; ok && len(rows[s.Call].Sites) > 0 && left > 0 && s.Model == "unknown" {
				visit(s.Call, left-1, s.Loops, path+fmt.Sprintf("%s@%d → ", s.Call, s.Line))
				continue
			} else if r := operationRule(s.Call); r.work != "" {
				s.Model = siteModel(s.Loops, r.work)
				rank := 1 + len(s.Loops)
				if r.work == "n²" {
					rank++
				}
				if rank > row.rank {
					row.rank = rank
				}
			}
			s.Call = path + s.Call
			row.Sites = append(row.Sites, s)
		}
	}
	visit(name, depth, nil, "")
	sort.SliceStable(row.Sites, func(i, j int) bool {
		x, y := row.Sites[i], row.Sites[j]
		known := func(s costSite) bool { return strings.HasPrefix(s.Model, "O(") }
		if known(x) != known(y) {
			return known(x)
		}
		return len(x.Loops) > len(y.Loops)
	})
	return row
}

const costUsage = "fge refactor complexity <Module.def | Module | --all> [--depth 0..3] [--limit N] [--profile FILE --names FILE --report FILE [--inclusive | --leaf SUBSTRING]] [--counts FILE] [--snapshot | --baseline FILE [--lint]] [--json]"

func runComplexity(out, diag *strings.Builder, root string, args []string) int {
	fail := func(msg string) int { fmt.Fprintln(diag, msg); return 1 }
	var baseline, counts, leaf string
	var snapshot, lint, inclusive bool
	var target, profile, names, report string
	depth, limit := -1, 10
	var all, jsonMode, self bool
	for len(args) > 0 {
		k := args[0]
		args = args[1:]
		switch k {
		case "--snapshot":
			snapshot = true
		case "--lint":
			lint = true
		case "--inclusive":
			inclusive = true
		case "--help":
			fmt.Fprintln(out, costUsage)
			return 0
		case "--self":
			self = true
		case "--all":
			all = true
		case "--json":
			jsonMode = true
		case "--leaf", "--baseline", "--counts", "--profile", "--report", "--names", "--limit", "--depth":
			if len(args) == 0 {
				return fail(costUsage)
			}
			v := args[0]
			args = args[1:]
			switch k {
			case "--leaf":
				leaf = v
			case "--baseline":
				baseline = v
			case "--counts":
				counts = v
			case "--profile":
				profile = v
			case "--report":
				report = v
			case "--names":
				names = v
			default:
				x, e := strconv.Atoi(v)
				if e != nil || x < 0 {
					return fail(costUsage)
				}
				if k == "--depth" {
					if x > 3 {
						return fail(costUsage)
					}
					depth = x
				} else {
					if x == 0 {
						return fail(costUsage)
					}
					limit = x
				}
			}
		default:
			if strings.HasPrefix(k, "-") || target != "" {
				return fail(costUsage)
			}
			target = k
		}
	}
	if all == (target != "") || lint && baseline == "" || snapshot && (!all || baseline != "" || counts != "" || profile != "") || self && inclusive || leaf != "" && (inclusive || self || profile == "") {
		return fail(costUsage)
	}
	if depth < 0 {
		depth = 0
		if !all {
			depth = 1
		}
	}
	var times map[string]complexityTime
	wantTime := self || inclusive || profile+names+report != ""
	if wantTime {
		if profile == "" || names == "" || report == "" {
			return fail(costUsage)
		}
	}
	a, e := loadComplexityAST(root)
	if e != nil {
		return fail(e.Error())
	}
	rows := map[string]costRow{}
	for _, d := range a.OfKind("Def") {
		r := inspectCost(a, d)
		rows[r.Def] = r
	}
	if wantTime {
		t, e := loadProfileOwners(profile, names, report, leaf, rows)
		if e != nil {
			return fail(e.Error())
		}
		times = t
		if leaf != "" {
			var matched float64
			for name, tm := range times {
				if _, ok := rows[name]; ok {
					matched += tm.SelfMS
				}
			}
			fmt.Fprintf(diag, "leaf %q 最寄りの定義に帰属 %.4f ms/frame、帰属不能 %.4f ms/frame\n", leaf, matched, times["(unattributed)"].SelfMS)
		}
	}
	if snapshot {
		if e := json.NewEncoder(out).Encode(snapshotCosts(root, rows)); e != nil {
			return fail(e.Error())
		}
		return 0
	}
	var before costSnapshot
	if baseline != "" {
		if e := readCostJSON(baseline, &before); e != nil {
			return fail(e.Error())
		}
		if before.Version != 1 || len(before.Functions) == 0 {
			return fail("比較用 snapshot が不正です")
		}
	}
	var counters map[string]costCounter
	if counts != "" {
		counters, e = readCounters(counts, rows)
		if e != nil {
			return fail(e.Error())
		}
	}
	matched := false
	_, exact := rows[target]
	var result []costRow
	for name := range rows {
		if !all && name != target && (exact || !strings.HasPrefix(name, target+".")) {
			continue
		}
		matched = true
		if leaf != "" && times[name].SelfMS == 0 {
			continue
		}
		r := expandCost(rows, name, depth)
		if c, ok := counters[name]; ok {
			r.Counter = &c
		}
		if baseline != "" {
			r.Warnings = costWarnings(r.Facts, before.Functions[name])
			if len(r.Warnings) == 0 {
				continue
			}
		}
		if t, ok := times[name]; ok && (leaf == "" || t.SelfMS > 0) {
			r.Time = &t
		}
		result = append(result, r)
	}
	if !matched {
		return fail("対象の関数がありません")
	}
	if len(result) == 0 {
		if jsonMode {
			fmt.Fprintln(out, "[]")
		} else if leaf != "" {
			fmt.Fprintln(out, "該当する標本なし")
		} else {
			fmt.Fprintln(out, "走査・生成候補の増加なし")
		}
		return 0
	}
	sort.Slice(result, func(i, j int) bool { return higherCost(result[i], result[j], inclusive) })
	for i := range result {
		result[i].Priority = i + 1
	}
	exit := 0
	if lint {
		exit = 1
	}
	if times != nil && result[0].Time == nil {
		fmt.Fprintln(diag, "対象に一致するCPUサンプルなし")
	}
	if len(result) > limit {
		result = result[:limit]
	}
	if jsonMode {
		if leaf != "" {
			for i := range result {
				r := &result[i]
				r.LeafFilter = leaf
				r.AttributedMS = &r.Time.SelfMS
				r.Time = nil
			}
		}
		if e := json.NewEncoder(out).Encode(result); e != nil {
			return fail(e.Error())
		}
		return exit
	}
	fmt.Fprintln(out, "操作別の最悪時モデル（要素処理を定数と仮定）。n1, n2… は外側からの入力長。関数全体の上界は未確定。")
	for _, r := range result {
		fmt.Fprintf(out, "#%d %s  %s", r.Priority, r.Def, r.File)
		if r.Time == nil {
			fmt.Fprint(out, "  CPU未計測")
		}
		if r.Counter != nil {
			fmt.Fprintf(out, "  calls=%d input=%d iterations=%d", r.Counter.Calls, r.Counter.Input, r.Counter.Iterations)
		}
		fmt.Fprintf(out, "  生成候補=%d (反復内%d)", r.Facts.Collections, r.Facts.InLoop)
		if len(r.Warnings) > 0 {
			fmt.Fprint(out, "  ", strings.Join(r.Warnings, " / "))
		}
		if r.Time != nil {
			if leaf != "" {
				fmt.Fprintf(out, "  最寄りの定義に帰属 %.4f ms/frame", r.Time.SelfMS)
			} else {
				fmt.Fprintf(out, "  self %.4f / inclusive %.4f ms/frame", r.Time.SelfMS, r.Time.InclusiveMS)
			}
		}
		fmt.Fprintln(out)
		for i, s := range r.Sites {
			if i >= 6 {
				fmt.Fprintf(out, "  ほか%d件 (--json)\n", len(r.Sites)-i)
				break
			}
			fmt.Fprintf(out, "  %s %s:%d\n", s.Model, strings.Join(append(s.Loops[:len(s.Loops):len(s.Loops)], s.Call), " → "), s.Line)
		}
	}
	return exit
}
