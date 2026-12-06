package main

import (
	"fmt"
	"strings"
	"testing"
)

func catchAllRead(files map[string]string) func(string) ([]string, error) {
	return func(f string) ([]string, error) {
		s, ok := files[f]
		if !ok {
			return nil, fmt.Errorf("no file %s", f)
		}
		return strings.Split(s, "\n"), nil
	}
}

// 1 行目が match の頭（site.Line=1）、最後の行が閉じ括弧（EndLine=行数）。
func catchAllSiteOf(file, src string) catchAllSite {
	return catchAllSite{File: file, Line: 1, EndLine: len(strings.Split(src, "\n")), Owner: "A.f"}
}

func TestJudgeCatchAllMarks(t *testing.T) {
	cases := []struct {
		name   string
		src    string
		want   string // 空なら問題なし。あれば最初の 1 件に含まれる語
		marked int
	}{
		{"直前の行の印", "match x {\n    case A => 1\n    // catch-all-ok: 問うのは A だけ\n    case _ => 2\n}", "", 1},
		{"行末の印", "match x {\n    case A => 1\n    case other => other // catch-all-ok: 剥がすだけ\n}", "", 1},
		{"印が無い", "match x {\n    case A => 1\n    case _ => 2\n}", "src/a.flix:3: A.f の catch-all に印が無い。腕を全部書く", 0},
		{"理由が空", "match x {\n    case A => 1\n    // catch-all-ok:\n    case _ => 2\n}", "印に理由が無い", 0},
		{"WhyNot では通らない", "match x {\n    case A => 1\n    // WhyNot: 並べない\n    case _ => 2\n}", "印が無い", 0},
		{"2 行前の印は届かない", "match x {\n    case A => 1\n    // catch-all-ok: 離れた印\n    // 説明\n    case _ => 2\n}", "印が無い", 0},
		{"ガードつきの変数の腕", "match x {\n    case A => 1\n    // catch-all-ok: 速い道\n    case y if y > 0 => 2\n}", "", 1},
		{"入れ子の case _ は見ない", "match x {\n    case A => match y {\n        case _ => 1\n    }\n    // catch-all-ok: 外側だけ\n    case _ => 2\n}", "", 1},
		{"型の腕は catch-all でない", "match x {\n    case A => 1\n    case B(z) => 2\n}", "腕の行を読めない", 0},
	}
	for _, c := range cases {
		files := map[string]string{"src/a.flix": c.src}
		marks, _, got := judgeCatchAllMarks([]catchAllSite{catchAllSiteOf("src/a.flix", c.src)}, catchAllRead(files))
		if c.want == "" {
			if len(got) != 0 || len(marks) != c.marked {
				t.Errorf("%s: 止まらないはずが %v（印 %d）", c.name, got, len(marks))
			}
			continue
		}
		if len(got) == 0 || !strings.Contains(got[0], c.want) {
			t.Errorf("%s: %q を含む理由を期待、実際は %v", c.name, c.want, got)
		}
	}
}

func TestJudgeCatchAllMarksSkipsTest(t *testing.T) {
	src := "match x {\n    case A => 1\n    case _ => 2\n}"
	s := catchAllSiteOf("engine_world/test/T.flix", src)
	_, _, got := judgeCatchAllMarks([]catchAllSite{s}, catchAllRead(map[string]string{}))
	if len(got) != 0 {
		t.Errorf("test は見ないはずが %v", got)
	}
}

func TestStaleCatchAllMarks(t *testing.T) {
	found := map[string][]int{"src/a.flix": {3, 8}}
	got := staleCatchAllMarks(found, map[string]bool{"src/a.flix:3": true})
	if len(got) != 1 || !strings.Contains(got[0], "src/a.flix:8: 印が古い") {
		t.Errorf("使われない印 1 件だけを期待、実際は %v", got)
	}
	if got := staleCatchAllMarks(found, map[string]bool{"src/a.flix:3": true, "src/a.flix:8": true}); len(got) != 0 {
		t.Errorf("全部使われているのに %v", got)
	}
}

func TestMarkReason(t *testing.T) {
	cases := []struct {
		line, reason string
		found        bool
	}{
		{"    // catch-all-ok: 理由", "理由", true},
		{"    case _ => x // catch-all-ok: 理由 2", "理由 2", true},
		{"    // catch-all-ok:", "", true},
		{"    // WhyNot: x", "", false},
		{"    case _ => x", "", false},
	}
	for _, c := range cases {
		r, f := markReason(c.line)
		if r != c.reason || f != c.found {
			t.Errorf("%q: got (%q,%v)", c.line, r, f)
		}
	}
}
