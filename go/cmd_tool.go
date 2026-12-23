package main

import (
	"fmt"
	"os"
	"strings"

	"github.com/ababup1192/flix_game_engine/go/internal/toolfind"
)

func init() {
	register("tool",
		"外のツール（blender・ffmpeg・ffprobe・python3）の場所を OS ごとに探す: tool で一覧・tool <名前> で道だけ（無ければ終了コード 2 と入れ方）。project.json の tasks の cmd も同じ探し方",
		func(out, errOut *strings.Builder, rest []string, _ bool) int {
			root, _ := os.Getwd()
			engine := engineDirOf(repoRoot())
			h := toolfind.Native()
			if len(rest) == 0 {
				for _, n := range toolfind.Names {
					where := "無い"
					if argv, err := h.Find(n, root, engine); err == nil {
						where = strings.Join(argv, " ")
					}
					fmt.Fprintf(out, "%-8s %s\n", n, where)
				}
				return 0
			}
			if len(rest) > 1 || !toolfind.Known(rest[0]) {
				fmt.Fprintf(errOut, "使い方: bin/fge tool [%s]\n", strings.Join(toolfind.Names, "|"))
				return 2
			}
			argv, err := h.Find(rest[0], root, engine)
			if err != nil {
				fmt.Fprintf(errOut, "tool: %v\n", err)
				return 2
			}
			fmt.Fprintln(out, strings.Join(argv, " "))
			return 0
		})
}
