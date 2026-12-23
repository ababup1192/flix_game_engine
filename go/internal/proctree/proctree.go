// Package proctree は子のプロセスを、その子が起こした物（java・ffmpeg・Blender）ごと止める所を 1 か所に持つ。
//
// macOS と Linux は子を新しいプロセスの組にし、組へ送る。Windows は Job Object に入れて閉じる。
//
// WhyNot: 組を分けると端末の Ctrl-C は子に届かない。使う側は必ず Interrupted を見て Kill を呼ぶ。
package proctree

import (
	"context"
	"errors"
	"os"
	"os/exec"
	"os/signal"
	"sync"
	"syscall"
	"time"
)

// Tree は起こした子 1 つとその子孫。
type Tree struct {
	cmd           *exec.Cmd
	kill, release func()
	once          sync.Once
	mu            sync.Mutex
	waited        bool
	// stopped は Stop が始まっていれば、止め終えた時に閉じる。
	stopped chan struct{}
}

// stopGrace は Stop が後片付けを待つ長さ。
var stopGrace = 5 * time.Second

// Start は cmd を子孫ごと止められる形で起こす。
func Start(cmd *exec.Cmd) (*Tree, error) {
	prepare(cmd)
	if err := cmd.Start(); err != nil {
		return nil, err
	}
	kill, release := attach(cmd.Process)
	return &Tree{cmd: cmd, kill: kill, release: release}, nil
}

// Wait は子の終わりを待つ。
func (t *Tree) Wait() error {
	err := t.cmd.Wait()
	t.mu.Lock()
	t.waited = true
	stopped := t.stopped
	t.mu.Unlock()
	if stopped != nil {
		<-stopped
	}
	t.release()
	return err
}

// Kill は子孫ごと止める。何度呼んでもよい。
//
// WhyNot: 待ち終えた子には送らない — 番号が別のプロセスに使い回されていると、無関係の組を止める。
func (t *Tree) Kill() {
	t.mu.Lock()
	defer t.mu.Unlock()
	if !t.waited {
		t.once.Do(t.kill)
	}
}

// Stop は子孫に終わるよう頼み、後片付けを待ってから、残った物を止める。何度呼んでもよい。Wait はこれが済むまで戻らない。
//
// WhyNot: 先頭の子の終わりだけを待たない — 先頭の sh や fge がすぐ終わり、頼みを聞かない java が残ることがある。
// WhyNot: 書き出し（export-web）を Kill で止めない — ヘッドレスの Chrome は別の組にいて、fge が頼まれた時に片付ける。
func (t *Tree) Stop() {
	t.mu.Lock()
	if t.waited || t.stopped != nil {
		t.mu.Unlock()
		return
	}
	done := make(chan struct{})
	t.stopped = done
	t.mu.Unlock()
	terminate(t.cmd.Process, stopGrace)
	t.once.Do(t.kill)
	close(done)
}

// Interrupted は INT・TERM・HUP で閉じる文脈。
func Interrupted() (context.Context, context.CancelFunc) {
	return signal.NotifyContext(context.Background(), os.Interrupt, syscall.SIGTERM, syscall.SIGHUP)
}

// ParentGone は、make から呼ばれた時に、呼んだ物が死んだら閉じる。ctx が閉じたら見るのをやめる。
//
// WhyNot: 直に打った時は見ない — 裏へ回して端末を閉じた仕事まで止める。make のレシピは間に sh を挟み、合図が fge に届かないことがある。
func ParentGone(ctx context.Context) <-chan struct{} {
	gone := make(chan struct{})
	if os.Getenv("MAKELEVEL") == "" || !canWatchParent {
		return gone
	}
	parent := os.Getppid()
	go func() {
		tick := time.NewTicker(500 * time.Millisecond)
		defer tick.Stop()
		for {
			select {
			case <-ctx.Done():
				return
			case <-tick.C:
				if os.Getppid() != parent {
					close(gone)
					return
				}
			}
		}
	}()
	return gone
}

// InterruptedFromMake は Interrupted と ParentGone のどちらかで閉じる文脈。
func InterruptedFromMake() (context.Context, context.CancelFunc) {
	outer, stop := Interrupted()
	ctx, cancel := context.WithCancel(outer)
	gone := ParentGone(ctx)
	go func() {
		select {
		case <-gone:
			cancel()
		case <-ctx.Done():
		}
	}()
	return ctx, func() { cancel(); stop() }
}

// Run は cmd を流して終わりを待つ。ctx が閉じたら子孫ごと止め、その理由を返す。
func Run(ctx context.Context, cmd *exec.Cmd) error {
	if err := context.Cause(ctx); err != nil {
		return err
	}
	tree, err := Start(cmd)
	if err != nil {
		return err
	}
	stopWatch := context.AfterFunc(ctx, tree.Stop)
	err = tree.Wait()
	stopWatch()
	if cause := context.Cause(ctx); cause != nil {
		return cause
	}
	return err
}

// ExitCode は子の終わり方を終了コードにする。合図で死んだ子は 128+番号、起こせなかった・待てなかった時は 1。
func ExitCode(err error) int {
	if err == nil {
		return 0
	}
	var ee *exec.ExitError
	if !errors.As(err, &ee) {
		return 1
	}
	if ws, ok := ee.Sys().(syscall.WaitStatus); ok && ws.Signaled() {
		return 128 + int(ws.Signal())
	}
	return ee.ExitCode()
}
