package cmdhint

import (
	"encoding/json"
	"os"
	"path/filepath"
	"strings"
	"testing"
)

func wiredWorkspace(t *testing.T, settings string) string {
	t.Helper()
	home := t.TempDir()
	t.Setenv("FGE_HOME", home)
	ws := t.TempDir()
	body, _ := json.Marshal(map[string]any{"version": 1, "dir": ws, "games": []any{}})
	if err := os.WriteFile(filepath.Join(home, "workspace.json"), body, 0o644); err != nil {
		t.Fatal(err)
	}
	if settings != "" {
		if err := os.MkdirAll(filepath.Join(ws, ".claude"), 0o755); err != nil {
			t.Fatal(err)
		}
		if err := os.WriteFile(filepath.Join(ws, ".claude", "settings.json"), []byte(settings), 0o644); err != nil {
			t.Fatal(err)
		}
	}
	return ws
}

func TestWorkspaceHooksWiredNeedsWiringAndCwdUnderTheWorkspace(t *testing.T) {
	ws := wiredWorkspace(t, `{"hooks":{"x":"fge hook-read-guard"}}`)
	if !WorkspaceHooksWired(ws) || !WorkspaceHooksWired(filepath.Join(ws, "game")) {
		t.Error("配線があり cwd がワークスペースの下なら true")
	}
	if WorkspaceHooksWired(t.TempDir()) {
		t.Error("ワークスペースの外で始めたセッションには効かない")
	}
}

func TestWorkspaceHooksWiredIsFalseWithoutWiring(t *testing.T) {
	ws := wiredWorkspace(t, `{"permissions":{}}`)
	if WorkspaceHooksWired(ws) {
		t.Error("hook の配線が無ければ false")
	}
	ws = wiredWorkspace(t, "")
	if WorkspaceHooksWired(ws) {
		t.Error("settings.json が無ければ false")
	}
}

func TestNewGameHookNoteSaysOnlySkillsWhenHooksAreWired(t *testing.T) {
	wired := strings.Join(NewGameHookNote("g", true), "\n")
	if strings.Contains(wired, "hook と skills") || !strings.Contains(wired, "skills が効きません") {
		t.Errorf("配線があれば skills だけ: %s", wired)
	}
	if bare := strings.Join(NewGameHookNote("g", false), "\n"); !strings.Contains(bare, "hook と skills が効きません") {
		t.Errorf("配線が無ければ両方: %s", bare)
	}
}
