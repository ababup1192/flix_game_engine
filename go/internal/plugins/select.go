package plugins

import (
	"math"
	"sort"
	"strings"
	"unicode"
)

// Index the manifest only. Preserve Japanese text without a tokenizer dictionary.
func grams(s string) map[string]bool {
	g := map[string]bool{}
	prev := ""
	for _, r := range strings.ToLower(s) {
		if !unicode.IsLetter(r) && !unicode.IsDigit(r) {
			prev = ""
			continue
		}
		c := string(r)
		g[c] = true
		if prev != "" {
			g[prev+c] = true
		}
		prev = c
	}
	return g
}

type index struct {
	docs    []map[string]bool
	weights map[string]float64
}

func buildIndex(ds []Decl, usage bool) index {
	x := index{weights: map[string]float64{}}
	for _, d := range ds {
		s := d.Name + " " + d.Summary
		if usage {
			s += " " + d.Usage
		}
		g := grams(s)
		x.docs = append(x.docs, g)
		for w := range g {
			x.weights[w]++
		}
	}
	for w, n := range x.weights {
		a := math.Log((1 + float64(len(ds))) / (1 + n))
		if len([]rune(w)) == 1 {
			a *= 0.12
		}
		x.weights[w] = a
	}
	return x
}
func (x index) rank(parts []string, split bool, limit int) []int {
	if !split {
		parts = []string{strings.Join(parts, " ")}
	}
	lists := [][]int{}
	for _, part := range parts {
		scores := make([]float64, len(x.docs))
		ids := []int{}
		keys := []string{}
		for w := range grams(part) {
			keys = append(keys, w)
		}
		sort.Strings(keys)
		for i, d := range x.docs {
			for _, w := range keys {
				if d[w] {
					scores[i] += x.weights[w]
				}
			}
			if scores[i] > 0 {
				ids = append(ids, i)
			}
		}
		sort.SliceStable(ids, func(i, j int) bool { return scores[ids[i]] > scores[ids[j]] })
		lists = append(lists, ids)
	}
	seen := map[int]bool{}
	out := []int{}
	for round := 0; round < len(x.docs); round++ {
		for _, ids := range lists {
			if round < len(ids) && !seen[ids[round]] {
				id := ids[round]
				seen[id] = true
				out = append(out, id)
				if len(out) == limit {
					return out
				}
			}
		}
	}
	return out
}

// Recommend takes one responsibility per argument. No transitive installation.
func Recommend(ds []Decl, parts []string) []Decl {
	ids := buildIndex(ds, false).rank(parts, true, len(parts)+2)
	out := make([]Decl, 0, len(ids))
	for _, i := range ids {
		out = append(out, ds[i])
	}
	return out
}
