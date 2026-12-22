package dashboard

import (
	"os/exec"
	"syscall"
)

func isolateDesktop(cmd *exec.Cmd) {
	cmd.SysProcAttr = &syscall.SysProcAttr{CreationFlags: syscall.CREATE_NEW_PROCESS_GROUP}
}
