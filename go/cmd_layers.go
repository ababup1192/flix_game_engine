package main

import (
	"strings"

	"github.com/ababup1192/flix_game_engine/go/internal/layers"
)

func init() {
	registerEngineOnly("layers",
		"engine のソースを役に振った表（bin/lint-rules/layers.json）: check（L1〜L7 の検査）・add（新しいファイルの振り）・freeze・docs・cover・edges・testroles・commits",
		cmdLayers)
}

func cmdLayers(out, errOut *strings.Builder, rest []string, _ bool) int {
	root, rest := declRootFlag(rest)
	code, err := layers.Run(out, errOut, root, rest)
	return orAbort(errOut, code, err)
}
