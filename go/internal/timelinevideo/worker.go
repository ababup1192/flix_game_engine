package timelinevideo

import (
	"bufio"
	"context"
	"errors"
	"fmt"
	"io"
	"os"
	"os/exec"
	"strconv"
	"strings"
	"sync"
	"time"

	"github.com/ababup1192/flix_game_engine/go/internal/proctree"
)

// Task は担当に渡す仕事 1 つ。Part に書かせ、Frames コマ描けたら Final に改名する。
type Task struct {
	ID          string
	Line        string
	Part, Final string
	Frames      int
	Label       string
}

// Ready は担当の用意ができた時の答え。
type Ready struct {
	Seconds       float64
	Width, Height int
	Painter       string
}

// pool は同じ入口の JVM を何本か起こし、空いた物へ仕事を渡す。
type pool struct {
	// command は n 番目の担当を起こす形（標準入出力は pool が決める）。
	command func(n int) (*exec.Cmd, error)
	logPath func(n int) string
	// onReady は担当が用意できるたびに呼ぶ。誤りなら全部を止める。
	onReady func(Ready) error
	// onDone は仕事が済んで改名した後に呼ぶ（1 度に 1 つ）。
	onDone func(Task)
	// onStall はコマが stall の間進まない時に 1 度呼ぶ。
	onStall func(Task)
	stall   time.Duration
}

const prefix = "[timeline] "

// run は仕事を全部済ませるか、最初の失敗で止める。plan は 1 本目の用意ができてから仕事を決める（長さは JVM だけが知っている）。
func (p pool) run(ctx context.Context, jobs int, plan func(Ready) ([]Task, error)) error {
	ctx, cancel := context.WithCancelCause(ctx)
	defer cancel(nil)
	queue := make(chan Task)
	planned := make(chan int, 1)
	var wg sync.WaitGroup
	var mu sync.Mutex
	var once sync.Once
	worker := func(n int) {
		defer wg.Done()
		err := p.work(ctx, n, queue, &mu, func(r Ready) error {
			if err := p.onReady(r); err != nil {
				return err
			}
			var err error
			once.Do(func() {
				var tasks []Task
				if tasks, err = plan(r); err != nil {
					return
				}
				planned <- len(tasks)
				go func() {
					defer close(queue)
					for _, t := range tasks {
						select {
						case queue <- t:
						case <-ctx.Done():
							return
						}
					}
				}()
			})
			return err
		})
		if err != nil {
			cancel(err)
		}
	}
	wg.Add(1)
	go worker(0)
	select {
	case n := <-planned:
		for i := 1; i < min(jobs, n); i++ {
			wg.Add(1)
			go worker(i)
		}
	case <-ctx.Done():
	}
	wg.Wait()
	return context.Cause(ctx)
}

// work は担当 1 本の一生。
func (p pool) work(ctx context.Context, n int, queue <-chan Task, mu *sync.Mutex, ready func(Ready) error) (err error) {
	cmd, err := p.command(n)
	if err != nil {
		return err
	}
	log, err := os.Create(p.logPath(n))
	if err != nil {
		return err
	}
	defer log.Close()
	in, err := cmd.StdinPipe()
	if err != nil {
		return err
	}
	out, err := cmd.StdoutPipe()
	if err != nil {
		return err
	}
	cmd.Stderr = log
	tree, err := proctree.Start(cmd)
	if err != nil {
		return fmt.Errorf("描く JVM を起こせない: %w", err)
	}
	lines := make(chan []string)
	exited := make(chan struct{})
	go func() {
		defer close(lines)
		readAnswers(out, log, lines, exited)
	}()
	quit := false
	defer func() {
		// 標準入力を閉じると JVM は ffmpeg を止めて終わる。終わらなければ子孫ごと止める。
		_ = in.Close()
		close(exited)
		timer := time.AfterFunc(5*time.Second, tree.Kill)
		waitErr := tree.Wait()
		timer.Stop()
		if err == nil && quit && waitErr != nil {
			err = p.failure(n, "描き終えた後に JVM が誤りで終わった: "+waitErr.Error())
		}
	}()

	answer := func(stalled func()) ([]string, error) {
		for {
			var timeout <-chan time.Time
			if stalled != nil && p.stall > 0 {
				timeout = time.After(p.stall)
			}
			select {
			case <-ctx.Done():
				return nil, context.Cause(ctx)
			case a, ok := <-lines:
				if !ok {
					return nil, p.failure(n, "描く JVM が途中で終わった")
				}
				return a, nil
			case <-timeout:
				stalled()
				stalled = nil
			}
		}
	}

	a, err := answer(nil)
	if err != nil {
		return err
	}
	r, err := parseReady(a)
	if err != nil {
		return p.failure(n, err.Error())
	}
	if err := ready(r); err != nil {
		return err
	}
	for {
		var t Task
		var ok bool
		select {
		case <-ctx.Done():
			return context.Cause(ctx)
		case t, ok = <-queue:
		}
		if !ok {
			if ctx.Err() != nil {
				return context.Cause(ctx)
			}
			quit = true
			_, _ = io.WriteString(in, "quit\n")
			return nil
		}
		if _, err := io.WriteString(in, t.Line+"\n"); err != nil {
			return p.failure(n, "描く JVM へ仕事を渡せない: "+err.Error())
		}
		if err := p.await(n, t, answer); err != nil {
			_ = os.Remove(t.Part)
			return err
		}
		if err := os.Rename(t.Part, t.Final); err != nil {
			return err
		}
		mu.Lock()
		p.onDone(t)
		mu.Unlock()
	}
}

// await は仕事 t の答えを待つ。
func (p pool) await(n int, t Task, answer func(func()) ([]string, error)) error {
	for {
		a, err := answer(func() { p.onStall(t) })
		if err != nil {
			return err
		}
		switch {
		case a[0] == "frame":
		case a[0] == "done" && len(a) == 3 && a[1] == t.ID:
			if got, err := strconv.Atoi(a[2]); err != nil || got != t.Frames {
				return p.failure(n, fmt.Sprintf("%s: %d コマ頼んで %s コマ描けた", t.Label, t.Frames, a[2]))
			}
			return nil
		case a[0] == "failed" && len(a) >= 3:
			return p.failure(n, t.Label+": "+strings.Join(a[2:], " "))
		default:
			return p.failure(n, "読めない答え: "+strings.Join(a, " "))
		}
	}
}

// readAnswers は標準出力の `[timeline] ` の行だけを答えとして渡し、ほかの行はログへ写す。
func readAnswers(out io.Reader, log io.Writer, lines chan<- []string, exited <-chan struct{}) {
	r := bufio.NewReader(out)
	for {
		s, err := r.ReadString('\n')
		s = strings.TrimRight(s, "\r\n")
		if body, ok := strings.CutPrefix(s, prefix); ok {
			select {
			case lines <- strings.Split(body, "\t"):
			case <-exited:
			}
		} else if s != "" {
			fmt.Fprintln(log, s)
		}
		if err != nil {
			return
		}
	}
}

func parseReady(a []string) (Ready, error) {
	if a[0] != "ready" || len(a) != 5 {
		return Ready{}, errors.New(strings.TrimPrefix(strings.Join(a, " "), "unavailable "))
	}
	sec, e1 := strconv.ParseFloat(a[1], 64)
	w, e2 := strconv.Atoi(a[2])
	h, e3 := strconv.Atoi(a[3])
	if err := errors.Join(e1, e2, e3); err != nil {
		return Ready{}, err
	}
	return Ready{Seconds: sec, Width: w, Height: h, Painter: a[4]}, nil
}

// failure は理由にログの末尾を添える。
func (p pool) failure(n int, why string) error {
	b, _ := os.ReadFile(p.logPath(n))
	lines := strings.Split(strings.TrimSpace(string(b)), "\n")
	if len(lines) > 12 {
		lines = lines[len(lines)-12:]
	}
	return fmt.Errorf("%s\n  ログ %s の末尾:\n    %s", why, p.logPath(n), strings.Join(lines, "\n    "))
}
