package newgame

import (
	"strings"
	"testing"
)

func TestRunSaysHooksDoNotApplyWhenRunInsideClaudeCode(t *testing.T) {
	t.Setenv("CLAUDECODE", "1")
	t.Setenv("CLAUDE_CODE_SESSION_ID", "S1")
	d := fakeDeps(t, makeEngine(t), &fakeRun{})

	var out, errOut strings.Builder
	if code := Run(&out, &errOut, []string{"tidepool"}, false, d); code != 0 {
		t.Fatalf("code=%d %s", code, errOut.String())
	}
	if got := out.String(); !strings.Contains(got, "tidepool の hook と skills が効きません") || !strings.Contains(got, "fge open tidepool --prompt") {
		t.Errorf("案内:\n%s", got)
	}

	out.Reset()
	if code := Run(&out, &errOut, []string{"tidepool2"}, true, d); code != 0 {
		t.Fatalf("code=%d %s", code, errOut.String())
	}
	if !strings.Contains(out.String(), `"hooksActive":false`) {
		t.Errorf("JSON:\n%s", out.String())
	}
}

func TestRunStaysQuietAboutHooksOutsideClaudeCode(t *testing.T) {
	t.Setenv("CLAUDECODE", "")
	t.Setenv("CLAUDE_CODE_SESSION_ID", "")
	d := fakeDeps(t, makeEngine(t), &fakeRun{})

	var out, errOut strings.Builder
	if code := Run(&out, &errOut, []string{"tidepool"}, false, d); code != 0 {
		t.Fatalf("code=%d %s", code, errOut.String())
	}
	if strings.Contains(out.String(), "が効きません") || strings.Contains(out.String(), "fge open") {
		t.Errorf("人の端末では出さない:\n%s", out.String())
	}
}
