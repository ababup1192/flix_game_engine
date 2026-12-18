package plugins

import (
	"os"
	"slices"
	"strings"
	"testing"
)

func TestSelectionMatrix(t *testing.T) {
	ds, err := Load("../../..")
	if err != nil {
		t.Fatal(err)
	}
	names := map[string]bool{}
	for _, d := range ds {
		names[d.Name] = true
	}
	load := func(file string) [][]string {
		data, err := os.ReadFile("testdata/" + file + ".tsv")
		if err != nil {
			t.Fatal(err)
		}
		var out [][]string
		for _, s := range strings.Split(strings.TrimSpace(string(data)), "\n") {
			row := strings.Split(s, "\t")
			for _, name := range strings.Fields(row[0]) {
				if !names[name] {
					t.Fatal(name)
				}
			}
			out = append(out, row)
		}
		return out
	}
	single := load("selection")
	multi := load("scenarios")
	paraphrases := load("paraphrase")
	for _, r := range single {
		delete(names, r[0])
	}
	if len(names) > 0 || len(single) != len(ds) {
		t.Fatal("update selection.tsv", names)
	}
	pairs := [][]string{}
	for i, a := range single {
		for _, b := range single[:i] {
			pairs = append(pairs, []string{a[0] + " " + b[0], a[1], b[1]})
		}
	}
	for _, usage := range []bool{false, true} {
		x := buildIndex(ds, usage)
		for _, split := range []bool{false, true} {
			total := 0.0
			for k, rows := range [][][]string{single, pairs, multi, paraphrases} {
				exact, covered, hits, count := 0, 0, 0, 0
				for _, r := range rows {
					want := strings.Fields(r[0])
					n := len(want)
					ids := x.rank(r[1:], split, n+2)
					a, b := 0, 0
					for j, id := range ids {
						if slices.Contains(want, ds[id].Name) {
							b++
							if j < n {
								a++
							}
						}
					}
					if a == n {
						exact++
					}
					if b == n {
						covered++
					}
					hits += a
					count += n
				}
				score := (50*float64(exact)+20*float64(covered))/float64(len(rows)) + 30*float64(hits)/float64(count)
				total += score * []float64{0.25, 0.35, 0.4, 0}[k]
				t.Logf("%d exact=%d/%d coverage=%d hit=%d/%d score=%.2f", k, exact, len(rows), covered, hits, count, score)
			}
			t.Logf("usage=%v split=%v total=%.2f", usage, split, total)
		}
	}
}

func TestRecommend(t *testing.T) {
	ds := []Decl{{Name: "a", Summary: "体力"}, {Name: "b", Summary: "体力回復"}, {Name: "c", Summary: "行動順"}}
	got := Recommend(ds, []string{"体力", "行動順"})
	if len(got) != 3 || got[0].Name != "a" || got[1].Name != "c" || got[2].Name != "b" {
		t.Fatal(got)
	}
	if len(Recommend(ds, []string{"未知"})) != 0 {
		t.Fatal("unexpected match")
	}
}
