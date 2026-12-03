package texfetch

import (
	"strings"
	"testing"
)

func TestResOver4kNeedsForce(t *testing.T) {
	args := []string{"polyhaven:x", "--out", "o", "--credits", "c.md"}
	if _, err := parseArgs(append(args, "--res", "8k")); err == nil || !strings.Contains(err.Error(), "--force") {
		t.Errorf("8k は --force が要る: %v", err)
	}
	if _, err := parseArgs(append(args, "--res", "8k", "--force")); err != nil {
		t.Errorf("--force なら通る: %v", err)
	}
	if _, err := parseArgs(append(args, "--res", "4k")); err != nil {
		t.Errorf("4k は通る: %v", err)
	}
}

func TestNoOutOutsideAGameIsRefusedInsteadOfWritingHere(t *testing.T) {
	t.Chdir(t.TempDir())
	if _, err := parseArgs([]string{"polyhaven:x"}); err == nil || !strings.Contains(err.Error(), "flix.toml") {
		t.Errorf("ゲームの外で --out なしは止める: %v", err)
	}
}
