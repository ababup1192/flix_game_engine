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

func TestNextStepsPointAtTheSampleRemovalSectionWhenTheGameHasIt(t *testing.T) {
	t.Setenv("CLAUDECODE", "")
	w := newWorld(t, bundleEngine(t))
	put(t, w.engine, "templates/game-starter-3d/AGENTS.local.md", "## この画面の画風\n\n本文\n\n## 見本の部分（外したらこの節を消す）\n")
	if err := w.create(t, "linux"); err != nil {
		t.Fatal(err)
	}
	if got := w.out.String(); !strings.Contains(got, "「見本の部分」") {
		t.Errorf("見本を外す手順の案内が無い:\n%s", got)
	}
}

func TestNextStepsStayQuietAboutSamplesWhenTheGameHasNoSection(t *testing.T) {
	w := newWorld(t, bundleEngine(t))
	if err := w.create(t, "linux"); err != nil {
		t.Fatal(err)
	}
	if got := w.out.String(); strings.Contains(got, "見本の部分") {
		t.Errorf("節が無いのに案内が出た:\n%s", got)
	}
}
