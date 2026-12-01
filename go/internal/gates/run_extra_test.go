package gates

import (
	"strings"
	"testing"
)

// FailFast は最初の赤で残りを流さない（release-verify は前の make の並びと同じく最初の赤で止まる）。
func TestFailFastStopsAtTheFirstRed(t *testing.T) {
	fe := &fakeExec{codes: map[string]int{"a": 2}}
	var out strings.Builder
	r := &Runner{Out: &out, Err: &out, Exec: fe.run, FailFast: true}
	code := r.Run([]Gate{{ID: "a", Make: "a"}, {ID: "b", Make: "b"}}, "", nil, false)
	if code != 1 || len(fe.ran) != 1 {
		t.Errorf("code=%d ran=%v", code, fe.ran)
	}
}

// 表に無い make の口の名前は、その口をそのまま流す門になる（make release TEST=<口> の古い書き方）。
func TestByMakeNamesKeepsUnknownTargets(t *testing.T) {
	all := []Gate{{ID: "sync", Make: "sync"}, {ID: "lint:x", Make: "lint"}}
	got := ByMakeNames(all, []string{"sync", "lint", "my-test"})
	if len(got) != 3 || got[0].About != "" || got[1].ID != "lint" || got[2].Make != "my-test" {
		t.Errorf("got %+v", got)
	}
}
