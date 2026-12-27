package hooks

import (
	"os/exec"
	"path/filepath"
	"strings"
	"testing"
)

const unselectedProject = `{"fontSelection": "required", "fonts": [{"name": "default", "path": "assets/a.ttf"}]}`

func stopAs(t *testing.T, root, session string, extra map[string]any) (int, string) {
	var e strings.Builder
	p := map[string]any{"session_id": session}
	for k, v := range extra {
		p[k] = v
	}
	return RunFlixWork(&e, root, payloadOf(t, p)), e.String()
}

func TestStopBlocksUnselectedFontOfTouchedGame(t *testing.T) {
	root, _ := reuseGame(t, "0")
	writeFile(t, filepath.Join(root, "project.json"), unselectedProject)
	if code, msg := stopAs(t, root, "S1", nil); code != 2 || !strings.Contains(msg, "書体がまだ選ばれていません") {
		t.Errorf("code=%d msg=%q", code, msg)
	}
}

func TestStopBlocksUnselectedFontWithoutAnyFlixDiff(t *testing.T) {
	root, _ := reuseGame(t, "0")
	writeFile(t, filepath.Join(root, "project.json"), unselectedProject)
	if out, err := exec.Command("git", "-C", root, "checkout", "-q", "--", "src/A.flix").CombinedOutput(); err != nil {
		t.Fatalf("%s", out)
	}
	if code, msg := stopAs(t, root, "S1", nil); code != 2 {
		t.Errorf("code=%d msg=%q", code, msg)
	}
}

func TestStopKeepsBothTypeErrorAndFontMessage(t *testing.T) {
	root, _ := reuseGame(t, "1")
	writeFile(t, filepath.Join(root, "project.json"), unselectedProject)
	code, msg := stopAs(t, root, "S1", nil)
	if code != 2 || !strings.Contains(msg, "型検査 NG") || !strings.Contains(msg, "書体がまだ") {
		t.Errorf("code=%d msg=%q", code, msg)
	}
}

func TestStopIgnoresGameOtherSessionIsStillMaking(t *testing.T) {
	root, _ := reuseGame(t, "0")
	writeFile(t, filepath.Join(root, "project.json"), unselectedProject)
	if code, msg := stopAs(t, root, "S2", nil); code != 0 {
		t.Errorf("code=%d msg=%q", code, msg)
	}
}

func TestStopDoesNotBlockGameWithoutTheField(t *testing.T) {
	root, _ := reuseGame(t, "0")
	writeFile(t, filepath.Join(root, "project.json"), `{"fonts": [{"name": "default", "path": "assets/a.ttf"}]}`)
	if code, msg := stopAs(t, root, "S1", nil); code != 0 || msg != "" {
		t.Errorf("code=%d msg=%q", code, msg)
	}
}

func TestStopDoesNotBlockTwiceInARow(t *testing.T) {
	root, _ := reuseGame(t, "0")
	writeFile(t, filepath.Join(root, "project.json"), unselectedProject)
	if code, msg := stopAs(t, root, "S1", map[string]any{"stop_hook_active": true}); code != 0 {
		t.Errorf("code=%d msg=%q", code, msg)
	}
}

func TestTouchingOnlyProjectJSONMarksTheGame(t *testing.T) {
	root, _ := reuseGame(t, "0")
	writeFile(t, filepath.Join(root, "project.json"), unselectedProject)
	var e strings.Builder
	RunFlixTouch(&e, root, payloadOf(t, map[string]any{"session_id": "S3", "tool_input": map[string]any{"file_path": filepath.Join(root, "project.json")}}))
	if code, msg := stopAs(t, root, "S3", nil); code != 2 {
		t.Errorf("code=%d msg=%q", code, msg)
	}
}
