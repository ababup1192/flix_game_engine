package shape

import (
	"fmt"
	"io"
	"sort"
	"strings"
)

// 細かい部品の同じ組み合わせを数える（plans/fge-shape.md 4 節の 5「部品を育てる」）。
// 組み合わせは 1 つの部品の列（parts・group の children）に直に並ぶ細かい部品の type の多重集合。
// 何度も出る組み合わせは、中くらいの部品へ格上げする候補（決めるのは engine の側）。

// fineTypes は細かい部品。group・use・marker は形を持たないか他を呼ぶだけなので数えない。
var fineTypes = map[string]bool{
	"box": true, "cylinder": true, "sphere": true, "torus": true, "lathe": true,
	"extrude": true, "sweep": true, "loft": true, "quad": true,
}

// ComboSeen は 1 つの組み合わせが出た所。
type ComboSeen struct {
	Combo string `json:"combo"`
	Where string `json:"where"`
}

// ComboCount は組み合わせと出た回数・出た所。
type ComboCount struct {
	Combo string   `json:"combo"`
	Count int      `json:"count"`
	Where []string `json:"where"`
}

// Combos は doc の中の、細かい部品が 2 つ以上並ぶ列の組み合わせを出た順に返す。
// WhyNot: use で呼んだ別のファイルの部品は数えない（写した先で数えると、呼ぶたびに同じ物が増える）。
// 呼び出しの前の doc（checkOne の結果）を渡す。
func Combos(doc map[string]any) []ComboSeen {
	var out []ComboSeen
	out = collectCombos(doc["parts"], "parts", out)
	defs, _ := doc["defs"].(map[string]any)
	for _, k := range sortedKeys(defs) {
		out = collectPart(defs[k], "defs."+k, out)
	}
	return out
}

func collectCombos(v any, path string, out []ComboSeen) []ComboSeen {
	parts := asList(v)
	if key := comboKey(parts); key != "" {
		out = append(out, ComboSeen{key, path})
	}
	for i, p := range parts {
		out = collectPart(p, fmt.Sprintf("%s[%d]", path, i), out)
	}
	return out
}

func collectPart(v any, path string, out []ComboSeen) []ComboSeen {
	p, ok := v.(map[string]any)
	if !ok || p["type"] != "group" {
		return out
	}
	return collectCombos(p["children"], path+".children", out)
}

// comboKey は "box×2 + cylinder" の形。細かい部品が 2 つ未満なら空。
func comboKey(parts []any) string {
	n := map[string]int{}
	total := 0
	for _, v := range parts {
		p, _ := v.(map[string]any)
		if t, _ := p["type"].(string); fineTypes[t] {
			n[t]++
			total++
		}
	}
	if total < 2 {
		return ""
	}
	names := make([]string, 0, len(n))
	for t := range n {
		names = append(names, t)
	}
	sort.Strings(names)
	for i, t := range names {
		if n[t] > 1 {
			names[i] = fmt.Sprintf("%s×%d", t, n[t])
		}
	}
	return strings.Join(names, " + ")
}

// CountCombos は出た所の列を組み合わせごとにまとめ、回数の多い順（同じなら名前の順）に並べる。
func CountCombos(seen []ComboSeen) []ComboCount {
	idx := map[string]int{}
	var out []ComboCount
	for _, s := range seen {
		i, ok := idx[s.Combo]
		if !ok {
			i = len(out)
			idx[s.Combo] = i
			out = append(out, ComboCount{Combo: s.Combo})
		}
		out[i].Count++
		out[i].Where = append(out[i].Where, s.Where)
	}
	sort.SliceStable(out, func(a, b int) bool {
		if out[a].Count != out[b].Count {
			return out[a].Count > out[b].Count
		}
		return out[a].Combo < out[b].Combo
	})
	return out
}

// partTypes は doc の中で使った部品の type の数（use で呼んだ別のファイルは数えない）。
func partTypes(doc map[string]any, n map[string]int) {
	var walk func(v any)
	walk = func(v any) {
		for _, e := range asList(v) {
			p, _ := e.(map[string]any)
			if t, ok := p["type"].(string); ok {
				n[t]++
			}
			walk(p["children"])
		}
	}
	walk(doc["parts"])
	defs, _ := doc["defs"].(map[string]any)
	for _, k := range sortedKeys(defs) {
		walk([]any{defs[k]})
	}
}

// Stats は複数の Doc の組み合わせを数えて表を書く（bin/fge shape --stats）。戻り値は読めなかったファイルの数。
func Stats(o Options, out io.Writer) (int, error) {
	files, err := ExpandInputs(o.Inputs)
	if err != nil {
		return 0, err
	}
	if len(files) == 0 {
		return 0, fmt.Errorf("*.shape.json が無い")
	}
	var seen []ComboSeen
	types := map[string]int{}
	bad := 0
	for _, f := range files {
		ck, err := checkOne(f)
		if err != nil {
			fmt.Fprintf(out, "%s: %v\n", f, err)
			bad++
			continue
		}
		for _, s := range Combos(ck.Doc) {
			seen = append(seen, ComboSeen{s.Combo, rel(o.Cwd, f) + ": " + s.Where})
		}
		partTypes(ck.Doc, types)
	}
	writeStats(out, len(files)-bad, CountCombos(seen), types)
	return bad, nil
}

func writeStats(out io.Writer, docs int, combos []ComboCount, types map[string]int) {
	fmt.Fprintf(out, "shape --stats: Doc %d 本\n", docs)
	fmt.Fprintln(out, "部品の数:")
	for _, t := range sortedCountKeys(types) {
		kind := "中くらい"
		switch {
		case fineTypes[t]:
			kind = "細かい"
		case t == "group" || t == "use" || t == "marker":
			kind = "まとめ・呼び出し・印"
		}
		fmt.Fprintf(out, "  %-14s %4d  %s\n", t, types[t], kind)
	}
	if len(combos) == 0 {
		fmt.Fprintln(out, "細かい部品の組み合わせ: なし（細かい部品が 2 つ以上並ぶ列が無い）")
		return
	}
	fmt.Fprintln(out, "細かい部品の組み合わせ（1 つの列に直に並ぶ物・多い順。何度も出る物は中くらいの部品へ格上げする候補）:")
	for _, c := range combos {
		fmt.Fprintf(out, "  %3d 回  %s\n", c.Count, c.Combo)
		for _, w := range c.Where {
			fmt.Fprintf(out, "          %s\n", w)
		}
	}
}

func sortedCountKeys(n map[string]int) []string {
	ks := make([]string, 0, len(n))
	for k := range n {
		ks = append(ks, k)
	}
	sort.Slice(ks, func(a, b int) bool {
		if n[ks[a]] != n[ks[b]] {
			return n[ks[a]] > n[ks[b]]
		}
		return ks[a] < ks[b]
	})
	return ks
}
