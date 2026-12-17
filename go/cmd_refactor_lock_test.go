//go:build linux || darwin

package main

import (
	"strings"
	"testing"
	"time"

	"github.com/ababup1192/flixlint/go/refactor"
)

func TestWarmIndexAndShowSerializePerProject(t *testing.T) {
	root := t.TempDir()
	start, release, done := make(chan struct{}), make(chan struct{}), make(chan int, 2)
	orig := refactorRun
	defer func() { refactorRun = orig }()
	entered := make(chan struct{}, 1)
	refactorRun = func(_, _ *strings.Builder, _ string, args []string, _ refactor.Options) int {
		if args[0] == "index" {
			close(start)
			<-release
		} else {
			entered <- struct{}{}
		}
		return 0
	}
	run := func(op string) {
		done <- runGuarded(new(strings.Builder), new(strings.Builder), root, []string{op}, refactor.Options{})
	}
	go run("index")
	select {
	case <-start:
	case <-time.After(3 * time.Second):
		t.Fatal("index did not start")
	}
	go run("show")
	select {
	case <-entered:
		t.Error("concurrent index writers")
	case <-time.After(70 * time.Millisecond):
	}
	close(release)
	for i := 0; i < 2; i++ {
		select {
		case code := <-done:
			if code != 0 {
				t.Errorf("exit %d", code)
			}
		case <-time.After(3 * time.Second):
			t.Fatal("index lock not released")
		}
	}
}
