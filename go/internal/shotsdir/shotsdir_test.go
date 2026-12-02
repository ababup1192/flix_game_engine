package shotsdir

import (
	"os"
	"path/filepath"
	"strings"
	"testing"
	"time"
)

func writePNG(t *testing.T, root, dir string, mod time.Time) {
	t.Helper()
	p := filepath.Join(root, dir, "title.png")
	if err := os.MkdirAll(filepath.Dir(p), 0o755); err != nil {
		t.Fatal(err)
	}
	if err := os.WriteFile(p, []byte("png"), 0o644); err != nil {
		t.Fatal(err)
	}
	if err := os.Chtimes(p, mod, mod); err != nil {
		t.Fatal(err)
	}
}

var (
	older = time.Date(2026, 1, 1, 0, 0, 0, 0, time.UTC)
	newer = time.Date(2026, 1, 2, 0, 0, 0, 0, time.UTC)
)

func TestPickOnlyShotsDirIsSilent(t *testing.T) {
	root := t.TempDir()
	writePNG(t, root, Dir, newer)
	if dir, note := Pick(root); dir != Dir || note != "" {
		t.Fatalf("got (%q, %q)", dir, note)
	}
}

func TestPickOnlyLegacyReadsLegacyWithNote(t *testing.T) {
	root := t.TempDir()
	writePNG(t, root, Legacy, newer)
	if dir, note := Pick(root); dir != Legacy || note == "" {
		t.Fatalf("got (%q, %q)", dir, note)
	}
}

func TestPickBothNewerShotsDirWins(t *testing.T) {
	root := t.TempDir()
	writePNG(t, root, Dir, newer)
	writePNG(t, root, Legacy, older)
	if dir, note := Pick(root); dir != Dir || note == "" {
		t.Fatalf("got (%q, %q)", dir, note)
	}
}

func TestPickBothNewerLegacyWins(t *testing.T) {
	root := t.TempDir()
	writePNG(t, root, Dir, older)
	writePNG(t, root, Legacy, newer)
	if dir, note := Pick(root); dir != Legacy || note == "" {
		t.Fatalf("got (%q, %q)", dir, note)
	}
}

func TestPickNeitherReturnsShotsDir(t *testing.T) {
	root := t.TempDir()
	if dir, note := Pick(root); dir != Dir || note != "" {
		t.Fatalf("got (%q, %q)", dir, note)
	}
}

func TestPickAndNotePrintsOnce(t *testing.T) {
	t.Setenv(notedEnv, "")
	root := t.TempDir()
	writePNG(t, root, Legacy, newer)
	var buf strings.Builder
	PickAndNote(root, &buf)
	PickAndNote(root, &buf)
	if got := strings.Count(buf.String(), "\n"); got != 1 {
		t.Fatalf("lines = %d, out=%q", got, buf.String())
	}
}

func TestPickLegacyWithoutPNGIsIgnored(t *testing.T) {
	root := t.TempDir()
	if err := os.MkdirAll(filepath.Join(root, Legacy), 0o755); err != nil {
		t.Fatal(err)
	}
	if dir, note := Pick(root); dir != Dir || note != "" {
		t.Fatalf("got (%q, %q)", dir, note)
	}
}
