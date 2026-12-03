package cmdhint

import (
	"fmt"
	"os"
)

// UnderClaudeCode は Claude Code の中（Bash の道具）から打たれているか。
// 環境変数 CLAUDECODE と CLAUDE_CODE_SESSION_ID の両方がある時だけ。Codex や人の端末では false。
func UnderClaudeCode() bool {
	return os.Getenv("CLAUDECODE") == "1" && os.Getenv("CLAUDE_CODE_SESSION_ID") != ""
}

// NewGameHookNote は新しいゲームを作った直後に、Claude Code の中なら添える 2 行。
//
// WhyNot: 「効かない」と決めつける根拠を、そのゲームの hook のマーカーでなく Claude Code の中という事実にしたのは、
// 作った直後のゲームにはマーカーがまだ無く、Claude Code は始めたフォルダの設定しか読まないので、
// 作ったゲームの hook と skills はこのセッションでは（始めたフォルダがそのゲームでない限り）効かないため。
func NewGameHookNote(game string) []string {
	return []string{
		fmt.Sprintf("このセッションでは %s の hook と skills が効きません（Claude Code は始めたフォルダの設定しか読みません）。", game),
		fmt.Sprintf("  効かせて続けるなら: fge open %s --prompt \"<続き>\"", game),
	}
}
