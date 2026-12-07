package flow

import (
	"os"
	"path/filepath"
	"strings"
	"testing"
)

func gameWith(t *testing.T, vocab, flow string) string {
	t.Helper()
	root := t.TempDir()
	if err := os.MkdirAll(filepath.Join(root, "e2e"), 0o755); err != nil {
		t.Fatal(err)
	}
	if err := os.WriteFile(filepath.Join(root, "e2e", "vocab.json"), []byte(vocab), 0o644); err != nil {
		t.Fatal(err)
	}
	if err := os.WriteFile(filepath.Join(root, "e2e", "a.flow"), []byte(flow), 0o644); err != nil {
		t.Fatal(err)
	}
	t.Chdir(root)
	return root
}

func TestCheckBeforeRunStopsOnUnreadableFlow(t *testing.T) {
	root := gameWith(t, `{"verbs":["saveload"],"saveLoad":false}`, "saveload\n")
	var out strings.Builder
	if code := checkBeforeRun(&out, root, "e2e/a.flow"); code != 1 {
		t.Fatalf("code = %d, want 1: %s", code, out.String())
	}
	if !strings.Contains(out.String(), "e2e/a.flow:1:") || strings.Contains(out.String(), "make flow-vocab") {
		t.Fatalf("FAIL line should point at path:line with a run-specific fix: %s", out.String())
	}
}

func TestCheckBeforeRunPassesReadableFlow(t *testing.T) {
	root := gameWith(t, `{"verbs":["saveload"],"saveLoad":true}`, "saveload\n")
	var out strings.Builder
	if code := checkBeforeRun(&out, root, "a"); code != 0 {
		t.Fatalf("code = %d, want 0: %s", code, out.String())
	}
	if out.Len() != 0 {
		t.Fatalf("a passing flow prints nothing: %s", out.String())
	}
}

func TestCheckBeforeRunLeavesUnknownFlowToThePlayer(t *testing.T) {
	root := gameWith(t, `{}`, "")
	var out strings.Builder
	if code := checkBeforeRun(&out, root, "nothing"); code != 0 {
		t.Fatalf("a missing file is E2e.play's to report, code = %d", code)
	}
}
