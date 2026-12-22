//go:build !windows

package dashboard

import (
	"os/exec"
	"syscall"
)

// WhyNot: 同じグループでは Dashboard の Ctrl-C が終了要求より先に Java へ届く。
func isolateDesktop(cmd *exec.Cmd) {
	cmd.SysProcAttr = &syscall.SysProcAttr{Setpgid: true}
}
