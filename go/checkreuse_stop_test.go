package main

import (
	"io"
	"os"
	"os/exec"
	"path/filepath"
	"runtime"
	"strings"
	"testing"

	"github.com/ababup1192/flix_game_engine/go/internal/hooks"
	"github.com/ababup1192/flix_game_engine/go/internal/launcher"
)

// 手の check（launcher）と Stop（hook-flix-work）が同じ入力から同じ sig を作るので、手の check の後の Stop は java を起こさない。
func TestStopReusesRecordWrittenByManualCheck(t *testing.T) {
	if runtime.GOOS == "windows" {
		t.Skip("偽の bin/flix は sh")
	}
	t.Setenv("HOME", t.TempDir())
	root, _ := filepath.EvalSymlinks(t.TempDir())
	for _, n := range []string{"hooks.json", "explain-error.json"} {
		b, err := os.ReadFile(filepath.Join("..", "bin", "lint-rules", n))
		if err != nil {
			t.Fatal(err)
		}
		put(t, filepath.Join(root, "bin", "lint-rules", n), string(b), 0o644)
	}
	calls := filepath.Join(root, "calls.log")
	put(t, filepath.Join(root, "flix.toml"), "[package]\n", 0o644)
	put(t, filepath.Join(root, "src", "A.flix"), "mod A {}\n", 0o644)
	put(t, filepath.Join(root, "bin", "flix"), "#!/bin/sh\necho call >> '"+calls+"'\nexit 0\n", 0o755)
	for _, args := range [][]string{{"init", "-q"}, {"add", "-A"}, {"-c", "user.name=t", "-c", "user.email=t@t", "commit", "-qm", "i"}} {
		if out, err := exec.Command("git", append([]string{"-C", root}, args...)...).CombinedOutput(); err != nil {
			t.Fatalf("git %v: %s", args, out)
		}
	}
	put(t, filepath.Join(root, "src", "A.flix"), "mod A { def x(): Int32 = 1 }\n", 0o644)
	var e strings.Builder
	hooks.RunFlixTouch(&e, root, strings.NewReader(`{"session_id":"S1","tool_input":{"file_path":"`+filepath.Join(root, "src", "A.flix")+`"}}`))

	l := &launcher.Launcher{Root: root, Engine: root, Self: "true", Stdout: io.Discard, Stderr: io.Discard}
	l.Check(nil)
	code := hooks.RunFlixWork(&e, root, strings.NewReader(`{"session_id":"S1"}`))
	b, _ := os.ReadFile(calls)
	if code != 0 || strings.Count(string(b), "call") != 1 {
		t.Errorf("手の check の後の Stop が java を起こした: code=%d calls=%d err=%q", code, strings.Count(string(b), "call"), e.String())
	}
}

func put(t *testing.T, path, body string, mode os.FileMode) {
	t.Helper()
	if err := os.MkdirAll(filepath.Dir(path), 0o755); err != nil {
		t.Fatal(err)
	}
	if err := os.WriteFile(path, []byte(body), mode); err != nil {
		t.Fatal(err)
	}
}
