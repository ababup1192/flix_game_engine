package scaffold

import (
	"strings"
	"testing"
)

func TestNextStepsSayHooksDoNotApplyInsideClaudeCode(t *testing.T) {
	t.Setenv("CLAUDECODE", "1")
	t.Setenv("CLAUDE_CODE_SESSION_ID", "S1")
	w := newWorld(t, bundleEngine(t))
	if err := w.create(t, "linux"); err != nil {
		t.Fatal(err)
	}
	if got := w.out.String(); !strings.Contains(got, "の hook と skills が効きません") || !strings.Contains(got, "fge open ") {
		t.Errorf("案内:\n%s", got)
	}
}

func TestNextStepsStayQuietAboutHooksOutsideClaudeCode(t *testing.T) {
	t.Setenv("CLAUDECODE", "")
	t.Setenv("CLAUDE_CODE_SESSION_ID", "")
	w := newWorld(t, bundleEngine(t))
	if err := w.create(t, "linux"); err != nil {
		t.Fatal(err)
	}
	if got := w.out.String(); strings.Contains(got, "が効きません") {
		t.Errorf("案内:\n%s", got)
	}
}
