package timelinevideo

import (
	"fmt"
	"math"
	"strconv"
	"strings"
)

type preset struct{ speed, crf string }

// WhyNot: OS ごとの速い圧縮（VideoToolbox・NVENC）を使わない — OS で絵と大きさが変わり、つないだ区間もそろわない。
var presets = map[string]preset{
	"draft":    {"veryfast", "20"},
	"standard": {"medium", "18"},
	"high":     {"slow", "15"},
}

// segmentSeconds は区間の長さ。短いほど偏りと撮り直しが減り、ffmpeg の立ち上げと画面の全部を書くコマが増える。
const segmentSeconds = 6

// Range はコマ番号の範囲（Stop は含まない）。
type Range struct{ Start, Stop int }

// Segments は [from, to) を、頭から数えた区間の境目で切る。
//
// WhyNot: from から数えない — 範囲を変えて撮っても、真ん中の区間を全編と使い回せるように。
func Segments(from, to, fps int) []Range {
	size := segmentSeconds * fps
	var out []Range
	for at := from; at < to; {
		next := min((at/size+1)*size, to)
		out = append(out, Range{at, next})
		at = next
	}
	return out
}

// frameAt は秒に一番近いコマ番号。
func frameAt(seconds float64, fps int) int { return int(math.Round(seconds * float64(fps))) }

// EncoderArgs は 1 区間を最後の形まで圧縮する ffmpeg の引数（ffmpeg の道と書く先を除く）。標準入力は RGBA の生の画素・下の行から。
func EncoderArgs(d Decl, width, height int) []string {
	n := d.Samples
	filters := []string{"vflip"}
	if n > 1 {
		filters = append(filters, "format=gbrp", fmt.Sprintf("tmix=frames=%d", n), fmt.Sprintf(`select=eq(mod(n\,%d)\,%d)`, n, n-1),
			fmt.Sprintf("setpts=N/%d/TB", d.FPS))
	}
	filters = append(filters, "scale=out_color_matrix=bt709:out_range=tv", "format=yuv420p")
	p := presets[d.Quality]
	return []string{"-y", "-loglevel", "error", "-f", "rawvideo", "-pix_fmt", "rgb0", "-s", fmt.Sprintf("%dx%d", width, height),
		"-r", strconv.Itoa(d.FPS * n), "-i", "-", "-vf", strings.Join(filters, ","), "-r", strconv.Itoa(d.FPS),
		"-c:v", "libx264", "-preset", p.speed, "-crf", p.crf, "-pix_fmt", "yuv420p",
		"-colorspace", "bt709", "-color_primaries", "bt709", "-color_trc", "bt709", "-color_range", "tv", "-f", "mp4"}
}

// JoinArgs は区間を再圧縮せずにつなぎ、音を付ける ffmpeg の引数。from と seconds は音を切る所。
func JoinArgs(list, audio, out string, from, seconds float64) []string {
	sec := func(v float64) string { return strconv.FormatFloat(v, 'f', 6, 64) }
	args := []string{"-y", "-loglevel", "error", "-f", "concat", "-safe", "0", "-i", list}
	if audio != "" {
		args = append(args, "-ss", sec(from), "-i", audio, "-map", "0:v", "-map", "1:a", "-c:a", "aac", "-b:a", "320k")
	}
	return append(args, "-c:v", "copy", "-t", sec(seconds), "-movflags", "+faststart", "-f", "mp4", out)
}
