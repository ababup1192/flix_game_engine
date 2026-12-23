package taperun

import (
	"bytes"
	"context"
	"crypto/sha256"
	"encoding/hex"
	"errors"
	"fmt"
	"io"
	"os"
	"os/exec"
	"path/filepath"
	"strings"
	"sync"
	"time"

	"github.com/ababup1192/flix_game_engine/go/internal/linemark"
	"github.com/ababup1192/flix_game_engine/go/internal/proctree"
)

// recipeVersion は撮り方の版。撮り方を変えて前の動画を使い回してはいけない時に上げる。
const recipeVersion = "taperun 1"

// Deps は外の道具（テストが差し替える）。
type Deps struct {
	Root     string
	Out, Err io.Writer
	// FFmpeg は ffmpeg の場所。
	FFmpeg func() (string, error)
	// BuildJar は録画の jar を新しくする。Jar はその jar の場所。
	BuildJar func() (*exec.Cmd, error)
	Jar      func() string
	// Play は FlowVideo.play を流す形。env はそこへ足す環境変数。
	Play func(env map[string]string) (*exec.Cmd, error)
	// Export は bin/fge export-web を args で流す形。
	Export func(args []string) *exec.Cmd
	Shell  func(text string) (*exec.Cmd, error)
	Task   func(ctx context.Context, name string, env map[string]string) error
	// Page は bin/fge tape を args で流す形。
	Page func(args []string) *exec.Cmd
}

type runner struct {
	Deps
	s      Settings
	ffmpeg string
	print  string
	outMu  sync.Mutex
}

const (
	shot    = 0
	halted  = 1 // flow が途中で止まった。そこまでの動画はある。
	missing = 2 // 動画が無い。
)

// Shoot は flow を撮り、ブラウザ版を書き出し、頁を作る。
//
// WhyNot: commit と ffmpeg を撮った後に確かめない — 頁を作る時に無いと分かると、録画と書き出しの数分を捨てる。
func Shoot(ctx context.Context, s Settings, d Deps) int {
	r := &runner{Deps: d, s: s}
	if !r.hasCommit() {
		return r.fail(2, "commit が無い（ゲームのフォルダで最初の commit を作ってから流す: git add -A && git commit）")
	}
	if code := r.findFFmpeg(); code != 0 {
		return code
	}
	start := time.Now()
	// WhyNot: 録画と書き出しを始めてから jar を作らない — jar を作る時にゲームの語彙（assets/talk/vocab*.json）を書き直すので、書き出しが途中の物を拾う。
	jar, err := r.BuildJar()
	if err != nil {
		return r.fail(2, "%v", err)
	}
	if r.child(ctx, jar) != nil {
		if ctx.Err() != nil {
			return 130
		}
		return r.fail(1, "録画の jar を作れなかった")
	}
	if r.print, err = r.fingerprint(); err != nil {
		r.say("tape: 前の録画と入力が同じかを確かめられないので撮り直す（%v）\n", err)
	}
	if err := os.MkdirAll(s.Web, 0o755); err != nil {
		return r.fail(1, "%v", err)
	}

	slots := make(chan struct{}, s.Jobs)
	var background *export
	if s.Play {
		if s.Jobs == 1 {
			if code := r.exportNow(ctx, "tape", "書き出さずに撮るなら TAPE_PLAY=0"); code != 0 {
				return r.orInterrupted(ctx, code)
			}
		} else {
			r.say("tape: ブラウザ版の書き出しを録画と並べて走らせる（ログ %s）\n", r.exportLog())
			slots <- struct{}{}
			background = r.exportInBackground(ctx, func() { <-slots })
		}
	}

	results := make([]int, len(s.Flows))
	var wg sync.WaitGroup
	for i, flow := range s.Flows {
		if r.reusable(flow) {
			r.say("[%s] 前に撮った時と入力が同じなので撮らない（撮り直すなら TAPE_FRESH=1）\n", nameOf(flow))
			continue
		}
		// WhyNot: 割り込みの後に枠を取らせない — 撮り始めは前の動画を消すので、撮らない flow の動画まで無くなる。
		select {
		case slots <- struct{}{}:
		case <-ctx.Done():
		}
		if ctx.Err() != nil {
			break
		}
		wg.Go(func() {
			defer func() { <-slots }()
			results[i] = r.shoot(ctx, flow)
		})
	}
	wg.Wait()
	if ctx.Err() != nil {
		background.stop()
		return 130
	}
	code := 0
	for i, res := range results {
		switch res {
		case missing:
			background.stop()
			return r.fail(1, "%s を撮れなかった", nameOf(s.Flows[i]))
		case halted:
			code = 1
		}
	}
	r.say("tape: 録画まで %d 秒\n", int(time.Since(start).Seconds()))
	if background != nil {
		if err := background.wait(); err != nil {
			if ctx.Err() != nil {
				return 130
			}
			r.say("%s", tail(r.exportLog(), 30))
			return r.fail(1, "ブラウザ版を書き出せなかった（ログ %s）。直したら bin/fge tape-publish で頁だけ作る（録画は撮り直さない・書き出さずに撮るなら TAPE_PLAY=0）", r.exportLog())
		}
		r.sayExportSummary()
		if c := r.afterExport(ctx); c != 0 {
			return r.orInterrupted(ctx, c)
		}
	}
	if c := r.page(ctx); c != 0 {
		return r.orInterrupted(ctx, c)
	}
	r.say("tape: %d 秒\n", int(time.Since(start).Seconds()))
	return code
}

// Publish は録画に触らず、ブラウザ版の書き出しと頁だけを作り直す。
func Publish(ctx context.Context, s Settings, d Deps) int {
	r := &runner{Deps: d, s: s}
	if !r.hasCommit() {
		return r.fail(2, "commit が無い（ゲームのフォルダで最初の commit を作ってから流す: git add -A && git commit）")
	}
	for _, f := range s.Flows {
		if !isFile(filepath.Join(r.pageDir(f), "tape.json")) {
			fmt.Fprintf(r.Err, "tape-publish: debug/tape/%s/tape.json が無い（先に bin/fge tape で撮る）\n", nameOf(f))
			return 2
		}
	}
	if code := r.findFFmpeg(); code != 0 {
		return code
	}
	if s.Play {
		if err := os.MkdirAll(s.Web, 0o755); err != nil {
			return r.fail(1, "%v", err)
		}
		if code := r.exportNow(ctx, "tape-publish", "書き出さずに作るなら TAPE_PLAY=0"); code != 0 {
			return r.orInterrupted(ctx, code)
		}
	}
	return r.orInterrupted(ctx, r.page(ctx))
}

// child は cmd を画面へ出しながら流し、ctx が閉じたら子孫ごと止める。
func (r *runner) child(ctx context.Context, cmd *exec.Cmd) error {
	cmd.Stdout, cmd.Stderr = r.Out, r.Err
	return proctree.Run(ctx, cmd)
}

func (r *runner) orInterrupted(ctx context.Context, code int) int {
	if ctx.Err() != nil {
		return 130
	}
	return code
}

func (r *runner) say(format string, args ...any) {
	r.outMu.Lock()
	defer r.outMu.Unlock()
	fmt.Fprintf(r.Out, format, args...)
}

func (r *runner) fail(code int, format string, args ...any) int {
	r.outMu.Lock()
	defer r.outMu.Unlock()
	fmt.Fprintf(r.Err, "tape: "+format+"\n", args...)
	return code
}

func (r *runner) git(args ...string) ([]byte, error) {
	cmd := exec.Command("git", args...)
	cmd.Dir = r.Root
	return cmd.Output()
}

func (r *runner) hasCommit() bool {
	_, err := r.git("rev-parse", "--verify", "-q", "HEAD")
	return err == nil
}

func (r *runner) findFFmpeg() int {
	p, err := r.FFmpeg()
	if err != nil {
		return r.fail(2, "%v", err)
	}
	r.ffmpeg = p
	return 0
}

func (r *runner) pageDir(flow string) string {
	return filepath.Join(r.Root, "debug", "tape", nameOf(flow))
}

// fingerprint は録画の入力の指紋。
//
// WhyNot: flow のファイルだけを見ない — 台詞・Doc・src のどれが変わっても同じ flow から違う動画になる。git の木と作業ツリーの差で全部を拾う。
// WhyNot: jar を外さない — engine の束だけが替わった時は git の差に出ない（lib は git の外）。
func (r *runner) fingerprint() (string, error) {
	h := sha256.New()
	scope := []string{"--", ".", ":!debug", ":!build"}
	head, err := r.git("rev-parse", "HEAD")
	if err != nil {
		return "", err
	}
	diff, err := r.git(append([]string{"diff", "HEAD", "--binary"}, scope...)...)
	if err != nil {
		return "", err
	}
	others, err := r.git(append([]string{"ls-files", "-o", "--exclude-standard", "-z"}, scope...)...)
	if err != nil {
		return "", err
	}
	fmt.Fprintf(h, "%s\n%s\n%d\n", recipeVersion, head, len(diff))
	h.Write(diff)
	for _, f := range strings.Split(string(others), "\x00") {
		if f == "" {
			continue
		}
		fmt.Fprintf(h, "\n%s\n", f)
		if err := hashPath(h, filepath.Join(r.Root, f)); err != nil {
			return "", err
		}
	}
	fmt.Fprintln(h, "\njar")
	if err := hashFile(h, r.Jar()); err != nil {
		return "", err
	}
	fmt.Fprintf(h, "\nviews=%q x264=%q aac=%q env=%v\n", r.s.Views, r.s.X264, r.s.AAC, r.s.Env)
	return hex.EncodeToString(h.Sum(nil))[:32], nil
}

// hashPath は git が挙げた 1 件。リンクは指す先の字、フォルダ（中に別の git を持つ物）は道だけを入れる。
func hashPath(h io.Writer, path string) error {
	info, err := os.Lstat(path)
	switch {
	case err != nil:
		return err
	case info.Mode()&os.ModeSymlink != 0:
		to, err := os.Readlink(path)
		fmt.Fprintln(h, "link", to)
		return err
	case info.IsDir():
		return nil
	}
	return hashFile(h, path)
}

func hashFile(h io.Writer, path string) error {
	f, err := os.Open(path)
	if err != nil {
		return err
	}
	defer f.Close()
	_, err = io.Copy(h, f)
	return err
}

// suffix は頁のファイル名に付ける画面の印（2 画面の時の縦だけ）。
func (r *runner) suffix(view string) string {
	if view == "phone" && len(r.s.Views) > 1 {
		return "-phone"
	}
	return ""
}

func (r *runner) mark(flow string) string { return r.print + " " + flow }

func (r *runner) reusable(flow string) bool {
	if r.s.Fresh || r.print == "" {
		return false
	}
	dir := r.pageDir(flow)
	b, err := os.ReadFile(filepath.Join(dir, ".shot"))
	if err != nil || strings.TrimSpace(string(b)) != r.mark(flow) {
		return false
	}
	for _, v := range r.s.Views {
		if !isFile(filepath.Join(dir, "tape"+r.suffix(v)+".json")) || !isFile(filepath.Join(dir, "video"+r.suffix(v)+".mp4")) {
			return false
		}
	}
	return true
}

// shoot は flow 1 本を画面ごとに撮り、debug/tape/<名前> へ置く。
func (r *runner) shoot(ctx context.Context, flow string) int {
	name := nameOf(flow)
	w := &linemark.Writer{Out: r.Out, Mu: &r.outMu, Mark: "[" + name + "] "}
	defer w.Flush()
	giveUp := func(format string, args ...any) int {
		fmt.Fprintf(w, "tape: "+format+"\n", args...)
		return missing
	}
	if ctx.Err() != nil {
		return missing
	}
	video := filepath.Join(r.Root, "debug", "video", name)
	page := r.pageDir(flow)
	for _, old := range []string{video, video + "-phone", page} {
		if err := os.RemoveAll(old); err != nil {
			return giveUp("%v", err)
		}
	}
	if err := os.MkdirAll(page, 0o755); err != nil {
		return giveUp("%v", err)
	}
	result := shot
	for _, view := range r.s.Views {
		src, rel := video, "debug/video/"+name
		if view == "phone" {
			src, rel = src+"-phone", rel+"-phone"
		}
		env := map[string]string{"FLOW": flow, "FLOW_OUT": rel, "FLOW_VIEW": view, "FFMPEG": r.ffmpeg}
		for k, v := range r.s.Env {
			env[k] = v
		}
		cmd, err := r.Play(env)
		if err != nil {
			return giveUp("%v", err)
		}
		cmd.Stdout, cmd.Stderr = w, w
		if err := proctree.Run(ctx, cmd); err != nil {
			if ctx.Err() != nil {
				return missing
			}
			// WhyNot: ここで諦めない — 途中で止まった flow も、そこまでの頁を見て直す。
			result = halted
		}
		tape, err := os.ReadFile(filepath.Join(src, "tape.json"))
		if err != nil {
			return giveUp("%s/tape.json を書けなかった", rel)
		}
		if err := os.WriteFile(filepath.Join(page, "tape"+r.suffix(view)+".json"), tape, 0o644); err != nil {
			return giveUp("%v", err)
		}
		args, err := muxArgs(src, filepath.Join(page, "video"+r.suffix(view)+".mp4"), r.s.X264, r.s.AAC)
		if err != nil {
			return giveUp("%v", err)
		}
		mux := exec.Command(r.ffmpeg, args...)
		mux.Dir, mux.Stdout, mux.Stderr = r.Root, w, w
		if err := proctree.Run(ctx, mux); err != nil {
			return giveUp("mp4 に束ねられなかった: %v", err)
		}
		if !r.s.Keep && result == shot {
			_ = os.RemoveAll(src)
		}
	}
	// WhyNot: 途中で止まった flow に印を書かない — 直して打ち直した時に、止まった動画を使い回す。
	if result == shot && r.print != "" {
		if err := os.WriteFile(filepath.Join(page, ".shot"), []byte(r.mark(flow)+"\n"), 0o644); err != nil {
			return giveUp("%v", err)
		}
	}
	return result
}

// muxArgs は FlowVideo が書いたコマと音（dir）を mp4 に束ねる ffmpeg の引数（mk/tape.mk の flow-mp4 と同じ並び）。
// WhyNot: crop を外さない — CPU で塗った連番 PNG は奇数のままで、yuv420p の H.264 は幅と高さが偶数でないと止まる。
func muxArgs(dir, out string, x264, aac []string) ([]string, error) {
	b, err := os.ReadFile(filepath.Join(dir, "fps.txt"))
	if err != nil {
		return nil, err
	}
	fps := strings.TrimSpace(string(b))
	args := []string{"-y", "-loglevel", "error"}
	if mkv := filepath.Join(dir, "frames.mkv"); isFile(mkv) {
		args = append(args, "-i", mkv)
	} else {
		args = append(args, "-framerate", fps, "-i", filepath.Join(dir, "f%04d.png"))
	}
	args = append(args, "-f", "f64be", "-ar", "44100", "-ac", "2", "-i", filepath.Join(dir, "audio.f64"),
		"-vf", "crop=trunc(iw/2)*2:trunc(ih/2)*2")
	args = append(args, x264...)
	args = append(args, "-r", fps)
	args = append(args, aac...)
	return append(args, "-shortest", "-movflags", "+faststart", out), nil
}

func isFile(p string) bool {
	info, err := os.Stat(p)
	return err == nil && !info.IsDir()
}

func (r *runner) exportLog() string { return filepath.Join(r.s.Web, "export.log") }

// exportArgs は書き出しの引数。
// WhyNot: --draft を外さない — 遊べるまでの予算で赤の書き出しは消え、録画まで止まる。赤の束は頁を作る時に web-check が見て置かない。
func (r *runner) exportArgs() []string {
	args := []string{"export-web", ".", "--draft", "--out", filepath.Join(r.s.Web, "out"), "--work", filepath.Join(r.s.Web, "work")}
	if r.s.Reuse {
		args = append(args, "--reuse")
	}
	return args
}

func (r *runner) exportNow(ctx context.Context, who, hint string) int {
	if err := r.child(ctx, r.Export(r.exportArgs())); err != nil {
		fmt.Fprintf(r.Err, "%s: ブラウザ版を書き出せなかった（%s）\n", who, hint)
		return 1
	}
	return r.afterExport(ctx)
}

// export は裏の書き出し。
type export struct {
	cancel context.CancelFunc
	done   chan struct{}
	err    error
}

func (r *runner) exportInBackground(ctx context.Context, release func()) *export {
	ctx, cancel := context.WithCancel(ctx)
	e := &export{cancel: cancel, done: make(chan struct{})}
	go func() {
		defer close(e.done)
		defer release()
		log, err := os.Create(r.exportLog())
		if err != nil {
			e.err = err
			return
		}
		cmd := r.Export(r.exportArgs())
		cmd.Stdout, cmd.Stderr = log, log
		e.err = proctree.Run(ctx, cmd)
		log.Close()
		if e.err != nil && ctx.Err() == nil {
			r.say("%stape: ブラウザ版の書き出しが止まった（ログ %s）。録画は撮り終えるまで続け、最後に止まる。直したら bin/fge tape-publish（録画は撮り直さない）\n",
				tail(r.exportLog(), 8), r.exportLog())
		}
	}()
	return e
}

func (e *export) wait() error { <-e.done; return e.err }

func (e *export) stop() {
	if e != nil {
		e.cancel()
		<-e.done
	}
}

func (r *runner) sayExportSummary() {
	b, _ := os.ReadFile(r.exportLog())
	for _, line := range strings.Split(string(b), "\n") {
		if strings.HasPrefix(line, "export-web:") {
			r.say("%s\n", line)
		}
	}
}

func (r *runner) afterExport(ctx context.Context) int {
	env := map[string]string{"FFMPEG": r.ffmpeg, "TAPE_WEB": r.s.Web}
	if r.s.AfterTask != "" {
		if err := r.Task(ctx, r.s.AfterTask, env); err != nil {
			return r.fail(1, "書き出しの後の作業 %s: %v", r.s.AfterTask, err)
		}
		return 0
	}
	if r.s.AfterShell == "" {
		return 0
	}
	cmd, err := r.Shell(r.s.AfterShell)
	if err != nil {
		return r.fail(1, "%v", err)
	}
	cmd.Dir = r.Root
	if cmd.Env == nil {
		cmd.Env = os.Environ()
	}
	for k, v := range env {
		cmd.Env = append(cmd.Env, k+"="+v)
	}
	if err := r.child(ctx, cmd); err != nil {
		return r.fail(1, "TAPE_AFTER_EXPORT が失敗した: %v", err)
	}
	return 0
}

func (r *runner) page(ctx context.Context) int {
	args := []string{"--dir"}
	if len(r.s.Flows) > 1 {
		args = []string{"--group"}
	}
	for _, f := range r.s.Flows {
		args = append(args, "debug/tape/"+nameOf(f))
	}
	if r.s.Play {
		args = append(args, "--play", filepath.Join(r.s.Web, "out"))
	}
	if r.child(ctx, r.Page(args)) != nil {
		return 1
	}
	return 0
}

func tail(path string, n int) string {
	b, err := os.ReadFile(path)
	if err != nil && !errors.Is(err, os.ErrNotExist) {
		return err.Error() + "\n"
	}
	lines := bytes.Split(bytes.TrimRight(b, "\n"), []byte("\n"))
	if len(lines) > n {
		lines = lines[len(lines)-n:]
	}
	return string(bytes.Join(lines, []byte("\n"))) + "\n"
}
