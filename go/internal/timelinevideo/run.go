package timelinevideo

import (
	"context"
	"encoding/json"
	"errors"
	"fmt"
	"io"
	"os"
	"os/exec"
	"path/filepath"
	"regexp"
	"sort"
	"strconv"
	"strings"
	"time"

	"github.com/ababup1192/flix_game_engine/go/internal/capturesize"
	"github.com/ababup1192/flix_game_engine/go/internal/resident"
)

// Deps は外へ出る所。
type Deps struct {
	Root     string
	Out, Err io.Writer
	// Prebuild は project.json の prebuild を流す（終了コード）。
	Prebuild func() int
	// BuildJar は描く入口の jar を新しくする（終了コード）。
	BuildJar func() int
	// Worker は入口を流す JVM を 1 本起こす形。
	Worker func(entry string, vars map[string]string) (*exec.Cmd, error)
	// FFmpeg は ffmpeg の道。
	FFmpeg func() (string, error)
}

// planFile は区間の置き場にある、JVM だけが知っている事の控え。
type planFile struct {
	Seconds float64 `json:"seconds"`
	Width   int     `json:"width"`
	Height  int     `json:"height"`
	Painter string  `json:"painter"`
}

var errInterrupted = errors.New("止めた。済んだ区間は残してあり、同じコマンドで続きから撮る")

// prepared は JVM を起こす前に決まる物。
type prepared struct {
	decl          Decl
	project       Project
	width, height int
	vars          map[string]string
	manifest      string
}

func prepare(d Deps, name string, change func(Decl) (Decl, error), vars map[string]string) (prepared, error) {
	var none prepared
	p, err := LoadProject(d.Root)
	if err != nil {
		return none, err
	}
	decl, ok := p.Videos[name]
	if !ok {
		return none, fmt.Errorf("project.json の videos に %q が無い\n%s", name, p.List())
	}
	if decl, err = change(decl); err != nil {
		return none, err
	}
	scale, err := p.scaleOf(decl.Size)
	if err != nil {
		return none, err
	}
	if err := CheckEntry(d.Root, decl.Entry); err != nil {
		return none, err
	}
	if d.Prebuild() != 0 {
		return none, errors.New("prebuild で止まった")
	}
	if d.BuildJar() != 0 {
		return none, errors.New("描く入口の jar を作れない")
	}
	all := map[string]string{capturesize.Env: strconv.Itoa(scale)}
	for k, v := range vars {
		all[k] = v
	}
	w, h := p.evenSize(scale)
	return prepared{decl: decl, project: p, width: w, height: h, vars: all, manifest: resident.ReadManifest(d.Root)}, nil
}

// sameInputs は用意のできた担当が、頼んだ大きさで、鍵を作った時と同じ jar から描くかを見る。
func (p prepared) sameInputs(root string, r Ready) error {
	if r.Width != p.width || r.Height != p.height {
		return fmt.Errorf("描き先が %dx%d になった（頼んだのは %dx%d）", r.Width, r.Height, p.width, p.height)
	}
	if now := resident.ReadManifest(root); now != p.manifest {
		return errors.New("撮っている途中で src が変わり、jar が作り直された。もう一度流す")
	}
	return nil
}

// Run は映像 1 本を撮る。終了コード: 0 撮れた・1 描けない・2 使い方か道具の問題。
func Run(ctx context.Context, o Options, d Deps) int {
	start := time.Now()
	fail := func(code int, err error) int {
		fmt.Fprintln(d.Err, "video: "+err.Error())
		return code
	}
	ffmpeg, err := d.FFmpeg()
	if err != nil {
		return fail(2, err)
	}
	p, err := prepare(d, o.Name, o.merge, o.Vars)
	if err != nil {
		return fail(2, err)
	}
	if p.decl.Audio != "" {
		if _, err := os.Stat(underRoot(d.Root, p.decl.Audio)); err != nil {
			return fail(2, fmt.Errorf("音 %s が無い（音なしで撮るなら --no-audio）", p.decl.Audio))
		}
	}
	version, err := exec.Command(ffmpeg, "-version").Output()
	if err != nil {
		return fail(2, fmt.Errorf("ffmpeg -version が通らない: %w", err))
	}
	firstLine, _, _ := strings.Cut(string(version), "\n")
	key, err := keyInput{Root: d.Root, Project: p.project, Decl: p.decl, Width: p.width, Height: p.height, JarManifest: p.manifest,
		FFmpegVersion: strings.TrimSpace(firstLine), Vars: o.Vars, Environ: os.Environ()}.key()
	if err != nil {
		return fail(2, err)
	}
	base := filepath.Join(d.Root, "build", "video", o.Name)
	dir := filepath.Join(base, key)
	if o.Fresh || p.manifest == "" {
		if err := os.RemoveAll(dir); err != nil {
			return fail(2, err)
		}
	}
	if err := os.MkdirAll(dir, 0o755); err != nil {
		return fail(2, err)
	}
	removeParts(dir)
	now := time.Now()
	_ = os.Chtimes(dir, now, now)
	pruneOld(base, key)

	s := shoot{o: o, d: d, p: p, dir: dir, ffmpeg: ffmpeg}
	if err := s.paint(ctx); err != nil {
		return fail(1, err)
	}
	painted := time.Since(start)
	mp4, err := s.join(ctx)
	if err != nil {
		return fail(1, err)
	}
	rel := mp4
	if r, err := filepath.Rel(d.Root, mp4); err == nil && !strings.HasPrefix(r, "..") {
		rel = r
	}
	fmt.Fprintf(d.Out, "video: %s  %s 秒・%d fps・%dx%d・%s（描いた区間 %d・使い回し %d・描画と圧縮 %.1f 秒・全部で %.1f 秒）\n", rel,
		trimFloat(float64(s.to-s.from)/float64(p.decl.FPS)), p.decl.FPS, p.width, p.height, p.decl.Quality, s.drawn, len(s.ranges)-s.drawn,
		painted.Seconds(), time.Since(start).Seconds())
	return 0
}

// shoot は 1 回の撮りの途中の状態。
type shoot struct {
	o        Options
	d        Deps
	p        prepared
	dir      string
	ffmpeg   string
	from, to int
	ranges   []Range
	drawn    int
}

func (s *shoot) segmentPath(r Range) string {
	return filepath.Join(s.dir, fmt.Sprintf("%06d-%06d.mp4", r.Start, r.Stop))
}

// layout は長さから、撮る区間とまだ無い区間を決める。
func (s *shoot) layout(seconds float64) ([]Range, error) {
	fps := s.p.decl.FPS
	end := frameAt(seconds, fps)
	s.from, s.to = frameAt(s.o.From, fps), end
	if s.o.To > 0 {
		s.to = min(frameAt(s.o.To, fps), end)
	}
	if s.from >= s.to {
		return nil, fmt.Errorf("撮る範囲が空（映像は %s 秒）", trimFloat(seconds))
	}
	s.ranges = Segments(s.from, s.to, fps)
	var missing []Range
	for _, r := range s.ranges {
		if _, err := os.Stat(s.segmentPath(r)); err != nil {
			missing = append(missing, r)
		}
	}
	return missing, nil
}

func (s *shoot) paint(ctx context.Context) error {
	planPath := filepath.Join(s.dir, "plan.json")
	var known *planFile
	if b, err := os.ReadFile(planPath); err == nil {
		var f planFile
		if json.Unmarshal(b, &f) == nil && f.Seconds > 0 {
			known = &f
		}
	}
	if known != nil {
		missing, err := s.layout(known.Seconds)
		if err != nil || len(missing) == 0 {
			return err
		}
	}
	tasks := func(r Ready) ([]Task, error) {
		if known != nil && known.Painter != r.Painter {
			// WhyNot: 前の区間と混ぜない — 描き手（GPU）が違うと、つなぎ目で画面の感じが変わる。
			old, _ := filepath.Glob(filepath.Join(s.dir, "*.mp4"))
			for _, f := range old {
				_ = os.Remove(f)
			}
		}
		b, err := json.Marshal(planFile{r.Seconds, r.Width, r.Height, r.Painter})
		if err != nil {
			return nil, err
		}
		if err := os.WriteFile(planPath, b, 0o644); err != nil {
			return nil, err
		}
		missing, err := s.layout(r.Seconds)
		if err != nil {
			return nil, err
		}
		return s.tasks(missing), nil
	}
	total := 0
	pl := pool{
		command: func(int) (*exec.Cmd, error) { return s.d.Worker(s.p.decl.Entry, s.p.vars) },
		logPath: func(n int) string { return filepath.Join(s.dir, fmt.Sprintf("worker-%d.log", n)) },
		onReady: func(r Ready) error { return s.p.sameInputs(s.d.Root, r) },
		onDone: func(t Task) {
			s.drawn++
			total += t.Frames
			fmt.Fprintf(s.d.Out, "video: 区間 %d/%d（%s・計 %d コマ）\n", len(s.ranges)-s.countMissing(), len(s.ranges), t.Label, total)
		},
		onStall: func(t Task) {
			fmt.Fprintf(s.d.Err, "video: %s のコマが 60 秒進んでいない（待ち続ける。止めるなら Ctrl-C）\n", t.Label)
		},
		stall: 60 * time.Second,
	}
	err := pl.run(ctx, s.o.Jobs, tasks)
	if ctx.Err() != nil {
		return errInterrupted
	}
	return err
}

func (s *shoot) countMissing() int {
	n := 0
	for _, r := range s.ranges {
		if _, err := os.Stat(s.segmentPath(r)); err != nil {
			n++
		}
	}
	return n
}

func (s *shoot) tasks(missing []Range) []Task {
	args := EncoderArgs(s.p.decl, s.p.width, s.p.height)
	var out []Task
	for i, r := range missing {
		final := s.segmentPath(r)
		part := fmt.Sprintf("%s.%d.part", final, os.Getpid())
		id := strconv.Itoa(i)
		fields := append([]string{"segment", id, strconv.Itoa(r.Start), strconv.Itoa(r.Stop), strconv.Itoa(s.p.decl.FPS), strconv.Itoa(s.p.decl.Samples),
			s.ffmpeg}, args...)
		sec := func(f int) string { return trimFloat(float64(f) / float64(s.p.decl.FPS)) }
		out = append(out, Task{ID: id, Line: strings.Join(append(fields, part), "\t"), Part: part, Final: final, Frames: r.Stop - r.Start,
			Label: sec(r.Start) + "〜" + sec(r.Stop) + " 秒"})
	}
	return out
}

// join は区間をつないで音を付け、出力の名前に改名する。
func (s *shoot) join(ctx context.Context) (string, error) {
	mp4 := s.o.Out
	if mp4 == "" {
		name := s.o.Name
		if s.p.decl.Quality == "draft" {
			name += "-draft"
		}
		mp4 = filepath.Join("debug", "video", name+".mp4")
	}
	mp4 = underRoot(s.d.Root, mp4)
	if err := os.MkdirAll(filepath.Dir(mp4), 0o755); err != nil {
		return "", err
	}
	var b strings.Builder
	for _, r := range s.ranges {
		fmt.Fprintf(&b, "file '%s'\n", filepath.Base(s.segmentPath(r)))
	}
	list := filepath.Join(s.dir, fmt.Sprintf("list.%d.part", os.Getpid()))
	if err := os.WriteFile(list, []byte(b.String()), 0o644); err != nil {
		return "", err
	}
	defer os.Remove(list)
	audio := s.p.decl.Audio
	if audio != "" {
		audio = underRoot(s.d.Root, audio)
	}
	fps := float64(s.p.decl.FPS)
	part := fmt.Sprintf("%s.%d.part", mp4, os.Getpid())
	out, err := exec.CommandContext(ctx, s.ffmpeg, JoinArgs(list, audio, part, float64(s.from)/fps, float64(s.to-s.from)/fps)...).CombinedOutput()
	if err != nil {
		_ = os.Remove(part)
		return "", fmt.Errorf("区間をつなげない: %w\n%s", err, out)
	}
	return mp4, os.Rename(part, mp4)
}

// underRoot は相対の道をゲームの根からの道にする。
func underRoot(root, path string) string {
	if filepath.IsAbs(path) {
		return path
	}
	return filepath.Join(root, path)
}

// removeParts は前の回が残した書きかけを消す。
// WhyNot: 全部は消さない — 同じ映像を別の端末が撮っている最中かもしれないので、1 時間触られていない物だけ。
func removeParts(dir string) {
	parts, _ := filepath.Glob(filepath.Join(dir, "*.part"))
	for _, f := range parts {
		if info, err := os.Stat(f); err == nil && time.Since(info.ModTime()) > time.Hour {
			_ = os.Remove(f)
		}
	}
}

var keyRe = regexp.MustCompile(`^[0-9a-f]{32}$`)

const keepKeys = 3

// pruneOld は古い鍵の置き場を消し、新しい 3 つだけ残す（鍵の形の名前だけを見る）。
func pruneOld(base, current string) {
	entries, _ := os.ReadDir(base)
	type old struct {
		path string
		at   time.Time
	}
	var olds []old
	for _, e := range entries {
		if !e.IsDir() || !keyRe.MatchString(e.Name()) || e.Name() == current {
			continue
		}
		if info, err := e.Info(); err == nil {
			olds = append(olds, old{filepath.Join(base, e.Name()), info.ModTime()})
		}
	}
	sort.Slice(olds, func(i, j int) bool { return olds[i].at.After(olds[j].at) })
	for i := keepKeys - 1; i < len(olds); i++ {
		_ = os.RemoveAll(olds[i].path)
	}
}

func trimFloat(v float64) string {
	return strconv.FormatFloat(float64(int64(v*1000+0.5))/1000, 'f', -1, 64)
}

// Stills は時刻ごとの静止画を debug/at/<名前>_<ミリ秒>.png に GPU で描き、debug/ からの名前（拡張子なし）を時刻の順で返す。
func Stills(ctx context.Context, name string, times []float64, size string, vars map[string]string, d Deps) ([]string, error) {
	change := func(decl Decl) (Decl, error) {
		if size != "" {
			decl.Size = size
		}
		return decl, nil
	}
	p, err := prepare(d, name, change, vars)
	if err != nil {
		return nil, err
	}
	dir := filepath.Join(d.Root, "debug", "at")
	if err := os.MkdirAll(dir, 0o755); err != nil {
		return nil, err
	}
	var names []string
	var tasks []Task
	for i, t := range times {
		n := fmt.Sprintf("%s_%05d", name, int(t*1000+0.5))
		names = append(names, "at/"+n)
		final := filepath.Join(dir, n+".png")
		part := fmt.Sprintf("%s.%d.part", final, os.Getpid())
		id := strconv.Itoa(i)
		tasks = append(tasks, Task{ID: id, Line: strings.Join([]string{"still", id, strconv.FormatFloat(t, 'f', -1, 64), part}, "\t"),
			Part: part, Final: final, Frames: 1, Label: trimFloat(t) + " 秒の静止画"})
	}
	logs := filepath.Join(d.Root, "build", "video", name)
	if err := os.MkdirAll(logs, 0o755); err != nil {
		return nil, err
	}
	pl := pool{
		command: func(int) (*exec.Cmd, error) { return d.Worker(p.decl.Entry, p.vars) },
		logPath: func(n int) string { return filepath.Join(logs, fmt.Sprintf("still-%d.log", n)) },
		onReady: func(r Ready) error {
			for _, t := range times {
				if t > r.Seconds {
					return fmt.Errorf("%s 秒は映像の長さ（%s 秒）を超える", trimFloat(t), trimFloat(r.Seconds))
				}
			}
			return p.sameInputs(d.Root, r)
		},
		onDone:  func(t Task) { fmt.Fprintf(d.Out, "rendered: %s\n", filepath.ToSlash(mustRel(d.Root, t.Final))) },
		onStall: func(t Task) { fmt.Fprintf(d.Err, "render: %s が 60 秒進んでいない\n", t.Label) },
		stall:   60 * time.Second,
	}
	// WhyNot: 少ない枚数で 2 本起こさない — JVM の用意（約 4 秒）の方が、描く時間より長い。
	jobs := 1
	if len(times) > 12 {
		jobs = 2
	}
	err = pl.run(ctx, jobs, func(Ready) ([]Task, error) { return tasks, nil })
	if ctx.Err() != nil {
		return nil, errors.New("止めた")
	}
	return names, err
}

func mustRel(root, path string) string {
	if r, err := filepath.Rel(root, path); err == nil {
		return r
	}
	return path
}

// WorkerEnv は担当の JVM に渡す環境。常駐や flix run へ回す変数を外す（どちらも標準入力の仕事が届かない）。
func WorkerEnv(environ []string, vars map[string]string) []string {
	drop := map[string]bool{"HEADLESS_RESIDENT": true, "FGE_HEADLESS_FALLBACK": true, "FGE_GPU": true}
	var out []string
	for _, kv := range environ {
		k, _, _ := strings.Cut(kv, "=")
		if _, over := vars[k]; !over && !drop[k] && k != "JAVA_TOOL_OPTIONS" {
			out = append(out, kv)
		}
	}
	if _, own := vars["JAVA_TOOL_OPTIONS"]; !own {
		out = append(out, "JAVA_TOOL_OPTIONS=-Djava.awt.headless=true")
	}
	for k, v := range vars {
		out = append(out, k+"="+v)
	}
	return out
}
