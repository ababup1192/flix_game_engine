package main

import (
	"fmt"
	"os"
	"strings"

	"github.com/ababup1192/flix_game_engine/go/internal/bgm"
)

func init() {
	register("bgm", "BGM がこのゲームのために作った曲かを確かめる。check / plan 曲名=\"使う場面とイメージ\"… / plan none=\"理由\"", cmdBgm)
}

func cmdBgm(out, errOut *strings.Builder, rest []string, asJSON bool) int {
	root, rest := declRootFlag(dropJSONFlag(rest))
	if root == "" {
		cwd, err := os.Getwd()
		if err != nil {
			return orAbort(errOut, 0, err)
		}
		root = cwd
	}
	if len(rest) > 0 && rest[0] == "plan" {
		if err := bgm.Plan(root, rest[1:]); err != nil {
			fmt.Fprintln(errOut, err)
			return 2
		}
		fmt.Fprintf(out, "[bgm] %s に書きました\n", bgm.PlanFile)
		return 0
	}
	if len(rest) > 1 || len(rest) == 1 && rest[0] != "check" {
		fmt.Fprintln(errOut, "使い方: bin/fge bgm check | plan 曲名=\"使う場面とイメージ\"… | plan none=\"理由\"")
		return 2
	}
	problems, _, err := bgm.Problems(root)
	if err != nil {
		return orAbort(errOut, 0, err)
	}
	if err := bgm.Gate(problems); err != nil {
		fmt.Fprintln(errOut, err)
		return 1
	}
	fmt.Fprintln(out, "[bgm] OK")
	return 0
}
