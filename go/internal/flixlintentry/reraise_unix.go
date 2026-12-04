//go:build !windows

package flixlintentry

import (
	"os"
	"os/signal"
	"syscall"
)

func reraise(s os.Signal) {
	signal.Reset(s)
	if sig, ok := s.(syscall.Signal); ok {
		syscall.Kill(os.Getpid(), sig)
	}
}
