//go:build !windows

package proctree

import (
	"os"
	"os/exec"
	"syscall"
	"time"
)

const canWatchParent = true

// Separate は cmd を、端末の Ctrl-C が届かない組で起こす形にする（止めるのは呼ぶ側）。
func Separate(cmd *exec.Cmd) { prepare(cmd) }

// Terminate は Separate で起こした p の組へ TERM を送る（待たない）。
func Terminate(p *os.Process) { _ = syscall.Kill(-p.Pid, syscall.SIGTERM) }

// terminate は p の組へ TERM を送り、組が空になるか limit まで待つ。
func terminate(p *os.Process, limit time.Duration) {
	if syscall.Kill(-p.Pid, syscall.SIGTERM) != nil {
		return
	}
	for end := time.Now().Add(limit); time.Now().Before(end); time.Sleep(20 * time.Millisecond) {
		if syscall.Kill(-p.Pid, 0) != nil {
			return
		}
	}
}

// KillOnClose は macOS と Linux では何もしない。スクリプトの最後の exec が java をそのプロセスに置き換えるので、
// 止める相手は起こした 1 本だけで済む。
func KillOnClose(*os.Process) func() { return func() {} }

func prepare(cmd *exec.Cmd) { cmd.SysProcAttr = &syscall.SysProcAttr{Setpgid: true} }

func attach(p *os.Process) (kill, release func()) {
	return func() { _ = syscall.Kill(-p.Pid, syscall.SIGKILL) }, func() {}
}
