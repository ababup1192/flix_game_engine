package main

import (
	"os"
	"path/filepath"
	"strings"
	"testing"

	"github.com/ababup1192/flix_game_engine/go/internal/hooks"
)

// noticeGame は規約と flix.toml と .agents-pack.json を持つ使い捨てのゲームを作り、そこへ cd する。
func noticeGame(t *testing.T) string {
	t.Helper()
	t.Setenv("HOME", t.TempDir())
	root := t.TempDir()
	rules, err := os.ReadFile(filepath.Join("..", "bin", "lint-rules", "hooks.json"))
	if err != nil {
		t.Fatal(err)
	}
	for path, body := range map[string]string{
		filepath.Join("bin", "lint-rules", "hooks.json"): string(rules),
		"flix.toml":         "",
		".agents-pack.json": "{}",
	} {
		full := filepath.Join(root, path)
		if err := os.MkdirAll(filepath.Dir(full), 0o755); err != nil {
			t.Fatal(err)
		}
		if err := os.WriteFile(full, []byte(body), 0o644); err != nil {
			t.Fatal(err)
		}
	}
	old, _ := os.Getwd()
	t.Cleanup(func() { _ = os.Chdir(old) })
	if err := os.Chdir(root); err != nil {
		t.Fatal(err)
	}
	return root
}

func notice(cmd string) string {
	warmIndex = func(string) {}
	var b strings.Builder
	announceMissingHooks(cmd, &b)
	return b.String()
}

func TestNoticeOnceWhenHooksDidNotRun(t *testing.T) {
	noticeGame(t)
	t.Setenv("CLAUDECODE", "1")
	t.Setenv("CLAUDE_CODE_SESSION_ID", "S1")
	t.Setenv("FGE_ROOT", t.TempDir())
	got := notice("check")
	if strings.Count(got, "\n") != 3 || !strings.Contains(got, "hook と skills が効いていません") {
		t.Errorf("3 行の知らせ: %q", got)
	}
	if again := notice("guide"); again != "" {
		t.Errorf("同じセッションでは 1 回だけ: %q", again)
	}
}

func TestNoticeIsQuietWhenHooksRan(t *testing.T) {
	root := noticeGame(t)
	t.Setenv("CLAUDECODE", "1")
	t.Setenv("CLAUDE_CODE_SESSION_ID", "S1")
	t.Setenv("FGE_ROOT", t.TempDir())
	hooks.MarkSeen(root, "S1")
	if got := notice("check"); got != "" {
		t.Errorf("hook が走ったセッションには出さない: %q", got)
	}
}

func TestNoticeIsQuietOutsideClaudeAndForOtherCommands(t *testing.T) {
	noticeGame(t)
	t.Setenv("FGE_ROOT", t.TempDir())
	t.Setenv("CLAUDECODE", "")
	t.Setenv("CLAUDE_CODE_SESSION_ID", "S1")
	if got := notice("check"); got != "" {
		t.Errorf("Claude Code でなければ出さない: %q", got)
	}
	t.Setenv("CLAUDECODE", "1")
	if got := notice("status"); got != "" {
		t.Errorf("status は SessionStart と同時に走るので出さない: %q", got)
	}
	if got := notice("refactor"); got != "" {
		t.Errorf("対象の道具だけ: %q", got)
	}
}

func TestNoticeIsQuietOutsideAGame(t *testing.T) {
	t.Setenv("HOME", t.TempDir())
	t.Setenv("FGE_ROOT", t.TempDir())
	t.Setenv("CLAUDECODE", "1")
	t.Setenv("CLAUDE_CODE_SESSION_ID", "S1")
	old, _ := os.Getwd()
	t.Cleanup(func() { _ = os.Chdir(old) })
	if err := os.Chdir(t.TempDir()); err != nil {
		t.Fatal(err)
	}
	if got := notice("check"); got != "" {
		t.Errorf("ゲームの外では出さない: %q", got)
	}
}
