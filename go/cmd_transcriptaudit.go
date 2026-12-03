package main

import (
	"strings"

	"github.com/ababup1192/flix_game_engine/go/internal/transcriptaudit"
)

func init() {
	// WhyNot: ゲームには配らない。記録を読む相手は比べ役（engine のリポ）で、ゲームのエージェントが打つ物ではないため。
	registerEngineOnly("transcript-audit",
		"会話の記録（~/.claude/projects）から、入力トークン・丸読み・refactor の比・hook が効いたかを数える（知らせるだけ）",
		cmdTranscriptAudit)
}

func cmdTranscriptAudit(out, errOut *strings.Builder, rest []string, _ bool) int {
	code, err := transcriptaudit.Run(out, errOut, rest)
	return orAbort(errOut, code, err)
}
