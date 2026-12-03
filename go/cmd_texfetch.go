package main

import (
	"strings"
	"time"

	"github.com/ababup1192/flix_game_engine/go/internal/texfetch"
	"github.com/ababup1192/flix_game_engine/go/internal/teximport"
)

func init() {
	register("texture-import",
		"どこで落とした PBR の絵のフォルダか zip を albedo.png・normal.png（GL 向き）・orm.png（R=AO G=粗さ B=金属）と出典に揃える。texture-import <フォルダか zip> --out <dir> / --check",
		func(out, errOut *strings.Builder, rest []string, _ bool) int {
			return teximport.Run(rest, out, errOut, time.Now)
		})
	register("texture-fetch",
		"取り先（polyhaven・ambientcg、どちらも CC0）の材質を取ってきて texture-import に渡す。texture-fetch polyhaven:<id> [--res 1k|2k] [--out <dir>]",
		func(out, errOut *strings.Builder, rest []string, _ bool) int {
			return texfetch.Run(rest, out, errOut, texfetch.Deps{Get: texfetch.HTTPGetter(), Now: time.Now})
		})
}
