package launcher

import (
	"os"
	"path/filepath"
	"strings"
	"testing"
)

func fontProject(t *testing.T, l *Launcher, body string) {
	t.Helper()
	if err := os.WriteFile(filepath.Join(l.Root, "project.json"), []byte(body), 0o644); err != nil {
		t.Fatal(err)
	}
}

const unselectedProject = `{"fontSelection": "required", "fonts": [{"name": "default", "path": "assets/a.ttf"}]}`

func TestCheckFailsForUnselectedFontAfterRunningFlix(t *testing.T) {
	l, calls, out := checkTarget(t)
	fontProject(t, l, unselectedProject)
	code := l.Check(nil)
	if got := out(); code != 1 || len(readCalls(t, calls)) != 1 || !strings.Contains(got, "書体がまだ") {
		t.Errorf("code=%d out=%q", code, got)
	}
}

func TestCheckReusedResultStillFailsForUnselectedFont(t *testing.T) {
	l, _, _ := checkTarget(t)
	l.Check(nil)
	fontProject(t, l, unselectedProject)
	if code := l.Check(nil); code != 1 {
		t.Errorf("code=%d", code)
	}
}

func TestCheckPassesGameWithoutTheField(t *testing.T) {
	l, _, _ := checkTarget(t)
	fontProject(t, l, `{"fonts": [{"name": "default", "path": "assets/a.ttf"}]}`)
	if code := l.Check(nil); code != 0 {
		t.Errorf("code=%d", code)
	}
}

func TestRenderAndPlayStopForUnselectedFontBeforeStartingTheGame(t *testing.T) {
	l, calls, _ := newTestLauncher(t, unselectedProject)
	codes := []int{l.Render([]string{"title"}, nil), l.RenderAll(nil), l.Play("", false, nil)}
	if codes[0] != 1 || codes[1] != 1 || codes[2] != 1 || len(readCalls(t, calls)) != 0 {
		t.Errorf("codes=%v calls=%q", codes, readCalls(t, calls))
	}
}
