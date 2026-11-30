package main

import (
	"reflect"
	"strings"
	"testing"

	"github.com/ababup1192/flixlint/go/refactor"
)

// fakeNode は fakeAst の節 1 つ。
type fakeNode struct {
	kind, slot string
	parent     int32
	attrs      map[string]string
	typ        int32
	line       int
	owner      string
}

// fakeAst は record のパターンの節だけを持つ汎用の AST（型の行は heads・labels で引く）。
type fakeAst struct {
	nodes  []fakeNode
	heads  map[int32][]string
	labels map[int32][]string
	alias  map[int32]string // 型の行 → 開いた先が同じ alias
}

func (a fakeAst) OfKind(kind string) []int32 {
	var out []int32
	for i, n := range a.nodes {
		if n.kind == kind {
			out = append(out, int32(i))
		}
	}
	return out
}
func (a fakeAst) KindOf(n int32) string { return a.nodes[n].kind }
func (a fakeAst) ChildrenIn(n int32, slot string) []int32 {
	var out []int32
	for i, c := range a.nodes {
		if c.parent == n && c.slot == slot {
			out = append(out, int32(i))
		}
	}
	return out
}
func (a fakeAst) Child(n int32, slot string) int32 {
	if cs := a.ChildrenIn(n, slot); len(cs) > 0 {
		return cs[0]
	}
	return -1
}
func (a fakeAst) Attr(n int32, name string) (string, bool) {
	v, ok := a.nodes[n].attrs[name]
	return v, ok
}
func (a fakeAst) SpanOf(n int32) refactor.Row {
	return refactor.Row{File: "src/R.flix", Line: a.nodes[n].line, Col: 13}
}
func (a fakeAst) RootName(n int32) string        { return a.nodes[n].owner }
func (a fakeAst) TypeOf(n int32) int32           { return a.nodes[n].typ }
func (a fakeAst) TypeHeads(t int32) []string     { return a.heads[t] }
func (a fakeAst) AliasOf(t int32, s string) bool { return a.alias[t] == s }
func (a fakeAst) ParentOf(n int32) int32         { return a.nodes[n].parent }
func (a fakeAst) RecordFields(t int32) ([]refactor.RecordField, bool) {
	ls, ok := a.labels[t]
	var out []refactor.RecordField
	for _, l := range ls {
		out = append(out, refactor.RecordField{Label: l})
	}
	return out, ok
}

// recordPat は {labels | tail} のパターンを a に足す（tail は Pattern.Wild・Pattern.Var・"" は閉じた形）。
func (a *fakeAst) recordPat(line int, owner string, typ int32, parent int32, tail string, labels ...string) int32 {
	n := int32(len(a.nodes))
	a.nodes = append(a.nodes, fakeNode{kind: "Pattern.Record", parent: parent, typ: typ, line: line, owner: owner})
	for _, l := range labels {
		a.nodes = append(a.nodes, fakeNode{kind: "Pattern.Record.RecordLabelPattern", slot: "pats", parent: n, attrs: map[string]string{"label": l}})
	}
	switch tail {
	case "Pattern.Wild":
		a.nodes = append(a.nodes, fakeNode{kind: tail, slot: "pat", parent: n})
	case "Pattern.Var":
		a.nodes = append(a.nodes, fakeNode{kind: tail, slot: "pat", parent: n, attrs: map[string]string{"sym": "rest$12"}})
	}
	return n
}

func stateAst() *fakeAst {
	return &fakeAst{
		heads:  map[int32][]string{1: {"R.State"}, 2: {"Record"}, 3: {"Record"}},
		labels: map[int32][]string{2: {"a", "b", "c"}, 3: {"x"}},
		alias:  map[int32]string{1: "R.State", 2: "R.State"},
	}
}

// 型の名前が残るパターンも、欄の組で当たる（推論で開かれた）パターンも、欄を問わず全部並ぶ。
func TestFindRecordPatternsListsEveryPatternOfTheType(t *testing.T) {
	a := stateAst()
	a.recordPat(10, "R.f", 1, -1, "Pattern.Wild", "a")
	a.recordPat(20, "R.g", 2, -1, "Pattern.Wild", "b", "c")
	a.recordPat(30, "R.h", 3, -1, "Pattern.Wild", "x")
	got := findRecordPatterns(a, patternTarget{sym: "R.State", kind: "alias", key: "a,b,c"})
	var owners []string
	for _, p := range got {
		owners = append(owners, p.Owner)
	}
	if !reflect.DeepEqual(owners, []string{"R.f", "R.g"}) {
		t.Errorf("owners = %v", owners)
	}
}

// パターンに書いた欄の並びと `| _`・`| 名前`・閉じた形が答えに出る。
func TestFindRecordPatternsReportsFieldsAndRest(t *testing.T) {
	a := stateAst()
	a.recordPat(10, "R.f", 1, -1, "Pattern.Wild", "c", "a")
	a.recordPat(20, "R.g", 1, -1, "Pattern.Var", "b")
	a.recordPat(30, "R.h", 1, -1, "", "a", "b", "c")
	var texts []string
	for _, p := range findRecordPatterns(a, patternTarget{sym: "R.State", kind: "alias", key: "a,b,c"}) {
		texts = append(texts, p.text())
	}
	want := []string{"{ c, a | _ }", "{ b | rest }", "{ a, b, c }"}
	if !reflect.DeepEqual(texts, want) {
		t.Errorf("texts = %v", texts)
	}
}

// 欄の組が同じ別の型がある時、型の名前が残っていないパターンは決めずに ? の側へ回す。
func TestFindRecordPatternsLeavesSameShapeMatchesUnsure(t *testing.T) {
	a := stateAst()
	a.recordPat(10, "R.f", 1, -1, "Pattern.Wild", "a")
	a.recordPat(20, "R.g", 2, -1, "Pattern.Wild", "b")
	got := findRecordPatterns(a, patternTarget{sym: "R.State", kind: "alias", key: "a,b,c", others: []string{"src/Other.flix"}})
	if len(got) != 2 || !got[0].Sure || got[1].Sure {
		t.Errorf("got = %+v", got)
	}
}

// enum の case の record は、その case を当てる Pattern.Tag の中のパターンが当たる。
func TestFindRecordPatternsMatchesCasePayload(t *testing.T) {
	a := stateAst()
	a.nodes = append(a.nodes, fakeNode{kind: "Pattern.Tag", parent: -1, attrs: map[string]string{"symUse": "R.Scene.Fight"}})
	a.recordPat(40, "R.view", 3, 0, "Pattern.Wild", "x")
	got := findRecordPatterns(a, patternTarget{sym: "R.Scene.Fight", kind: "case", key: "hp,x"})
	if len(got) != 1 || got[0].Line != 40 {
		t.Errorf("got = %+v", got)
	}
}

// --label を省いた usages --receiver T --what pattern だけを受け持ち、--label がある時は flixlint へ渡す。
func TestParsePatternQueryTakesOnlyTheLabelFreeForm(t *testing.T) {
	cases := map[string]bool{
		"usages --receiver R.State --what pattern":           true,
		"usages --receiver R.State --what pattern --label a": false,
		"usages --label a --what pattern":                    false,
		"usages R.State --what pattern":                      false,
		"show R.State":                                       false,
	}
	for line, want := range cases {
		if _, ok, _ := parsePatternQuery(strings.Fields(line)); ok != want {
			t.Errorf("%s: ok = %v", line, ok)
		}
	}
}

// --label を省いて pattern 以外の種類も並べた時は、欄ごとに引くよう断る。
func TestParsePatternQueryRefusesOtherKindsWithoutLabel(t *testing.T) {
	_, ok, msg := parsePatternQuery(strings.Fields("usages --receiver R.State --what pattern,read"))
	if ok || !strings.Contains(msg, "--label") {
		t.Errorf("ok = %v msg = %q", ok, msg)
	}
}

// 答えの数の行は、分解している所の数と、残りを | で受ける物の数を言う。
func TestWritePatternUsagesCountsSitesAndOpenPatterns(t *testing.T) {
	var out strings.Builder
	ps := []RecordPattern{
		{File: "src/R.flix", Line: 1, Col: 1, Owner: "R.f", Fields: []string{"a"}, Rest: "| _", Sure: true},
		{File: "src/R.flix", Line: 2, Col: 1, Owner: "R.g", Fields: []string{"a", "b", "c"}, Sure: true},
	}
	writePatternUsages(&out, t.TempDir(), patternTarget{sym: "R.State", kind: "alias", decl: "src/R.flix:3:5"}, ps, patternQuery{limit: 10})
	if !strings.Contains(out.String(), "2 か所（残りを | で受ける 1・閉じた 1）") {
		t.Errorf("out = %s", out.String())
	}
}
