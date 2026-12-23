// Package ffmpegcmd は bin/fge と mk が ffmpeg を起こす時の探し方を 1 か所に持つ（compare・tapecheck・tape.mk の flow-mp4・bin/fge ffmpeg）。
// 順（動く物＝ -version が通る物だけ）:
//
//	FFMPEG（動かなければ 1 行言って次へ）→ PATH → ゲームの根の devbox → engine の devbox → main の checkout の devbox
//	→ その OS の決まった置き場（osBins）→ /nix/store/*-ffmpeg-*-bin（版の新しい物。Windows では見ない）
//
// WhyNot: 雛形の devbox.json に ffmpeg を足さない — 新しいゲームごとに devbox install が ffmpeg を取りに行き、ゲームを作る時間が延びる。
// WhyNot: main の checkout の devbox は devbox.json の一致を問わない — java と違い ffmpeg の版違いで絵の画素は変わらない。
// WhyNot: 配った engine（go/ 無し）の devbox は無いので、ゲームの根の devbox を先に見る（Studio や素のターミナルは devbox shell の外）。
package ffmpegcmd

import (
	"fmt"
	"io"
	"os"
	"os/exec"
	"path/filepath"
	"runtime"
	"sort"
	"strings"
	"sync"

	"github.com/ababup1192/flix_game_engine/go/internal/javacmd"
)

var versionChecked sync.Map

// ffmpegWorks は cmd -version が通るか（同じ cmd は 1 つの走行で 1 度だけ起こす）。テストが替える。
var ffmpegWorks = func(cmd string) bool {
	if v, ok := versionChecked.Load(cmd); ok {
		return v.(bool)
	}
	ok := exec.Command(cmd, "-version").Run() == nil
	versionChecked.Store(cmd, ok)
	return ok
}

// 探す場所。テストが替える。
var (
	getenv   = os.Getenv
	lookPath = exec.LookPath
	glob     = filepath.Glob
	brewBins = osBins(runtime.GOOS, os.Getenv)
	nixGlob  = nixGlobOf(runtime.GOOS)
	// warn は FFMPEG が動かない時の 1 行の出し先。
	warn io.Writer = os.Stderr
)

// osBins は OS ごとの、ffmpeg を入れる決まった置き場。
// Windows は winget（Links）・scoop・chocolatey・人が zip を展開する所の順。
func osBins(goos string, getenv func(string) string) []string {
	if goos != "windows" {
		return []string{"/opt/homebrew/bin", "/usr/local/bin"}
	}
	var out []string
	add := func(env string, rest ...string) {
		if d := getenv(env); d != "" {
			out = append(out, filepath.Join(append([]string{d}, rest...)...))
		}
	}
	add("LocalAppData", "Microsoft", "WinGet", "Links")
	add("USERPROFILE", "scoop", "shims")
	add("ProgramData", "chocolatey", "bin")
	add("ProgramFiles", "ffmpeg", "bin")
	add("SystemDrive", string(filepath.Separator), "ffmpeg", "bin")
	return out
}

func nixGlobOf(goos string) string {
	if goos == "windows" {
		return ""
	}
	return "/nix/store/*-ffmpeg-*-bin/bin/ffmpeg"
}

func exe() string {
	if runtime.GOOS == "windows" {
		return "ffmpeg.exe"
	}
	return "ffmpeg"
}

// Resolve は ffmpeg の呼び方（PATH なら "ffmpeg" の道・ほかは絶対パス）と、探した場所を返す。
// gameRoot は make を流す所（cwd）、engineDir は engine の根（無ければ ""）。どちらも空でよい。
// 見つからなければ誤り（NotFound の文）。
func Resolve(gameRoot, engineDir string) (path string, tried []string, err error) {
	try := func(c, label string) bool {
		tried = append(tried, label)
		return ffmpegWorks(c)
	}
	if named := getenv("FFMPEG"); named != "" {
		if try(named, "FFMPEG="+named) {
			return named, tried, nil
		}
		fmt.Fprintf(warn, "ffmpeg: FFMPEG=%s は動かない（次の場所を探す）\n", named)
	}
	if p, e := lookPath("ffmpeg"); e == nil {
		if try(p, "PATH の ffmpeg") {
			return p, tried, nil
		}
	} else {
		tried = append(tried, "PATH（ffmpeg が無い）")
	}
	var dirs []string
	add := func(root string) {
		if root != "" {
			dirs = append(dirs, javacmd.DevboxBinPath(root))
		}
	}
	add(gameRoot)
	add(engineDir)
	if engineDir != "" {
		add(javacmd.MainCheckout(engineDir))
	}
	dirs = append(dirs, brewBins...)
	seen := map[string]bool{}
	for _, d := range dirs {
		c := filepath.Join(d, exe())
		if seen[c] {
			continue
		}
		seen[c] = true
		if _, e := os.Stat(c); e != nil {
			tried = append(tried, c+"（無い）")
			continue
		}
		if try(c, c) {
			return c, tried, nil
		}
	}
	matches, _ := glob(nixGlob)
	sort.Strings(matches)
	for i := len(matches) - 1; i >= 0; i-- {
		if try(matches[i], matches[i]) {
			return matches[i], tried, nil
		}
	}
	tried = append(tried, "/nix/store（ffmpeg が無い）")
	return "", tried, NotFound(tried)
}

// NotFound は見つからない時の文（探した所と入れ方）。
func NotFound(tried []string) error {
	return fmt.Errorf("ffmpeg が要る。探した所: %s\n入れ方: ゲームのフォルダで `devbox add ffmpeg`・macOS は `brew install ffmpeg`・Windows は `winget install Gyan.FFmpeg`・場所を教えるなら `FFMPEG=<パス>`",
		strings.Join(tried, "、"))
}

// Find は Resolve の道だけ（見つからなければ ""）。compare のように無くても続ける所が使う。
func Find(gameRoot, engineDir string) string {
	p, _, err := Resolve(gameRoot, engineDir)
	if err != nil {
		return ""
	}
	return p
}
