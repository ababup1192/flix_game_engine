package main

import (
	"os"
	"path/filepath"
	"testing"
)

func TestComplexityASTDirMatchesResolved(t *testing.T) {
	root := t.TempDir()
	dir := filepath.Join(root, "build", "refactor")
	gen := filepath.Join(dir, "generic-resolved")
	if err := os.MkdirAll(gen, 0755); err != nil {
		t.Fatal(err)
	}
	write := func(name, data string) {
		if err := os.WriteFile(name, []byte(data), 0644); err != nil {
			t.Fatal(err)
		}
	}
	write(filepath.Join(dir, "spans-resolved.key"), "current 7.4\n")
	calls := 0
	rebuild := func() error {
		calls++
		write(filepath.Join(gen, "key.txt"), "current\n")
		return nil
	}
	for i := 0; i < 2; i++ {
		got, err := complexityASTDir(root, rebuild)
		if err != nil || got != gen || calls != 1 {
			t.Fatalf("dir=%s err=%v calls=%d", got, err, calls)
		}
	}
	write(filepath.Join(gen, "key.txt"), "stale\n")
	if _, err := complexityASTDir(root, func() error { return nil }); err == nil {
		t.Fatal("古い AST を受け入れた")
	}
}
