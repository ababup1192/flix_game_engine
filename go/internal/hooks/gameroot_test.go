package hooks

import (
	"os"
	"path/filepath"
	"testing"
)

// fakeGame は flix.toml と .agents-pack.json を持つ使い捨てのゲームの根（macOS の /tmp の symlink を解いた形）。
func fakeGame(t *testing.T, parent, name string) string {
	t.Helper()
	root := filepath.Join(parent, name)
	writeFile(t, filepath.Join(root, "flix.toml"), "")
	writeFile(t, filepath.Join(root, ".agents-pack.json"), "{}")
	writeFile(t, filepath.Join(root, "src", "Main.flix"), "")
	real, err := filepath.EvalSymlinks(root)
	if err != nil {
		t.Fatal(err)
	}
	return real
}

func realTemp(t *testing.T) string {
	t.Helper()
	dir, err := filepath.EvalSymlinks(t.TempDir())
	if err != nil {
		t.Fatal(err)
	}
	return dir
}

func TestGameRootKeepsProjectDirWhenItIsTheGame(t *testing.T) {
	game := fakeGame(t, realTemp(t), "g")
	if got := GameRoot(Payload{"cwd": "/elsewhere"}, game, ""); got != game {
		t.Errorf("CLAUDE_PROJECT_DIR がゲームならそのまま: %q", got)
	}
}

func TestGameRootClimbsFromEditedFilePath(t *testing.T) {
	ws := realTemp(t)
	game := fakeGame(t, ws, "game")
	p := Payload{"cwd": ws, "tool_input": map[string]any{"file_path": filepath.Join(game, "src", "Main.flix")}}
	if got := GameRoot(p, ws, ""); got != game {
		t.Errorf("ワークスペースで始めても、編集したファイルからゲームの根を辿る: %q", got)
	}
}

func TestGameRootFollowsRelativePathAgainstCwd(t *testing.T) {
	ws := realTemp(t)
	game := fakeGame(t, ws, "game")
	p := Payload{"cwd": ws, "tool_input": map[string]any{"file_path": "game/src/Main.flix"}}
	if got := GameRoot(p, ws, ""); got != game {
		t.Errorf("相対パスは cwd 基準: %q", got)
	}
}

func TestGameRootFollowsBashCd(t *testing.T) {
	ws := realTemp(t)
	game := fakeGame(t, ws, "game")
	p := Payload{"cwd": ws, "tool_input": map[string]any{"command": "cd " + game + " && bin/fge status"}}
	if got := GameRoot(p, ws, ""); got != game {
		t.Errorf("Bash の cd の行き先: %q", got)
	}
	q := Payload{"cwd": ws, "tool_input": map[string]any{"command": `cd "game" ; ls`}}
	if got := GameRoot(q, ws, ""); got != game {
		t.Errorf("引用符つき・相対の cd: %q", got)
	}
}

func TestGameRootFallsBackToCwd(t *testing.T) {
	ws := realTemp(t)
	game := fakeGame(t, ws, "game")
	p := Payload{"cwd": filepath.Join(game, "src")}
	if got := GameRoot(p, ws, ""); got != game {
		t.Errorf("cwd がゲームの中: %q", got)
	}
}

func TestGameRootIsEmptyOutsideAnyGame(t *testing.T) {
	outside := realTemp(t)
	p := Payload{"cwd": outside, "tool_input": map[string]any{"file_path": filepath.Join(outside, "notes.md")}}
	if got := GameRoot(p, outside, ""); got != "" {
		t.Errorf("ゲームの外では根を作らない（hook は何もしない）: %q", got)
	}
}

func TestGameRootUsesFallbackOnlyWhenItIsAGame(t *testing.T) {
	outside := realTemp(t)
	game := fakeGame(t, realTemp(t), "g")
	if got := GameRoot(Payload{}, "", game); got != game {
		t.Errorf("Codex のように何も渡らない時は bin/fge の置き場の根: %q", got)
	}
	if got := GameRoot(Payload{}, "", outside); got != "" {
		t.Errorf("fallback がゲームでなければ空: %q", got)
	}
}

func TestIsGameRootAcceptsEngineRoot(t *testing.T) {
	root := tempRootWithRules(t)
	writeFile(t, filepath.Join(root, "flix.toml"), "")
	if !IsGameRoot(root) {
		t.Errorf("bin/lint-rules/hooks.json があれば engine の根もゲームの根と同じに扱う")
	}
	if err := os.Remove(filepath.Join(root, "flix.toml")); err != nil {
		t.Fatal(err)
	}
	if IsGameRoot(root) {
		t.Errorf("flix.toml が無ければ根ではない")
	}
}
