package gates

import (
	"path/filepath"
	"strings"
	"testing"
	"time"
)

func TestSlowNoteTable(t *testing.T) {
	prev := Entry{Secs: 158, At: time.Date(2026, 12, 1, 10, 0, 0, 0, time.UTC)}
	cases := []struct {
		name    string
		g       Gate
		x       Result
		want    string // 含む字。"" なら知らせが出ない
		notWant string
	}{
		{"前の緑が無い", Gate{Make: "go-test-full"}, Result{ID: "go-test-full", Took: 600 * time.Second}, "", ""},
		{"1.5 倍未満", Gate{Make: "go-test-full"}, Result{ID: "go-test-full", Prev: prev, HasPrev: true, Took: 230 * time.Second}, "", ""},
		{"差が 30 秒未満", Gate{Make: "g"}, Result{ID: "g", Prev: Entry{Secs: 10}, HasPrev: true, Took: 39 * time.Second}, "", ""},
		{"ledgerから使った門", Gate{Make: "go-test-full"}, Result{ID: "go-test-full", Used: true, Prev: prev, HasPrev: true, Took: 600 * time.Second}, "", ""},
		{"赤は比べない", Gate{Make: "go-test-full"}, Result{ID: "go-test-full", Code: 1, Prev: prev, HasPrev: true, Took: 600 * time.Second}, "", ""},
		{"延びた", Gate{Make: "go-test-full"}, Result{ID: "go-test-full", Line: "make go-test-full", Prev: prev, HasPrev: true, Took: 250 * time.Second},
			"延びた: go-test-full 2m38s → 4m10s（前の緑 ", "調べるなら bin/fge jvm-profile -- make go-test-full"},
		{"画面を開く門は案内を付けない", Gate{Make: "x", GUI: true}, Result{ID: "x", Line: "make x", Prev: prev, HasPrev: true, Took: 250 * time.Second},
			"延びた: x ", ""},
	}
	for _, c := range cases {
		got := SlowNote(c.g, c.x)
		if c.want == "" {
			if got != "" {
				t.Errorf("%s: 知らせが出た: %s", c.name, got)
			}
			continue
		}
		if !strings.Contains(got, c.want) {
			t.Errorf("%s: %q に %q が無い", c.name, got, c.want)
		}
		hasHint := strings.Contains(got, "調べるなら")
		if c.notWant == "" && hasHint {
			t.Errorf("%s: 案内が付いた: %s", c.name, got)
		}
		if c.notWant != "" && !strings.Contains(got, c.notWant) {
			t.Errorf("%s: 案内が無い: %s", c.name, got)
		}
	}
}

func TestLatestIgnoresTreeAndTakesNewest(t *testing.T) {
	l := &Ledger{Path: filepath.Join(t.TempDir(), "passed.tsv")}
	old := time.Date(2026, 12, 1, 0, 0, 0, 0, time.UTC)
	for _, e := range []Entry{
		{"t1", "g", "a", old, 100},
		{"t2", "g", "a", old.Add(time.Hour), 120},
		{"t3", "g", "b", old.Add(2 * time.Hour), 999},
	} {
		if err := l.Add(e); err != nil {
			t.Fatal(err)
		}
	}
	e, ok := l.Latest("g", "a")
	if !ok || e.Secs != 120 || e.Tree != "t2" {
		t.Fatalf("%+v %v", e, ok)
	}
	if _, ok := l.Latest("g", "zzz"); ok {
		t.Fatal("別の引数を拾った")
	}
}
