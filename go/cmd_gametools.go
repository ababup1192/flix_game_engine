package main

import (
	"context"
	"fmt"
	"os"
	"os/exec"
	"path/filepath"
	"strconv"
	"strings"

	"github.com/ababup1192/flix_game_engine/go/internal/docsync"
	"github.com/ababup1192/flix_game_engine/go/internal/ffmpegcmd"
	"github.com/ababup1192/flix_game_engine/go/internal/headlessjar"
	"github.com/ababup1192/flix_game_engine/go/internal/launcher"
	"github.com/ababup1192/flix_game_engine/go/internal/proctree"
	"github.com/ababup1192/flix_game_engine/go/internal/shellrun"
	"github.com/ababup1192/flix_game_engine/go/internal/status"
	"github.com/ababup1192/flix_game_engine/go/internal/taperun"
	"github.com/ababup1192/flix_game_engine/go/internal/toolfind"
	"github.com/ababup1192/flix_game_engine/go/internal/webpages"
)

// ゲームの根で流す作業のうち、録画・ブラウザ版の公開・検査の束（make の同じ名前のターゲットはこれを呼ぶ 1 行）。

const replayUsage = "使い方: bin/fge replay <flow> [PERF=1] [PORT=8765] [K=V…]   DEBUG で起動し、flow を流した World の列を F8 の止めた画面へ入れる"

func init() {
	register("tape-publish", "録画に触らず、ブラウザ版の書き出しとテープの頁だけを作り直す: tape-publish <flow>…", launchCmd(func(l *launcher.Launcher, args []string) int {
		return runTape(l, args, taperun.Publish)
	}))
	register("replay", "flow を流した World の列を、F8 の止めた画面で見返す: replay <flow> [PERF=1] [PORT=8765]", launchCmd(runReplay))
	register("gallery-sounds", "効果音を debug/sounds/ に集め、波形とスペクトログラムを debug/sounds.png に描く", launchCmd(func(l *launcher.Launcher, _ []string) int {
		return l.GallerySounds()
	}))
	register("lint", "ゲームの軽い検査をまとめて流す（字の被り・z・文書の指す名前・World の形・古い書き方・lint/rules.flix・project.json の lint）", launchCmd(func(l *launcher.Launcher, args []string) int {
		vars, rest := launcher.SplitVars(args)
		if len(rest) > 0 {
			fmt.Fprintln(os.Stderr, "使い方: bin/fge lint [K=V…]")
			return 2
		}
		return l.Lint(vars)
	}))
	register("build", "パッケージをビルドする（flix build）", launchCmd(func(l *launcher.Launcher, _ []string) int {
		cmd, err := shellrun.Command(filepath.Join(l.Engine, "bin", "flix"), "build")
		if err != nil {
			fmt.Fprintln(os.Stderr, "build:", err)
			return 2
		}
		cmd.Dir, cmd.Stdin, cmd.Stdout, cmd.Stderr = l.Root, os.Stdin, os.Stdout, os.Stderr
		return shellrun.Run(cmd, "bin/flix")
	}))
	register("check-docs-sync", "ゲームに配った規約の配線（CLAUDE.md・AGENTS.md の刻印・スキルの実在）がずれていないか", func(out, errOut *strings.Builder, _ []string, _ bool) int {
		root, err := os.Getwd()
		if err != nil {
			return orAbort(errOut, 2, err)
		}
		bad := docsync.Check(root)
		for _, b := range bad {
			fmt.Fprintln(out, "[check-docs-sync] NG:", b)
		}
		if len(bad) > 0 {
			return 1
		}
		fmt.Fprintln(out, "[check-docs-sync] OK")
		return 0
	})
	register("web-pages-stage", "ブラウザ版を gh-pages の <DEST>/ に置いてコミットする（音が残れば止める・push は人）: web-pages-stage DEST=<サブフォルダ>", launchCmd(runWebPagesStage))
}

// selfCmd は fge-go 自身を args で流す形（画面へ出す）。
func selfCmd(l *launcher.Launcher, args ...string) *exec.Cmd {
	cmd := exec.Command(l.Self, args...)
	cmd.Dir, cmd.Stdout, cmd.Stderr = l.Root, os.Stdout, os.Stderr
	return cmd
}

func tapeDeps(l *launcher.Launcher) taperun.Deps {
	return taperun.Deps{
		Root: l.Root, Out: os.Stdout, Err: os.Stderr,
		FFmpeg:   func() (string, error) { p, _, err := ffmpegcmd.Resolve(l.Root, l.Engine); return p, err },
		BuildJar: func() (*exec.Cmd, error) { return l.HeadlessCommand("--build-only") },
		Jar:      func() string { return headlessjar.Path(l.Root) },
		Play: func(env map[string]string) (*exec.Cmd, error) {
			cmd, err := l.HeadlessCommand("FlowVideo.play")
			if err != nil {
				return nil, err
			}
			cmd.Env = os.Environ()
			for _, vars := range []map[string]string{launcher.HeadlessVars(), env} {
				for k, v := range vars {
					cmd.Env = append(cmd.Env, k+"="+v)
				}
			}
			return cmd, nil
		},
		Export: func(args []string) *exec.Cmd { return selfCmd(l, args...) },
		Shell:  shellrun.Shell,
		Task:   l.TaskIn,
		Page:   func(args []string) *exec.Cmd { return selfCmd(l, append([]string{"tape"}, args...)...) },
	}
}

// tapeRunner は録画（taperun.Shoot）か頁だけ（taperun.Publish）。
type tapeRunner func(context.Context, taperun.Settings, taperun.Deps) int

func runTape(l *launcher.Launcher, args []string, run tapeRunner) int {
	s, err := taperun.Load(l.Root, args, os.Getenv)
	if err != nil {
		fmt.Fprintf(os.Stderr, "tape: %v\n%s\n", err, taperun.Usage)
		return 2
	}
	ctx, stop := proctree.InterruptedFromMake()
	defer stop()
	return run(ctx, s, tapeDeps(l))
}

func runReplay(l *launcher.Launcher, args []string) int {
	vars, rest := launcher.SplitVars(args)
	take := func(k string) string { v := vars[k]; delete(vars, k); return v }
	flow, perf, portText := take("FLOW"), take("PERF"), take("PORT")
	if flow == "" && len(rest) == 1 {
		flow, rest = rest[0], nil
	}
	port := 8765
	var err error
	if portText != "" {
		port, err = strconv.Atoi(portText)
	}
	if flow == "" || len(rest) > 0 || err != nil || port < 1 || port > 65535 {
		fmt.Fprintln(os.Stderr, replayUsage)
		return 2
	}
	return l.Replay(flow, perf != "", port, vars)
}

func runWebPagesStage(l *launcher.Launcher, args []string) int {
	vars, rest := launcher.SplitVars(args)
	if vars["DEST"] == "" && len(rest) == 1 {
		vars["DEST"], rest = rest[0], nil
	}
	if vars["DEST"] == "" || len(rest) > 0 {
		fmt.Fprintln(os.Stderr, webpages.Usage)
		return 2
	}
	python, _ := toolfind.Native().Find("python3", l.Root, l.Engine)
	return webpages.Run(webpages.Options{
		Game: l.Root, Dest: vars["DEST"], Src: vars["SRC"], Branch: vars["BRANCH"], Worktree: vars["PAGES_WT"],
		AudioOK: vars["AUDIO"] == "ok", NoBrowserCheck: vars["NO_BROWSER_CHECK"] == "1",
		EngineVersion: status.ReadEngineVersion(l.Engine), Python: python, Out: os.Stdout, Err: os.Stderr,
		Fge: func(args ...string) error { return selfCmd(l, args...).Run() },
	})
}
