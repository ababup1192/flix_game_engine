// Package ffmpegtest は tape・tapecheck のテストが ffmpeg の代わりに起こす偽の ffmpeg。
// テストの実行ファイル自身が偽になる（TestMain で Main を呼ぶ）。tape を import しない。
//
// WhyNot: 試験の動画を ffmpeg で作らない — tape は動画の中身を読まず（大きさと頁の組み立てだけ）、本物のコマの並びは tape-check の門が見る。
package ffmpegtest

import (
	"fmt"
	"image"
	"image/jpeg"
	"os"
	"regexp"
	"strconv"
	"strings"
)

const (
	// EnvAsked は偽の合図。設定されていて、かつ最初の引数が -hide_banner の時だけ子は偽になる（親のテスト自身は偽にならない）。
	EnvAsked = "FGE_FAKE_FFMPEG"
	// EnvLog があれば、偽は受けた引数を 1 行ずつここへ足す。
	EnvLog = "FGE_FAKE_FFMPEG_LOG"
	// ShrunkBytes は縮める旗（libx264）で書く出力の大きさ。
	ShrunkBytes = 4096
	// VideoBytes は試験の動画（lavfi）で書く出力の大きさ。
	VideoBytes = 64
)

var (
	scaleRe = regexp.MustCompile(`scale=(\d+):(\d+)`)
	tileRe  = regexp.MustCompile(`tile=(\d+)x(\d+)`)
)

// Main は TestMain で呼ぶ。偽として起こされたなら動いて終わる。そうでなければ FFMPEG を偽（この実行ファイル）へ向けて run を流す。
//
// WhyNot: 外から FFMPEG が差されていても上書きする — 試験が本物の ffmpeg を起こさないため。
// flag.Parse（run の中）より前に偽の判定をするのは、偽に渡る -hide_banner などの旗で testing が落ちるため。
func Main(run func() int) int {
	if os.Getenv(EnvAsked) != "" && len(os.Args) > 1 && os.Args[1] == "-hide_banner" {
		os.Exit(runFake(os.Args[1:]))
	}
	exe, err := os.Executable()
	if err != nil {
		fmt.Fprintln(os.Stderr, err)
		return 1
	}
	os.Setenv(EnvAsked, "1")
	os.Setenv("FFMPEG", exe)
	return run()
}

func runFake(args []string) int {
	if p := os.Getenv(EnvLog); p != "" {
		if f, err := os.OpenFile(p, os.O_APPEND|os.O_CREATE|os.O_WRONLY, 0o644); err == nil {
			fmt.Fprintln(f, strings.Join(args, " "))
			f.Close()
		}
	}
	out := args[len(args)-1]
	joined := strings.Join(args, " ")
	var err error
	switch {
	case strings.Contains(joined, "tile="):
		err = writeStrip(out, joined)
	case strings.Contains(joined, "libx264"):
		err = os.WriteFile(out, make([]byte, ShrunkBytes), 0o644)
	case strings.Contains(joined, "-f lavfi"):
		err = os.WriteFile(out, make([]byte, VideoBytes), 0o644)
	default:
		fmt.Fprintln(os.Stderr, "fake ffmpeg: 知らない引数", joined)
		return 2
	}
	if err != nil {
		fmt.Fprintln(os.Stderr, "fake ffmpeg:", err)
		return 1
	}
	return 0
}

// writeStrip は -vf の scale と tile から、本物の strip と同じ大きさの 1 色の jpeg を書く。
func writeStrip(out, joined string) error {
	s, t := scaleRe.FindStringSubmatch(joined), tileRe.FindStringSubmatch(joined)
	if s == nil || t == nil {
		return fmt.Errorf("-vf に scale と tile が無い: %s", joined)
	}
	n := func(v string) int { i, _ := strconv.Atoi(v); return i }
	img := image.NewGray(image.Rect(0, 0, n(s[1])*n(t[1]), n(s[2])*n(t[2])))
	for i := range img.Pix {
		img.Pix[i] = 128
	}
	f, err := os.Create(out)
	if err != nil {
		return err
	}
	defer f.Close()
	return jpeg.Encode(f, img, nil)
}
