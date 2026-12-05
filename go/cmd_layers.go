package main

import (
	"strings"

	"github.com/ababup1192/flix_game_engine/go/internal/layers"
)

func init() {
	registerEngineOnly("layers",
		"engine のソースを役に振った表（bin/lint-rules/layers.json）の検査: cover（覆い）・edges（逆向きの参照）・testroles・commits",
		cmdLayers)
}

func cmdLayers(out, errOut *strings.Builder, rest []string, _ bool) int {
	root, rest := declRootFlag(rest)
	code, err := layers.Run(out, errOut, root, rest)
	return orAbort(errOut, code, err)
}
