package main

import (
	"github.com/ababup1192/flixlint/go/refactor"
	"os"
	"strings"
	"testing"
)

func TestComplexityCallChain(t *testing.T) {
	rows := map[string]costRow{
		"A": {Sites: []costSite{{"B", 1, []string{"List.map@1"}, "unknown"}, {"List.length", 2, nil, ""}}},
		"B": {Sites: []costSite{{"List.memberOf", 3, nil, ""}, {"A", 4, nil, "unknown"}}},
	}
	if r := expandCost(rows, "A", 0); r.rank != 1 {
		t.Fatal(r)
	}
	r := expandCost(rows, "A", 2)
	if len(r.Sites) != 3 || r.Sites[0].Model != "O(n1 × n2)" || r.Sites[1].Model != "O(n1)" || r.Sites[2].Model != "recursive/unknown" {
		t.Fatal(r)
	}
	if len(rows["B"].Sites[0].Loops) != 0 {
		t.Fatal("mutated shared summary")
	}
}
func TestComplexityFlags(t *testing.T) {
	for _, args := range [][]string{nil, {"A", "--all"}, {"A", "--depth", "4"}, {"A", "--profile", "foo"}, {"--all", "--self"}} {
		var o, e strings.Builder
		if runComplexity(&o, &e, "", args) == 0 || !strings.Contains(e.String(), "complexity") {
			t.Fatal(args, e.String())
		}
	}
}

// Exercise actual compiler-generated Let/Lambda nodes without requiring Java on unit-test runs.
func TestComplexityResolvedPipes(t *testing.T) {
	if os.Getenv("FGE_TEST_RESOLVED") == "" {
		t.Skip("set FGE_TEST_RESOLVED to flixlint src with engine checkout")
	}
	a, err := refactor.LoadAst("../build/refactor/generic-resolved", os.Getenv("FGE_TEST_RESOLVED"))
	if err != nil {
		t.Fatal(err)
	}
	checked := false
	for _, d := range a.OfKind("Def") {
		if a.RootName(d) == "Render3d.ScenePlan.refreshFrom" {
			checked = inspectCost(a, d).TailChain
			break
		}
	}
	if !checked {
		t.Fatal("missing list tail bound")
	}
	for _, d := range a.OfKind("Def") {
		if a.RootName(d) != "Render.Internal.PassReads.passReadNames" {
			continue
		}
		row := inspectCost(a, d)
		found := map[string]string{}
		for _, s := range row.Sites {
			found[s.Call] = s.Model
		}
		if found["List.map"] != "O(n1 × n2)" || found["List.flatMap"] != "O(n1)" || found["List.distinct"] != "O(n1²)" {
			t.Fatal(row)
		}
		return
	}
	t.Fatal("missing engine fixture")
}

func TestComplexityPriority(t *testing.T) {
	parent := costRow{Time: &complexityTime{SelfMS: 0.01, InclusiveMS: 1}}
	child := costRow{Time: &complexityTime{SelfMS: 0.1, InclusiveMS: 0.1}}
	if !higherCost(child, parent, false) || !higherCost(parent, child, true) || higherCost(costRow{rank: 8}, child, false) {
		t.Fatal("priority")
	}
	r := costRow{Sites: []costSite{{"List.map", 2, []string{"List.filter"}, "O(n1 × n2)"}, {"List.distinct", 4, nil, "O(n1²)"}}}
	f := factsOfCost(r)
	if f.InLoop != 1 || f.Collections != 2 || len(costWarnings(f, costFacts{})) != 3 || len(costWarnings(f, f)) != 0 {
		t.Fatal(f)
	}
}
