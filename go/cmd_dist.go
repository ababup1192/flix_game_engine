package main

import (
	"fmt"
	"os"
	"path/filepath"
	"strings"

	"github.com/ababup1192/flix_game_engine/go/internal/dist"
	"github.com/ababup1192/flix_game_engine/go/internal/fontgate"
	"github.com/ababup1192/flix_game_engine/go/internal/headlessjar"
	"github.com/ababup1192/flix_game_engine/go/internal/launcher"
)

func init() {
	register("dist",
		"ゲームの jar・その OS の JRE・起動を 1 本の配布物にまとめる。dist <linux|macos|windows|all> [DIST_NAME=…] [DIST_VERSION=…] [DIST_OUT=…] [DIST_INCLUDE=…]（jar とフォントのアトラスも先に新しくする。--jar を渡せばそれを使う）",
		cmdDist)
}

func cmdDist(out, errOut *strings.Builder, rest []string, _ bool) int {
	args, dir, hasJar := distArgs(dropJSONFlag(rest))
	if len(args) > 0 && (dist.Targets[args[0]].Key != "" || args[0] == "all") {
		if msg := fontgate.Check(dir).Message(true); msg != "" {
			fmt.Fprintf(errOut, "[dist] %s\n", msg)
			return 1
		}
		if !hasJar {
			if code := prepareDist(dir); code != 0 {
				return code
			}
		}
	}
	return dist.Run(out, errOut, args)
}

var distVars = map[string]string{"DIST_NAME": "--name", "DIST_VERSION": "--version", "DIST_OUT": "--out", "DIST_INCLUDE": "--include"}

// distArgs は DIST_* の K=V を旗にし、ゲームの根と、jar を渡されたかを読む。
func distArgs(rest []string) (args []string, dir string, hasJar bool) {
	dir = "."
	for i, a := range rest {
		k, v, ok := strings.Cut(a, "=")
		if flag := distVars[k]; ok && flag != "" {
			if v != "" {
				args = append(args, flag, v)
			}
			continue
		}
		args = append(args, a)
		name := "-" + strings.TrimLeft(k, "-")
		if !ok && i+1 < len(rest) {
			v = rest[i+1]
		}
		switch {
		case !strings.HasPrefix(a, "-"):
		case name == "-dir":
			dir = v
		case name == "-jar":
			hasJar = true
		}
	}
	return args, dir, hasJar
}

// prepareDist は dir のゲームの jar とフォントのアトラスを新しくする。
func prepareDist(dir string) int {
	root, err := filepath.Abs(dir)
	if err != nil {
		fmt.Fprintln(os.Stderr, "[dist]", err)
		return 2
	}
	l, err := launcher.New(root)
	if err != nil {
		// WhyNot: 止めない — engine の無い所でも、できている jar からは今まで配れた。
		if _, statErr := os.Stat(headlessjar.Path(root)); statErr == nil {
			fmt.Fprintf(os.Stderr, "[dist] jar を作り直せないので、今ある jar を使う（%v）\n", err)
			return 0
		}
		fmt.Fprintln(os.Stderr, "[dist]", err)
		return 2
	}
	if code := l.BuildHeadlessJar(); code != 0 {
		return code
	}
	if selfCmd(l, "font-bake", ".", "build/font-atlas", "--if-stale", "--no-gate").Run() != nil {
		fmt.Fprintln(os.Stderr, "[dist] フォントのアトラスを作れなかった — 作らずに配る（遊ぶ人の起動で初めて出る字が少し止まる）")
	}
	return 0
}
