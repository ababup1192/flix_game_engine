// Package videoclip は `bin/fge video <flow>` の本体: flow の mark in_ / out_ の区間だけを音付きの mp4 にする。
// 撮るのは engine の VideoOut.tapeMain（環境変数 FLOW_CLIP が付いた時の道）。ここは java を起こす前の確かめと、環境変数の組み立て・出力の確かめだけを持つ。
//
// WhyNot: ffprobe で秒数を測らない — 区間数・コマ数・秒数は Flix が出す 1 行（`[video] N 区間・M コマ（fps）…`）を写す。
// WhyNot: --view を持たない — 雛形の FlowVideo は FLOW_VIEW を見ない（見るようになってから足す）。
// WhyNot: ffmpeg が無い時に SoftRaster の PNG 連番へ落とさない — 4 倍遅いうえ mp4 に束ねるにも ffmpeg が要るので、撮る前に止めて直し方を言う。
package videoclip

import (
	"archive/zip"
	"bytes"
	"errors"
	"fmt"
	"io"
	"io/fs"
	"math"
	"os"
	"path/filepath"
	"regexp"
	"strconv"
	"strings"

	"github.com/ababup1192/flix_game_engine/go/internal/capturesize"
)

// Options は引数を解いた物。
type Options struct {
	Quality    string
	MaxFrames  int
	Flow       string // ゲームの根からの flow のパス
	Out        string // 空なら debug/video/<名前>.mp4
	FPS        int
	CPU        bool
	Keep       bool
	Resolution capturesize.Size
}

// DefaultFPS は mp4 のコマの速さ（FlowVideo の既定と同じ）。
const DefaultFPS = 30

// Usage は引数の誤りの時に出す 1 行。
const Usage = "使い方: bin/fge video <flow> [--out <mp4>] [--fps N] [--resolution WxH] [--quality draft|standard|high] [--duration 秒] [--cpu] [--keep]   （ゲームのフォルダで。解像度は設計サイズの整数倍で各辺8192までの偶数。--duration は出力の上限秒数で、flow の fps が出力 fps の整数倍のときに使用可）"

// Parse は引数を解く。
func Parse(args []string) (Options, error) {
	size, args, err := capturesize.Split(args)
	if err != nil {
		return Options{}, err
	}
	if size.Width%2 != 0 || size.Height%2 != 0 {
		return Options{}, fmt.Errorf("--resolution は動画の幅・高さを両方とも偶数にしてください")
	}
	var duration float64
	o := Options{FPS: DefaultFPS, Resolution: size}
	for i := 0; i < len(args); i++ {
		a := args[i]
		value := func() (string, error) {
			if i+1 >= len(args) {
				return "", fmt.Errorf("%s の値が無い", a)
			}
			i++
			return args[i], nil
		}
		switch {
		case a == "--cpu":
			o.CPU = true
		case a == "--keep":
			o.Keep = true
		case a == "--out":
			v, err := value()
			if err != nil {
				return o, err
			}
			o.Out = v
		case a == "--quality":
			v, err := value()
			if err != nil {
				return o, err
			}
			if v != "draft" && v != "standard" && v != "high" {
				return o, errors.New("--quality は draft / standard / high から選んでください")
			}
			o.Quality = v
		case a == "--duration":
			v, err := value()
			if err != nil {
				return o, err
			}
			duration, err = strconv.ParseFloat(v, 64)
			if err != nil || !(duration > 0) || math.IsInf(duration, 0) {
				return o, errors.New("--duration は正の秒数で指定してください")
			}
		case a == "--fps":
			v, err := value()
			if err != nil {
				return o, err
			}
			n, err := strconv.Atoi(v)
			if err != nil || n < 1 || n > 120 {
				return o, fmt.Errorf("--fps は 1〜120 の整数（%s）", v)
			}
			o.FPS = n
		case strings.HasPrefix(a, "-"):
			return o, fmt.Errorf("旗 %s は無い", a)
		case o.Flow == "":
			o.Flow = a
		default:
			return o, errors.New("flow は 1 つだけ")
		}
	}
	if duration > 0 {
		frames := math.Floor(duration*float64(o.FPS) + 1e-9)
		if frames < 1 || frames > math.MaxInt32 {
			return o, errors.New("--duration が出力できるフレーム数の範囲外です")
		}
		o.MaxFrames = int(frames)
	}
	if o.Flow == "" {
		return o, errors.New("flow が無い")
	}
	return o, nil
}

// Cmd は走らせる子プロセス。
type Cmd struct {
	Dir    string
	Env    []string // 親の環境へ足す KEY=VALUE
	Path   string
	Args   []string
	Stdout io.Writer
	Stderr io.Writer
}

// Deps は外へ出る所（テストが差し替える）。
type Deps struct {
	Root   string // ゲームの根（cwd）
	Engine string
	Out    io.Writer
	Err    io.Writer
	// Resolve は ffmpeg の道（ffmpegcmd.Resolve）。
	Resolve func(gameRoot, engineDir string) (string, error)
	// Run は子プロセスを流して終了コードを返す。
	Run func(Cmd) (int, error)
}

var clipLine = regexp.MustCompile(`^\[video\] clip →`)

// Run は撮る。終了コード: 0 撮れた・1 flow が止まった・2 道具か engine か入口の問題。
func Run(o Options, d Deps) int {
	name := strings.TrimSuffix(filepath.Base(o.Flow), ".flow")
	if !isRegular(filepath.Join(d.Root, "project.json")) {
		fmt.Fprintln(d.Err, "video: ここはゲームのフォルダでない（project.json が無い）。ゲームのフォルダで流す")
		return 2
	}
	if !isRegular(filepath.Join(d.Root, o.Flow)) {
		fmt.Fprintf(d.Err, "video: flow %s が無い（ゲームのフォルダからの道で書く。例 e2e/record.flow）\n", o.Flow)
		return 2
	}
	if ok, why := EngineSupportsClip(d.Engine); !ok {
		fmt.Fprintln(d.Err, "video: "+why)
		return 2
	}
	if !HasFlowVideo(d.Root) {
		fmt.Fprintln(d.Err, "video: src/ に pub def play() を持つ FlowVideo が無い。雛形 2D・3D の src/dev/render/FlowVideo.flix を写す")
		return 2
	}
	scale, err := o.Resolution.Scale(d.Root)
	if err != nil {
		fmt.Fprintln(d.Err, "video:", err)
		return 2
	}
	ffmpeg, err := d.Resolve(d.Root, d.Engine)
	if err != nil {
		fmt.Fprintln(d.Err, "video: ffmpeg: "+err.Error())
		return 2
	}
	mp4 := o.Out
	if mp4 == "" {
		mp4 = filepath.Join("debug", "video", name+".mp4")
	}
	if !filepath.IsAbs(mp4) {
		mp4 = filepath.Join(d.Root, mp4)
	}
	work := filepath.Join(d.Root, "debug", "video", "clip", name)
	_ = os.RemoveAll(work)
	// WhyNot: 前に撮った mp4 を撮る前に消さない — 落ちた時に前の物が残る方が親切（engine は .part.mp4 に書いて 0 で改名する）。
	env := []string{
		"FLOW=" + o.Flow,
		"FLOW_OUT=" + work,
		"FLOW_CLIP=" + mp4,
		"FLOW_FPS=" + strconv.Itoa(o.FPS),
		"FFMPEG=" + ffmpeg,
		"JAVA_TOOL_OPTIONS=-Djava.awt.headless=true",
		"FLIX_CMD=" + filepath.Join(d.Engine, "bin", "flix"),
	}
	if scale != "" {
		env = append(env, capturesize.Env+"="+scale)
	}
	if o.MaxFrames > 0 {
		env = append(env, "FLOW_MAX_FRAMES="+strconv.Itoa(o.MaxFrames))
	}
	if o.Quality != "" {
		env = append(env, "FLOW_QUALITY="+o.Quality)
	}
	if o.CPU {
		env = append(env, "FGE_GPU=off")
	}
	if buildsOnlyFlowVideo(d) {
		env = append(env, narrowEnv+"=FlowVideo")
	}
	seen := false
	var tail summary
	stdout := &lineWriter{w: d.Out, on: func(l string) {
		if clipLine.MatchString(l) {
			seen = true
		}
		tail.note(l)
	}}
	code, err := d.Run(Cmd{Dir: d.Root, Env: env, Path: filepath.Join(d.Engine, "bin", "headless-run"),
		Args: []string{"FlowVideo.play"}, Stdout: stdout, Stderr: d.Err})
	stdout.flush()
	cleanup := func() {
		if !o.Keep {
			_ = os.RemoveAll(work)
		}
	}
	if err != nil {
		fmt.Fprintln(d.Err, "video: headless-run を起こせない: "+err.Error())
		cleanup()
		return 2
	}
	if !seen {
		cleanup()
		fmt.Fprintln(d.Err, "video: この FlowVideo / engine は video に対応していない（[video] clip → の行が出なかった）。engine を上げる・雛形の FlowVideo を写す")
		return 2
	}
	if code != 0 {
		cleanup()
		fmt.Fprintf(d.Err, "video: 撮れなかった（終了コード %d）。mp4 は書いていない\n", code)
		return code
	}
	if !isRegular(mp4) {
		cleanup()
		fmt.Fprintf(d.Err, "video: 終了コード 0 なのに %s が無い\n", mp4)
		return 2
	}
	cleanup()
	rel, rerr := filepath.Rel(d.Root, mp4)
	if rerr != nil || strings.HasPrefix(rel, "..") {
		rel = mp4
	}
	if tail.last != "" {
		fmt.Fprintln(d.Out, "video: "+rel+"  "+tail.last)
	} else {
		fmt.Fprintln(d.Out, "video: "+rel)
	}
	return 0
}

const narrowEnv = "FGE_HEADLESS_NARROW"

// buildsOnlyFlowVideo は、動画の入口だけの jar（build/headless/narrow-FlowVideo）で撮るか。ソースを直した後の jar 作りが短い。
//
// WhyNot: headless-run の既定に FlowVideo を足さない — make tape も同じ入口を流し、全部入りの jar の指紋で「撮り済み」を決めている（mk/tape.mk）。
// WhyNot: 全部入りの jar が新しい時・まだ無い時は絞らない — 新しければそのまま使えて、無ければ先に作った jar を分け合う道（全部入りだけ）が速い。
func buildsOnlyFlowVideo(d Deps) bool {
	if _, set := os.LookupEnv(narrowEnv); set {
		return false
	}
	if !isRegular(filepath.Join(d.Root, "build", "headless", "headless.jar")) {
		return false
	}
	var status bytes.Buffer
	code, err := d.Run(Cmd{Dir: d.Root, Path: filepath.Join(d.Engine, "bin", "headless-run"),
		Args: []string{"--status"}, Stdout: &status, Stderr: io.Discard})
	return err == nil && code == 0 && strings.TrimSpace(status.String()) == "stale"
}

// summary は Flix の完了行（`[video] N 区間・M コマ（…）→ <mp4>`）を覚える。
type summary struct{ last string }

var doneLine = regexp.MustCompile(`^\[video\] (\d+ 区間・.*?)\s*→`)

func (s *summary) note(l string) {
	if m := doneLine.FindStringSubmatch(l); m != nil {
		s.last = m[1]
	}
}

// EngineSupportsClip は engine の VideoOut が FLOW_CLIP を知っているか。VideoOut が見つからなければ true（行の確かめが二重の守り）。
func EngineSupportsClip(engine string) (bool, string) {
	const hint = "この engine は video に対応していない（VideoOut に FLOW_CLIP が無い）。engine を上げる（bin/fge use-engine）"
	src := filepath.Join(engine, "engine_full", "src", "full", "VideoOut.flix")
	if b, err := os.ReadFile(src); err == nil {
		if bytes.Contains(b, []byte("FLOW_CLIP")) {
			return true, ""
		}
		return false, hint
	}
	// 配った engine は engine_full の束（zip）の中にある。
	z, err := zip.OpenReader(filepath.Join(engine, "engine_full", "artifact", "package.fpkg"))
	if err != nil {
		return true, ""
	}
	defer z.Close()
	for _, f := range z.File {
		if !strings.HasSuffix(f.Name, "full/VideoOut.flix") {
			continue
		}
		r, err := f.Open()
		if err != nil {
			return true, ""
		}
		b, _ := io.ReadAll(r)
		r.Close()
		if bytes.Contains(b, []byte("FLOW_CLIP")) {
			return true, ""
		}
		return false, hint
	}
	return true, ""
}

var flowVideoPlay = regexp.MustCompile(`(?m)^\s*pub def play\(\)`)

// HasFlowVideo は src/ に `mod FlowVideo` と `pub def play()` を持つ .flix があるか。
func HasFlowVideo(root string) bool {
	found := false
	_ = filepath.WalkDir(filepath.Join(root, "src"), func(p string, e fs.DirEntry, err error) error {
		if err != nil || found || e.IsDir() || !strings.HasSuffix(p, ".flix") {
			return nil
		}
		b, rerr := os.ReadFile(p)
		if rerr == nil && bytes.Contains(b, []byte("mod FlowVideo")) && flowVideoPlay.Match(b) {
			found = true
		}
		return nil
	})
	return found
}

func isRegular(p string) bool {
	info, err := os.Stat(p)
	return err == nil && info.Mode().IsRegular()
}

// lineWriter は書かれた物をそのまま w へ流しつつ、1 行ごとに on を呼ぶ。
type lineWriter struct {
	w   io.Writer
	on  func(string)
	buf []byte
}

func (l *lineWriter) Write(p []byte) (int, error) {
	if l.w != nil {
		if _, err := l.w.Write(p); err != nil {
			return 0, err
		}
	}
	l.buf = append(l.buf, p...)
	for {
		i := bytes.IndexByte(l.buf, '\n')
		if i < 0 {
			break
		}
		l.on(strings.TrimRight(string(l.buf[:i]), "\r"))
		l.buf = l.buf[i+1:]
	}
	return len(p), nil
}

func (l *lineWriter) flush() {
	if len(l.buf) > 0 {
		l.on(strings.TrimRight(string(l.buf), "\r\n"))
		l.buf = nil
	}
}
