package main

import (
	"os"
	"path/filepath"
	"slices"
	"testing"
)

// placeFontAtlases に渡す、アトラス 1 枚（と withMetrics なら字の幅の表）の入ったフォルダで置いた結果。
func placedFontFiles(t *testing.T, withMetrics bool) []string {
	t.Helper()
	dir := t.TempDir()
	names := []string{"default.fontatlas"}
	if withMetrics {
		names = append(names, "default.fontmetrics")
	}
	for _, name := range names {
		if err := os.WriteFile(filepath.Join(dir, name), []byte("x"), 0o644); err != nil {
			t.Fatal(err)
		}
	}
	files, code, err := placeFontAtlases(exportWebPaths{Out: t.TempDir()}, exportWebOptions{FontAtlasDir: dir}, []string{"default"})
	if err != nil || code != 0 {
		t.Fatalf("code=%d err=%v", code, err)
	}
	return files
}

func TestPlaceFontAtlasesListsMetricsBesideAtlas(t *testing.T) {
	want := []string{webFontAtlasRel("default"), "font-atlas/default.fontmetrics"}
	if got := placedFontFiles(t, true); !slices.Equal(got, want) {
		t.Errorf("got %v want %v", got, want)
	}
}

func TestPlaceFontAtlasesGoesOnWithoutMetrics(t *testing.T) {
	want := []string{webFontAtlasRel("default")}
	if got := placedFontFiles(t, false); !slices.Equal(got, want) {
		t.Errorf("got %v want %v", got, want)
	}
}
