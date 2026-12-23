// Package toolfind は、ゲームの手順（project.json の tasks）が呼ぶ外のツールの場所を OS ごとに探す所を 1 か所に持つ。
// 使うのは bin/fge task・bin/fge tool・bin/fge shape。
//
// 順はどれも「環境変数 → PATH → devbox → その OS の決まった置き場」。
package toolfind

import (
	"fmt"
	"os"
	"os/exec"
	"path/filepath"
	"runtime"
	"sort"
	"strings"

	"github.com/ababup1192/flix_game_engine/go/internal/ffmpegcmd"
	"github.com/ababup1192/flix_game_engine/go/internal/javacmd"
	"github.com/ababup1192/flix_game_engine/go/internal/shellrun"
)

// Names は探せるツールの名前。
var Names = []string{"blender", "ffmpeg", "ffprobe", "python3"}

// Host は探すのに見る外の物。テストが OS とファイルを差し替える。
type Host struct {
	GOOS     string
	Getenv   func(string) string
	LookPath func(string) (string, error)
	Glob     func(string) ([]string, error)
	IsFile   func(string) bool
	// Runs は argv に --version を付けて通るか。
	Runs func(argv []string) bool
	// FFmpeg は ffmpeg の場所。
	FFmpeg func(game, engine string) (string, error)
}

// Native は今の機械の Host。
func Native() Host {
	return Host{GOOS: runtime.GOOS, Getenv: os.Getenv, LookPath: exec.LookPath, Glob: filepath.Glob,
		IsFile: func(p string) bool { info, err := os.Stat(p); return err == nil && !info.IsDir() },
		Runs:   func(argv []string) bool { return exec.Command(argv[0], append(argv[1:], "--version")...).Run() == nil },
		FFmpeg: func(game, engine string) (string, error) { p, _, err := ffmpegcmd.Resolve(game, engine); return p, err }}
}

// Known は name が探せるツールか。
func Known(name string) bool {
	for _, n := range Names {
		if n == name {
			return true
		}
	}
	return false
}

// Find は name を起こす引数の頭（Windows の python は `py -3` の 2 語）。無ければ探し方と入れ方を書いた誤り。
func (h Host) Find(name, game, engine string) ([]string, error) {
	switch name {
	case "ffmpeg":
		p, err := h.FFmpeg(game, engine)
		return []string{p}, err
	case "ffprobe":
		return h.ffprobe(game, engine)
	case "blender":
		return h.blender(game, engine)
	case "python3":
		return h.python(game, engine)
	}
	return nil, fmt.Errorf("%s は探せない（探せるのは %s）", name, strings.Join(Names, "・"))
}

func (h Host) exe(name string) string {
	if h.GOOS == "windows" {
		return name + ".exe"
	}
	return name
}

func (h Host) ffprobe(game, engine string) ([]string, error) {
	p, err := h.FFmpeg(game, engine)
	if err != nil {
		return nil, err
	}
	// WhyNot: ffprobe だけを別に探さない — ffmpeg と版の違う物を拾うと、書いた物と読んだ値が合わない。
	if beside := filepath.Join(filepath.Dir(p), h.exe("ffprobe")); h.IsFile(beside) {
		return []string{beside}, nil
	}
	if p, err := h.LookPath("ffprobe"); err == nil {
		return []string{p}, nil
	}
	return nil, fmt.Errorf("ffprobe が %s の隣にも PATH にも無い", p)
}

func (h Host) devbox(game, engine, name string) string {
	for _, root := range []string{game, engine} {
		if root == "" {
			continue
		}
		if p := filepath.Join(javacmd.DevboxBinPath(root), h.exe(name)); h.IsFile(p) {
			return p
		}
	}
	return ""
}

func (h Host) blender(game, engine string) ([]string, error) {
	if p := h.Getenv("FGE_BLENDER"); p != "" {
		if !h.IsFile(p) {
			return nil, fmt.Errorf("FGE_BLENDER=%s が無い", p)
		}
		return []string{p}, nil
	}
	if p, err := h.LookPath("blender"); err == nil {
		return []string{p}, nil
	}
	if p := h.devbox(game, engine, "blender"); p != "" {
		return []string{p}, nil
	}
	places := h.BlenderPlaces()
	if len(places) > 0 {
		return []string{places[0]}, nil
	}
	return nil, fmt.Errorf("Blender が見つからない。入れ方: ゲームのフォルダで `devbox add blender`・macOS と Windows は blender.org の物を既定の場所へ入れる・" +
		"別の場所なら FGE_BLENDER=<blender の場所>")
}

// BlenderPlaces は OS の決まった置き場にある Blender（版の新しい順）。
func (h Host) BlenderPlaces() []string {
	var patterns []string
	switch h.GOOS {
	case "darwin":
		patterns = []string{"/Applications/Blender*.app/Contents/MacOS/Blender"}
		if home := h.Getenv("HOME"); home != "" {
			patterns = append(patterns, filepath.Join(home, "Applications", "Blender*.app", "Contents", "MacOS", "Blender"))
		}
	case "windows":
		for _, env := range []string{"ProgramFiles", "ProgramW6432"} {
			if d := h.Getenv(env); d != "" {
				patterns = append(patterns, filepath.Join(d, "Blender Foundation", "Blender *", "blender.exe"))
			}
		}
	default:
		patterns = []string{"/usr/bin/blender", "/usr/local/bin/blender", "/snap/bin/blender", "/opt/blender*/blender",
			"/var/lib/flatpak/exports/bin/org.blender.Blender"}
	}
	seen := map[string]bool{}
	var out []string
	for _, p := range patterns {
		found, _ := h.Glob(p)
		sort.Sort(sort.Reverse(sort.StringSlice(found)))
		for _, f := range found {
			if !seen[f] {
				seen[f] = true
				out = append(out, f)
			}
		}
	}
	return out
}

func (h Host) python(game, engine string) ([]string, error) {
	if p := h.Getenv("FGE_PYTHON"); p != "" {
		return []string{p}, nil
	}
	if h.GOOS != "windows" {
		// WhyNot: python3 を直に起こさない — macOS の devbox の中では DEVELOPER_DIR が nix を指し、py3 がそれを直してから起こす。
		if py3 := filepath.Join(engine, "bin", "py3"); engine != "" && shellrun.IsRunnable(py3) {
			return []string{py3}, nil
		}
		if p, err := h.LookPath("python3"); err == nil {
			return []string{p}, nil
		}
		return nil, fmt.Errorf("python3 が PATH に無い（FGE_PYTHON=<場所> でも渡せる）")
	}
	// WhyNot: PATH の python3.exe を見つけただけで使わない — Windows の既定の python3.exe は Microsoft Store を開くだけの物で、--version が通らない。
	for _, argv := range [][]string{{"py", "-3"}, {"python"}, {"python3"}} {
		if p, err := h.LookPath(argv[0]); err == nil {
			if full := append([]string{p}, argv[1:]...); h.Runs(full) {
				return full, nil
			}
		}
	}
	return nil, fmt.Errorf("Python 3 が見つからない（python.org の物を入れるか、FGE_PYTHON=<python.exe の場所>）")
}
