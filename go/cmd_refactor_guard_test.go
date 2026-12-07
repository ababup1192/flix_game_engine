package main

import (
	"strings"
	"testing"

	"github.com/ababup1192/flixlint/go/refactor"
)

func TestRunGuardedRebuildsDeclsAndRetriesWhenIndexIsStale(t *testing.T) {
	var calls [][]string
	orig := refactorRun
	defer func() { refactorRun = orig }()
	refactorRun = func(out, errOut *strings.Builder, root string, rest []string, opts refactor.Options) int {
		calls = append(calls, rest)
		if len(calls) == 1 {
			var s []string
			_ = s[117]
		}
		out.WriteString("ok")
		return 0
	}
	var out, errOut strings.Builder
	code := runGuarded(&out, &errOut, t.TempDir(), []string{"show", "World.step"}, refactor.Options{})
	if code != 0 || len(calls) != 3 || calls[1][0] != "index" || calls[2][0] != "show" {
		t.Fatalf("code=%d calls=%v", code, calls)
	}
}

func TestRunGuardedDoesNotSwallowOtherPanics(t *testing.T) {
	orig := refactorRun
	defer func() { refactorRun = orig }()
	refactorRun = func(*strings.Builder, *strings.Builder, string, []string, refactor.Options) int { panic("boom") }
	defer func() {
		if recover() == nil {
			t.Fatal("panic was swallowed")
		}
	}()
	var out, errOut strings.Builder
	runGuarded(&out, &errOut, t.TempDir(), []string{"show", "X.y"}, refactor.Options{})
}
