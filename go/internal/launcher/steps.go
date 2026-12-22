package launcher

import (
	"bytes"
	"context"
	"errors"
	"fmt"
	"io"
	"os"
	"os/exec"
	"path/filepath"
	"regexp"
	"strings"
	"sync"

	"github.com/ababup1192/flix_game_engine/go/internal/proctree"
	"github.com/ababup1192/flix_game_engine/go/internal/shellrun"
)

// 手順（project.json の tasks.<名前>.steps）を流す。シェルを通さないので、どの OS でも同じ書き方で動く。
//
// WhyNot: `&&`・`|`・`>` を読む小さなシェルにしない — OS ごとの引用符と区切りの違いを持ち込む。順・同時・ログは JSON の形で書く。

var errStopped = errors.New("止めた")

// stepRun は 1 回の流しの間に共有する物。
type stepRun struct {
	l     *Launcher
	outMu sync.Mutex
}

func (l *Launcher) runSteps(name string, steps []Step, env map[string]string) int {
	ctx, stop := proctree.Interrupted()
	defer stop()
	r := &stepRun{l: l}
	if err := r.sequence(ctx, steps, env, false); err != nil {
		if ctx.Err() != nil {
			err = errStopped
		}
		fmt.Fprintf(l.Stderr, "task %s: %v\n", name, err)
		if ctx.Err() != nil {
			return 130
		}
		return 1
	}
	return 0
}

func (r *stepRun) sequence(ctx context.Context, steps []Step, env map[string]string, labeled bool) error {
	for _, s := range steps {
		if err := r.step(ctx, s, env, labeled); err != nil {
			return err
		}
	}
	return nil
}

// parallel は steps を同時に流し、1 つ失敗したら残りを子孫ごと止める。
func (r *stepRun) parallel(ctx context.Context, steps []Step, env map[string]string) error {
	ctx, cancel := context.WithCancelCause(ctx)
	defer cancel(nil)
	var wg sync.WaitGroup
	for _, s := range steps {
		wg.Go(func() {
			if err := r.step(ctx, s, env, true); err != nil {
				cancel(err)
			}
		})
	}
	wg.Wait()
	return context.Cause(ctx)
}

func (r *stepRun) step(ctx context.Context, s Step, env map[string]string, labeled bool) error {
	if err := context.Cause(ctx); err != nil {
		return err
	}
	switch {
	case len(s.Steps) > 0:
		return r.sequence(ctx, s.Steps, env, labeled)
	case len(s.Parallel) > 0:
		return r.parallel(ctx, s.Parallel, env)
	case s.Task != "":
		return r.task(ctx, s.Task, env, labeled)
	}
	return r.process(ctx, s, env, labeled)
}

// task は別の作業を、今の環境変数を引き継いで流す。
func (r *stepRun) task(ctx context.Context, name string, env map[string]string, labeled bool) error {
	t := r.l.Project.Tasks[name]
	inner := merge(t.Env, env)
	if len(t.Steps) > 0 {
		return r.sequence(ctx, t.Steps, inner, labeled)
	}
	return r.process(ctx, Step{Cmd: t.Cmd, Entry: t.Entry}, inner, labeled)
}

func (r *stepRun) process(ctx context.Context, s Step, env map[string]string, labeled bool) error {
	l := r.l
	label := s.Entry
	var cmd *exec.Cmd
	var err error
	if s.Entry != "" {
		cmd, err = shellrun.Command(l.script("headless-run"), s.Entry)
		env = merge(HeadlessVars(), env)
	} else {
		var argv []string
		if argv, err = expandAll(s.Cmd, env); err != nil {
			return err
		}
		label = strings.Join(argv, " ")
		cmd, err = l.taskCommand(argv)
	}
	if err != nil {
		return err
	}
	cmd.Dir = l.Root
	cmd.Env = withEnv(os.Environ(), env)
	logPath, err := expand(s.Log, env)
	if err != nil {
		return err
	}
	var tail bytes.Buffer
	if logPath != "" {
		full := filepath.Join(l.Root, filepath.FromSlash(logPath))
		if err := os.MkdirAll(filepath.Dir(full), 0o755); err != nil {
			return err
		}
		f, err := os.Create(full)
		if err != nil {
			return err
		}
		defer f.Close()
		w := io.MultiWriter(f, &tail)
		cmd.Stdout, cmd.Stderr = w, w
		r.say("[fge] %s（ログ %s）\n", label, logPath)
	} else {
		mark := ""
		if labeled {
			mark = "[" + shortLabel(s) + "] "
		}
		w := &markedWriter{r: r, mark: mark}
		defer w.flush()
		cmd.Stdout, cmd.Stderr = w, w
	}
	tree, err := proctree.Start(cmd)
	if err != nil {
		return fmt.Errorf("%s を起こせない: %w", label, err)
	}
	stopWatch := context.AfterFunc(ctx, tree.Stop)
	err = tree.Wait()
	stopWatch()
	if cause := context.Cause(ctx); cause != nil {
		return cause
	}
	if err != nil {
		why := fmt.Sprintf("%s が失敗した（%v）", label, err)
		if logPath != "" {
			why += fmt.Sprintf("\n  ログ %s の末尾:\n%s", logPath, tailLines(tail.Bytes(), 20))
		}
		return errors.New(why)
	}
	return nil
}

func (r *stepRun) say(format string, args ...any) {
	r.outMu.Lock()
	defer r.outMu.Unlock()
	fmt.Fprintf(r.l.Stdout, format, args...)
}

func shortLabel(s Step) string {
	if s.Entry != "" {
		return s.Entry
	}
	return filepath.Base(s.Cmd[0])
}

// markedWriter は同時に流れる手順の出力を、行ごとに名前を付けて混ざらないように出す。
type markedWriter struct {
	r    *stepRun
	mark string
	mu   sync.Mutex
	buf  []byte
}

func (w *markedWriter) Write(p []byte) (int, error) {
	w.mu.Lock()
	defer w.mu.Unlock()
	w.buf = append(w.buf, p...)
	for {
		i := bytes.IndexByte(w.buf, '\n')
		if i < 0 {
			return len(p), nil
		}
		w.r.say("%s%s\n", w.mark, w.buf[:i])
		w.buf = w.buf[i+1:]
	}
}

func (w *markedWriter) flush() {
	w.mu.Lock()
	defer w.mu.Unlock()
	if len(w.buf) > 0 {
		w.r.say("%s%s\n", w.mark, w.buf)
		w.buf = nil
	}
}

var varRe = regexp.MustCompile(`\$\{([A-Za-z_][A-Za-z0-9_]*)\}`)

// expand は ${名前} を env か外の環境変数の値にする。無い名前は誤り。
func expand(s string, env map[string]string) (string, error) {
	var missing string
	out := varRe.ReplaceAllStringFunc(s, func(m string) string {
		name := m[2 : len(m)-1]
		if v, ok := env[name]; ok {
			return v
		}
		if v, ok := os.LookupEnv(name); ok {
			return v
		}
		missing = name
		return m
	})
	if missing != "" {
		return "", fmt.Errorf("${%s} の値が無い（tasks の env に既定を書くか、%s=… を付けて流す）", missing, missing)
	}
	return out, nil
}

func expandAll(args []string, env map[string]string) ([]string, error) {
	out := make([]string, len(args))
	for i, a := range args {
		v, err := expand(a, env)
		if err != nil {
			return nil, err
		}
		out[i] = v
	}
	return out, nil
}
