package main

import (
	"os"
	"path/filepath"
	"testing"
)

func TestPrepareServerProjectWithWindowsLinkFiles(t *testing.T) {
	root := t.TempDir()
	server := filepath.Join(root, "demo space", "server")
	shared := filepath.Join(filepath.Dir(server), "shared", "Battle.flix")
	pointer := "../../../shared/Battle.flix"
	write := func(path, body string) {
		t.Helper()
		if err := os.MkdirAll(filepath.Dir(path), 0o755); err != nil {
			t.Fatal(err)
		}
		if err := os.WriteFile(path, []byte(body), 0o644); err != nil {
			t.Fatal(err)
		}
	}
	write(shared, "pub mod Battle {}")
	tracked := filepath.Join(server, "src", "Shared", "Battle.flix")
	write(tracked, pointer)
	write(filepath.Join(server, "flix.toml"), "[package]\nversion = \"0.1.0\"\n")
	write(filepath.Join(server, "packages.lock"), "lock")
	for _, want := range []string{"pub mod Battle {}", "pub mod Battle { }"} {
		write(shared, want)
		stage, cleanup, err := prepareServerProject(server, root)
		if err != nil {
			t.Fatal(err)
		}
		for path, body := range map[string]string{filepath.Join(stage, "src", "Shared", "Battle.flix"): want, tracked: pointer, filepath.Join(stage, "packages.lock"): "lock"} {
			got, err := os.ReadFile(path)
			if err != nil || string(got) != body {
				t.Errorf("%s: got %q, %v", path, got, err)
			}
		}
		cleanup()
	}
}
