package main

import (
	"errors"
	"os"
	"os/exec"
	"strings"

	"github.com/ababup1192/flix_game_engine/go/internal/ffmpegcmd"
	"github.com/ababup1192/flix_game_engine/go/internal/shellrun"
	"github.com/ababup1192/flix_game_engine/go/internal/timelinevideo"
	"github.com/ababup1192/flix_game_engine/go/internal/videoclip"
)

func init() {
	register("video",
		"flow か、project.json の videos に宣言した映像を音付きの mp4 にする。video <名前> は時刻だけで決まる映像（区間に分けて並べて描き、続きから撮れる。video <名前> --help）。video <flow> は flow の mark in_<名前> ～ out_<名前> の区間を音付きの mp4 にする（video <flow> [--out <mp4>] [--fps N] [--resolution WxH] [--quality draft|standard|high] [--duration 秒] [--cpu] [--keep]。既定は debug/video/<名前>.mp4。in_<名前>@4 は 4 倍速・組が無ければ全体）",
		func(out, errOut *strings.Builder, rest []string, _ bool) int {
			if hasFlag(rest, "--help") || hasFlag(rest, "-h") {
				out.WriteString(videoclip.Usage + "\n" + timelinevideo.Usage + "\n")
				return 0
			}
			if isTimelineVideo(rest) {
				return runTimelineVideo(rest)
			}
			opts, err := videoclip.Parse(rest)
			if err != nil {
				errOut.WriteString("video: " + err.Error() + "\n" + videoclip.Usage + "\n")
				if root, e := os.Getwd(); e == nil {
					if p, e := timelinevideo.LoadProject(root); e == nil && len(p.Videos) > 0 {
						errOut.WriteString("時刻だけで決まる映像: bin/fge video <名前>\n" + p.List())
					}
				}
				return 2
			}
			// WhyNot: repoRoot（fge-go の置き場）をゲームの根に使わない。ゲームの根は make を流す所（cwd）。
			root, _ := os.Getwd()
			// WhyNot: out へ溜めず os.Stdout へ直に流す — 撮るのに数十秒かかるので、進みをそのまま見せる。
			return videoclip.Run(opts, videoclip.Deps{
				Root: root, Engine: engineDirOf(repoRoot()), Out: os.Stdout, Err: os.Stderr,
				Resolve: func(gameRoot, engine string) (string, error) {
					p, _, err := ffmpegcmd.Resolve(gameRoot, engine)
					return p, err
				},
				Run: func(c videoclip.Cmd) (int, error) {
					cmd, err := shellrun.Command(c.Path, c.Args...)
					if err != nil {
						return 0, err
					}
					cmd.Dir = c.Dir
					cmd.Env = append(os.Environ(), c.Env...)
					cmd.Stdout, cmd.Stderr = c.Stdout, c.Stderr
					cmd.Stdin = os.Stdin
					if err := cmd.Run(); err != nil {
						var ee *exec.ExitError
						if errors.As(err, &ee) {
							return ee.ExitCode(), nil
						}
						return 0, err
					}
					return 0, nil
				},
			})
		})
}
