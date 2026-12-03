package cmdhint

import (
	"fmt"
	"os"
	"path/filepath"
	"strings"

	"github.com/ababup1192/flix_game_engine/go/internal/fgehome"
)

// UnderClaudeCode は Claude Code の中（Bash の道具）から打たれているか。
// 環境変数 CLAUDECODE と CLAUDE_CODE_SESSION_ID の両方がある時だけ。Codex や人の端末では false。
func UnderClaudeCode() bool {
	return os.Getenv("CLAUDECODE") == "1" && os.Getenv("CLAUDE_CODE_SESSION_ID") != ""
}

// WorkspaceHooksWired は cwd がワークスペースのフォルダの下で、そこの .claude/settings.json に engine の hook の配線があるか。
// あれば、そこで始めたセッションの hook は、編集したファイルのパスからゲームの根を探して新しいゲームにも効く
// （効かないのは skills だけ。skills は始めたフォルダの .claude/skills しか読まれない）。
func WorkspaceHooksWired(cwd string) bool {
	ws, err := fgehome.ReadWorkspace()
	if err != nil || cwd == "" {
		return false
	}
	body, err := os.ReadFile(filepath.Join(ws.Dir, ".claude", "settings.json"))
	if err != nil || !strings.Contains(string(body), "hook-read-guard") {
		return false
	}
	return under(resolved(cwd), resolved(ws.Dir))
}

// resolved は symlink を解く。まだ無いフォルダは、あるいちばん近い親までを解いて残りをつなぐ。
func resolved(p string) string {
	if r, err := filepath.EvalSymlinks(p); err == nil {
		return r
	}
	parent := filepath.Dir(p)
	if parent == p {
		return p
	}
	return filepath.Join(resolved(parent), filepath.Base(p))
}

func under(dir, parent string) bool {
	rel, err := filepath.Rel(parent, dir)
	return err == nil && rel != ".." && !strings.HasPrefix(rel, ".."+string(filepath.Separator))
}

// HooksApplyToNewGame は新しく作ったゲームの hook がこのセッションで効くか。
// Claude Code の外（人の端末・Codex）は問わないので true、中ならワークスペースの配線があって cwd がその下の時だけ true。
func HooksApplyToNewGame(cwd string) bool {
	return !UnderClaudeCode() || WorkspaceHooksWired(cwd)
}

// NewGameHookNote は新しいゲームを作った直後に、Claude Code の中なら添える 2 行。
// hooksWired が true なら hook は効くので、効かない物は skills だけだと言う。
//
// WhyNot: 「効かない」と決めつける根拠を、そのゲームの hook のマーカーでなく Claude Code の中という事実にしたのは、
// 作った直後のゲームにはマーカーがまだ無く、Claude Code は始めたフォルダの設定しか読まないので、
// 作ったゲームの skills はこのセッションでは（始めたフォルダがそのゲームでない限り）効かないため。
func NewGameHookNote(game string, hooksWired bool) []string {
	what := "hook と skills が効きません"
	if hooksWired {
		what = "skills が効きません（hook はワークスペースの設定で効きます）"
	}
	return []string{
		fmt.Sprintf("このセッションでは %s の %s（Claude Code は始めたフォルダの設定しか読みません）。", game, what),
		fmt.Sprintf("  効かせて続けるなら: fge open %s --prompt \"<続き>\"", game),
	}
}
