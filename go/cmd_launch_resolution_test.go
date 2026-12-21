package main

import (
	"bytes"
	"os"
	"path/filepath"
	"runtime"
	"testing"

	"github.com/ababup1192/flix_game_engine/go/internal/launcher"
)

func TestRenderResolutionSetsRasterScale(t *testing.T) {
	if runtime.GOOS == "windows" {
		t.Skip("fixture uses a shell script")
	}
	root := t.TempDir()
	if err := os.WriteFile(filepath.Join(root, "project.json"), []byte(`{"designWidth":480,"designHeight":300}`), 0644); err != nil {
		t.Fatal(err)
	}
	if err := os.MkdirAll(filepath.Join(root, "bin"), 0755); err != nil {
		t.Fatal(err)
	}
	script := `#!/bin/sh
printf '%s %s %s' "$1" "$SHOT" "$FGE_CAPTURE_SCALE" > invocation
`
	if err := os.WriteFile(filepath.Join(root, "bin", "headless-run"), []byte(script), 0755); err != nil {
		t.Fatal(err)
	}
	var out bytes.Buffer
	l := &launcher.Launcher{Root: root, Engine: root, Stdout: &out, Stderr: &out}
	if code := runRender(l, []string{"main", "--resolution", "1440x900"}); code != 0 {
		t.Fatal(out.String())
	}
	got, err := os.ReadFile(filepath.Join(root, "invocation"))
	if err != nil || string(got) != "SceneRender.one main 3" {
		t.Fatalf("got %q %v", got, err)
	}
}

func TestRenderResolutionRejectsBadSizeBeforeClearingShots(t *testing.T) {
	root := t.TempDir()
	if err := os.WriteFile(filepath.Join(root, "project.json"), []byte(`{"designWidth":480,"designHeight":300}`), 0644); err != nil {
		t.Fatal(err)
	}
	var out bytes.Buffer
	l := &launcher.Launcher{Root: root, Engine: root, Stdout: &out, Stderr: &out}
	if code := runRender(l, []string{"--all", "--resolution", "720x480"}); code != 2 || !bytes.Contains(out.Bytes(), []byte("整数倍")) {
		t.Fatalf("code %d, output %q", code, out.String())
	}
}
