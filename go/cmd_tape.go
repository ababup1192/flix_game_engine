package main

import (
	"fmt"
	"os"
	"strings"

	"github.com/ababup1192/flix_game_engine/go/internal/launcher"
	"github.com/ababup1192/flix_game_engine/go/internal/tape"
	"github.com/ababup1192/flix_game_engine/go/internal/tapecheck"
	"github.com/ababup1192/flix_game_engine/go/internal/taperun"
)

func init() {
	register("tape",
		"flow を録画し、動画に注釈を付ける頁を作る: tape <flow>…（make tape と同じ）・頁だけ束ねる: tape --dir <フォルダ>（tape.json と video.mp4 → strip.jpg と index.html）・tape --group <フォルダ>…（分岐した複数のテープを分岐のグラフでつなぐ）・tape publish <フォルダ>…（Pages の置き場へ置いて URL を出す）・tape check [--dry]（tape の頁を本物の Chrome で開き、表の確かめを流す門）",
		func(out, errOut *strings.Builder, rest []string, _ bool) int {
			if len(rest) > 0 && rest[0] == "check" {
				return tapecheck.Run(repoRoot(), rest[1:], os.Stdout, os.Stderr)
			}
			if taperun.IsShoot(rest) {
				return launchCmd(func(l *launcher.Launcher, args []string) int { return runTape(l, args, taperun.Shoot) })(nil, errOut, rest, false)
			}
			if len(rest) == 0 || hasFlag(rest, "--help") {
				fmt.Fprintln(os.Stdout, taperun.Usage)
			}
			var splash tape.Splash
			if len(rest) == 0 || rest[0] != "publish" {
				var warning string
				splash, warning = tapeSplash(engineDirOf(repoRoot()))
				if warning != "" {
					fmt.Fprintln(os.Stderr, "tape:", warning)
				}
			}
			return tape.Run(rest, splash, tapePlayCheck, os.Stdout, os.Stderr)
		})
}

// tapePlayCheck はテープの play/ へ写すブラウザ版に掛ける web-check（緑か、赤の理由を 1 行）。
func tapePlayCheck(dir string) (bool, string) {
	r, err := runWebCheck(dir, false, webMeasureConditions{})
	if err != nil {
		return false, err.Error()
	}
	if r.Gate.green() {
		return true, ""
	}
	return false, strings.Join(r.Gate.Red, " / ") + "（bin/fge web-check " + dir + " で全部）"
}

// tapeSplash はテープの頁が動画を取っている間に描く起動画面の材料を、ゲームのブラウザ版と同じ作り（buildWebSplash）で作る。
// WhyNot: テープのフォルダからゲームの project.json を辿らない — 起動画面で使うのはエンジンのロゴと字だけで、ゲームごとの値は要らない。
func tapeSplash(engine string) (tape.Splash, string) {
	s, warning := buildWebSplash(engine, "", nil)
	return tape.Splash{Logo: s.Logo, Font: s.Font, Glyphs: s.Glyphs, FontSize: s.FontSize,
		Ascent: s.Ascent, Descent: s.Descent, LineGap: s.LineGap, CellH: s.CellH}, warning
}
