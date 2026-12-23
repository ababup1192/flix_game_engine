package timelinevideo

import (
	"errors"
	"fmt"
	"math"
	"strconv"
	"strings"
)

// Usage は使い方。
const Usage = `使い方: bin/fge video <名前> [--quality draft|standard|high] [--from 秒] [--to 秒 | --duration 秒] [--fps N] [--samples N] [--resolution WxH]
                       [--audio <wav> | --no-audio] [--jobs 1〜3] [--out <mp4>] [--fresh] [K=V…]
  project.json の videos に宣言した、時刻だけで決まる映像を撮る（GPU だけ）。既定の出力は debug/video/<名前>.mp4（draft は <名前>-draft.mp4）。
  6 秒ごとの区間に分けて並べて描き、途中で止めても続きから撮る。コード・アセット・設定が変わると撮り直す（音だけなら付け直すだけ）。
  ゲームが読む環境変数は K=V で渡す（渡した値が変われば撮り直す）。GPU の群れ（Simulation3d）を使う絵は、区間の頭で一致を約束しない。`

// Options は引数を解いた物。0 と空は宣言の値を使う。
type Options struct {
	Name     string
	Quality  string
	FPS      int
	Samples  int
	Size     string
	From, To float64 // To が 0 なら終わりまで
	Audio    string
	NoAudio  bool
	Jobs     int
	Out      string
	Fresh    bool
	Vars     map[string]string
}

// MaxJobs は同時に起こす JVM の上限。
// WhyNot: 増やさない — JVM は 1 本で最大メモリの半分まで取れ、libx264 も区間ごとに走る。
const MaxJobs = 3

var valueFlags = map[string]bool{"--quality": true, "--from": true, "--to": true, "--duration": true, "--fps": true, "--samples": true,
	"--resolution": true, "--audio": true, "--jobs": true, "--out": true}

// Positional は旗とその値を除いた最初の引数（無ければ空）。fge video が flow か映像の名前かを見分けるのに使う。
func Positional(args []string) string {
	for i := 0; i < len(args); i++ {
		switch {
		case valueFlags[args[i]]:
			i++
		case !strings.HasPrefix(args[i], "-") && !strings.Contains(args[i], "="):
			return args[i]
		}
	}
	return ""
}

// Parse は引数を解く。
func Parse(args []string) (Options, error) {
	o := Options{Jobs: MaxJobs, Vars: map[string]string{}}
	var duration float64
	for i := 0; i < len(args); i++ {
		flag, value, inline := strings.Cut(args[i], "=")
		if !strings.HasPrefix(args[i], "-") {
			switch {
			case inline:
				o.Vars[flag] = value
			case o.Name == "":
				o.Name = args[i]
			default:
				return o, errors.New("映像の名前は 1 つだけ")
			}
			continue
		}
		if valueFlags[flag] && !inline {
			if i+1 >= len(args) {
				return o, fmt.Errorf("%s の値が無い", flag)
			}
			i++
			value = args[i]
		}
		var err error
		switch flag {
		case "--quality":
			o.Quality = value
		case "--fps":
			o.FPS, err = strconv.Atoi(value)
		case "--samples":
			o.Samples, err = strconv.Atoi(value)
		case "--jobs":
			o.Jobs, err = strconv.Atoi(value)
			if err == nil && (o.Jobs < 1 || o.Jobs > MaxJobs) {
				return o, fmt.Errorf("--jobs は 1〜%d", MaxJobs)
			}
		case "--resolution":
			o.Size = value
		case "--from":
			o.From, err = seconds(value, true)
		case "--to":
			o.To, err = seconds(value, false)
		case "--duration":
			duration, err = seconds(value, false)
		case "--audio":
			o.Audio = value
		case "--no-audio":
			o.NoAudio = true
		case "--out":
			o.Out = value
		case "--fresh":
			o.Fresh = true
		case "--cpu":
			return o, errors.New("時刻の映像は GPU だけで描く（--cpu は flow の動画の旗）")
		default:
			return o, fmt.Errorf("旗 %s は無い", flag)
		}
		if err != nil {
			return o, fmt.Errorf("%s の値が正しくない（%s）", flag, value)
		}
	}
	if o.Name == "" {
		return o, errors.New("映像の名前が無い")
	}
	if o.Audio != "" && o.NoAudio {
		return o, errors.New("--audio と --no-audio はどちらか 1 つ")
	}
	if duration > 0 {
		if o.To > 0 {
			return o, errors.New("--to と --duration はどちらか 1 つ")
		}
		o.To = o.From + duration
	}
	if o.To > 0 && o.To <= o.From {
		return o, errors.New("--to は --from より後にする")
	}
	return o, nil
}

func seconds(s string, zero bool) (float64, error) {
	v, err := strconv.ParseFloat(s, 64)
	if err != nil || math.IsNaN(v) || math.IsInf(v, 0) || v < 0 || (v == 0 && !zero) {
		return 0, errors.New("秒数でない")
	}
	return v, nil
}

// merge は宣言に引数を重ねる。draft は設計サイズ・1 枚にし、引数で明示した物だけ残す。
func (o Options) merge(d Decl) (Decl, error) {
	if o.Quality != "" {
		d.Quality = o.Quality
	}
	if d.Quality == "draft" {
		d.Size, d.Samples = "", 1
	}
	if o.FPS != 0 {
		d.FPS = o.FPS
	}
	if o.Samples != 0 {
		d.Samples = o.Samples
	}
	if o.Size != "" {
		d.Size = o.Size
	}
	if o.Audio != "" {
		d.Audio = o.Audio
	}
	if o.NoAudio {
		d.Audio = ""
	}
	return d, checkNumbers(d.FPS, d.Samples, d.Quality)
}
