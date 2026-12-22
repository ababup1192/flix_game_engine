// Package proctree は子のプロセスを、その子が起こした物（java・ffmpeg・Blender）ごと止める所を 1 か所に持つ。
//
// macOS と Linux は子を新しいプロセスの組にし、組へ送る。Windows は Job Object に入れて閉じる。
//
// WhyNot: 組を分けると端末の Ctrl-C は子に届かない。使う側は必ず Interrupted を見て Kill を呼ぶ。
package proctree

import (
	"context"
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

// InterruptedFromMake は Interrupted と同じで、make から呼ばれた時は、呼んだ物が死んだ時にも閉じる。
//
// WhyNot: 直に打った時は見ない — 裏へ回して端末を閉じた仕事まで止める。make のレシピは間に sh を挟み、合図が fge に届かない。
func InterruptedFromMake() (context.Context, context.CancelFunc) {
	ctx, stop := Interrupted()
	if os.Getenv("MAKELEVEL") == "" || !canWatchParent {
		return ctx, stop
	}
	ctx, cancel := context.WithCancel(ctx)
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
					cancel()
					return
				}
			}
		}
	}()
	return ctx, func() { cancel(); stop() }
}
