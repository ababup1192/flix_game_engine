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

// warmed は notice の間に索引の裏作りを頼まれた根（テストの実行ファイル自身を起こさないよう差し替える）。
var warmed []string

func notice(cmd string) string {
	old := warmIndex
	warmIndex = func(root string) { warmed = append(warmed, root) }
	defer func() { warmIndex = old }()
	var b strings.Builder
	announceMissingHooks(cmd, &b)
	return b.String()
}

func TestNoticeWarmsTheIndexOnlyForLightCommands(t *testing.T) {
	noticeGame(t)
	t.Setenv("CLAUDECODE", "1")
	t.Setenv("CLAUDE_CODE_SESSION_ID", "S1")
	t.Setenv("FGE_ROOT", t.TempDir())
	warmed = nil
	if got := notice("render"); !strings.Contains(got, "効いていません") || strings.Contains(got, "索引を裏で作っています") || len(warmed) != 0 {
		t.Errorf("render では知らせるだけで索引は作らない: %q warmed=%v", got, warmed)
	}
	t.Setenv("CLAUDE_CODE_SESSION_ID", "S2")
	if got := notice("check"); !strings.Contains(got, "索引を裏で作っています") || len(warmed) != 1 {
		t.Errorf("check では索引も作る: %q warmed=%v", got, warmed)
	}
}

func TestNoticeCanBeSilenced(t *testing.T) {
	noticeGame(t)
	t.Setenv("CLAUDECODE", "1")
	t.Setenv("CLAUDE_CODE_SESSION_ID", "S1")
	t.Setenv("FGE_ROOT", t.TempDir())
	t.Setenv("FGE_NO_HOOK_NOTICE", "1")
	warmed = nil
	if got := notice("check"); got != "" || len(warmed) != 0 {
		t.Errorf("FGE_NO_HOOK_NOTICE=1 で知らせも裏作りも止まる: %q warmed=%v", got, warmed)
	}
}

func TestNoticeIsQuietInsideEngineRepoChildPackages(t *testing.T) {
	root := noticeGame(t)
	// engine の根（agents-pack/manifest.json を持つ）の下に、規約を持つ子パッケージ（templates/x）がある形。
	engine := t.TempDir()
	if err := os.MkdirAll(filepath.Join(engine, "agents-pack"), 0o755); err != nil {
		t.Fatal(err)
	}
	if err := os.WriteFile(filepath.Join(engine, "agents-pack", "manifest.json"), []byte("{}"), 0o644); err != nil {
		t.Fatal(err)
	}
	child := filepath.Join(engine, "templates", "x")
	if err := os.MkdirAll(filepath.Dir(child), 0o755); err != nil {
		t.Fatal(err)
	}
	if err := os.Rename(root, child); err != nil {
		t.Fatal(err)
	}
	if err := os.Chdir(child); err != nil {
		t.Fatal(err)
	}
	t.Setenv("CLAUDECODE", "1")
	t.Setenv("CLAUDE_CODE_SESSION_ID", "S1")
	t.Setenv("FGE_ROOT", t.TempDir())
	warmed = nil
	if got := notice("check"); got != "" || len(warmed) != 0 {
		t.Errorf("engine の下の子パッケージでは出さない: %q warmed=%v", got, warmed)
	}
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
