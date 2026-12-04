package main

import (
	"strings"

	"github.com/ababup1192/flix_game_engine/go/internal/tailcallloop"
)

func init() {
	// WhyNot: engineOnly にしないのは、ループから呼ぶ関数はゲームの .flix にもあり、同じ形で JIT から外れるため。
	register("tailcall-loop",
		"ループ (List.map など) の 1 個ぶんが末尾呼び出しで終わり、JIT (OSR) から外れてインタプリタで回る形が無いか",
		cmdTailcallLoop)
}

func cmdTailcallLoop(out, errOut *strings.Builder, rest []string, _ bool) int {
	root, rest := declRootFlag(rest)
	code, err := tailcallloop.Run(out, errOut, root, rest)
	return orAbort(errOut, code, err)
}
