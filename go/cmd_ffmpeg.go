package main

import (
	"fmt"
	"os"
	"strings"

	"github.com/ababup1192/flix_game_engine/go/internal/ffmpegcmd"
)

func init() {
	register("ffmpeg",
		"ffmpeg の場所を探す（--path: 道だけ・--require: 無ければ終了コード 2 と入れ方）。mk と video が撮る前に呼ぶ",
		func(out, errOut *strings.Builder, rest []string, _ bool) int {
			for _, a := range rest {
				if a != "--path" && a != "--require" {
					errOut.WriteString("使い方: bin/fge ffmpeg [--path|--require]\n")
					return 2
				}
			}
			// WhyNot: repoRoot（fge-go の置き場）をゲームの根に使わない。ゲームの根は make を流す所（cwd）。
			root, _ := os.Getwd()
			path, _, err := ffmpegcmd.Resolve(root, engineDirOf(repoRoot()))
			if err != nil {
				errOut.WriteString("ffmpeg: " + err.Error() + "\n")
				return 2
			}
			fmt.Fprintln(out, path)
			return 0
		})
}
