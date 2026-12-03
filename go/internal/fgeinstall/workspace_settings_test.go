package fgeinstall

import (
	"os"
	"path/filepath"
	"strings"
	"testing"

	"github.com/ababup1192/flix_game_engine/go/internal/fgehome"
)

const fakeWorkspaceSettings = `{"hooks":{"PreToolUse":[{"hooks":[{"type":"command","command":"\"{{FGE}}\" hook-read-guard"}]}]}}` + "\n"

func workspaceWithSettingsSource(t *testing.T) string {
	t.Helper()
	f := newFakeNet(t)
	_ = testEnv(t, f, "linux")
	placeEngine(t, "0.108.0", false)
	dir := filepath.Join(fgehome.EngineDir("0.108.0"), "agents-pack", "workspace")
	if err := os.MkdirAll(dir, 0o755); err != nil {
		t.Fatal(err)
	}
	for name, body := range map[string]string{"AGENTS.md": "# ws\n", "settings.json": fakeWorkspaceSettings} {
		if err := os.WriteFile(filepath.Join(dir, name), []byte(body), 0o644); err != nil {
			t.Fatal(err)
		}
	}
	return filepath.Join(fgehome.DefaultWorkspaceDir(), ".claude", "settings.json")
}

func TestSyncWorkspaceFolderWritesHookWiringWithTheGlobalFge(t *testing.T) {
	target := workspaceWithSettingsSource(t)
	if _, err := SyncWorkspaceFolder(true); err != nil {
		t.Fatal(err)
	}
	body, err := os.ReadFile(target)
	if err != nil {
		t.Fatal(err)
	}
	if strings.Contains(string(body), "{{FGE}}") || !strings.Contains(string(body), filepath.Join(fgehome.BinDir(), "fge")) {
		t.Errorf("全体の fge の絶対パスに替わっていない:\n%s", body)
	}
	res, err := SyncWorkspaceFolder(true)
	if err != nil || res.Updated {
		t.Errorf("中身が同じなら書かない: res=%+v err=%v", res, err)
	}
}

func TestSyncWorkspaceFolderKeepsASettingsFileThePersonWrote(t *testing.T) {
	target := workspaceWithSettingsSource(t)
	if err := os.MkdirAll(filepath.Dir(target), 0o755); err != nil {
		t.Fatal(err)
	}
	mine := `{"permissions":{"allow":["Bash(ls)"]}}`
	if err := os.WriteFile(target, []byte(mine), 0o644); err != nil {
		t.Fatal(err)
	}
	res, err := SyncWorkspaceFolder(true)
	if err != nil || !res.SettingsSkipped {
		t.Fatalf("res=%+v err=%v", res, err)
	}
	if got, _ := os.ReadFile(target); string(got) != mine {
		t.Errorf("人が書いた物を上書きした: %s", got)
	}
	if note := res.SettingsSkippedNote(); !strings.Contains(note, WorkspaceSettingsSrc) {
		t.Errorf("手で足す配線の場所を案内する: %q", note)
	}
}

func TestSyncWorkspaceFolderKeepsKeysAPersonAddedToTheEngineFile(t *testing.T) {
	target := workspaceWithSettingsSource(t)
	if _, err := SyncWorkspaceFolder(true); err != nil {
		t.Fatal(err)
	}
	body, _ := os.ReadFile(target)
	edited := strings.Replace(string(body), `{"hooks"`, `{"permissions":{"allow":["Bash(ls)"]},"hooks"`, 1)
	if err := os.WriteFile(target, []byte(edited), 0o644); err != nil {
		t.Fatal(err)
	}
	res, err := SyncWorkspaceFolder(true)
	if err != nil || !res.SettingsSkipped {
		t.Fatalf("res=%+v err=%v", res, err)
	}
	if got, _ := os.ReadFile(target); string(got) != edited {
		t.Errorf("人が足した permissions を消した: %s", got)
	}
}

func TestSyncWorkspaceFolderRewritesAnUntouchedEngineFileWhenTheSourceChanges(t *testing.T) {
	target := workspaceWithSettingsSource(t)
	if _, err := SyncWorkspaceFolder(true); err != nil {
		t.Fatal(err)
	}
	src := filepath.Join(fgehome.EngineDir("0.108.0"), WorkspaceSettingsSrc)
	if err := os.WriteFile(src, []byte(strings.Replace(fakeWorkspaceSettings, "hook-read-guard", "hook-read-guard2", 1)), 0o644); err != nil {
		t.Fatal(err)
	}
	res, err := SyncWorkspaceFolder(true)
	if err != nil || res.SettingsSkipped || !res.Updated {
		t.Fatalf("res=%+v err=%v", res, err)
	}
	if got, _ := os.ReadFile(target); !strings.Contains(string(got), "hook-read-guard2") {
		t.Errorf("書き替わっていない: %s", got)
	}
}

func TestSyncWorkspaceFolderWritesNoSettingsWhenTheEngineHasNoSource(t *testing.T) {
	f := newFakeNet(t)
	_ = testEnv(t, f, "linux")
	placeEngine(t, "0.108.0", false)
	dir := filepath.Join(fgehome.EngineDir("0.108.0"), "agents-pack", "workspace")
	if err := os.MkdirAll(dir, 0o755); err != nil {
		t.Fatal(err)
	}
	if err := os.WriteFile(filepath.Join(dir, "AGENTS.md"), []byte("# ws\n"), 0o644); err != nil {
		t.Fatal(err)
	}
	if _, err := SyncWorkspaceFolder(true); err != nil {
		t.Fatal(err)
	}
	if _, err := os.Stat(filepath.Join(fgehome.DefaultWorkspaceDir(), ".claude", "settings.json")); !os.IsNotExist(err) {
		t.Errorf("元が無い版では置かない: %v", err)
	}
}
