package checkfp

import (
	"fmt"
	"os"
	"path/filepath"
	"strconv"
	"strings"
	"time"
)

// lockStale はこれより古い鍵は、持ち主の pid が生きていても（pid の使い回しとみなして）奪う。
const lockStale = 10 * time.Minute

// Lock は root の check を 1 本にする鍵（build/check-nudge/sync.lock）。取るのは launcher.Check だけ。
//
// WhyNot: hook が鍵を取ったまま子の check を起こさない。子の launcher.Check が同じ鍵を取りに行き、待つか流れないかになるため。
type Lock struct{ path string }

func lockPath(root string) string { return filepath.Join(root, "build", "check-nudge", "sync.lock") }

// TryLock は鍵を取る。取られていれば（持ち主が生きている間）false。死んだ持ち主の鍵は奪う。
func TryLock(root string) (*Lock, bool) {
	p := lockPath(root)
	if os.MkdirAll(filepath.Dir(p), 0o755) != nil {
		return nil, false
	}
	for i := 0; i < 2; i++ {
		f, err := os.OpenFile(p, os.O_CREATE|os.O_EXCL|os.O_WRONLY, 0o644)
		if err == nil {
			fmt.Fprintf(f, "%d %d\n", os.Getpid(), time.Now().Unix())
			f.Close()
			return &Lock{path: p}, true
		}
		if LockHeld(root) {
			return nil, false
		}
		os.Remove(p) // 死んだ持ち主の鍵を奪う
	}
	return nil, false
}

// LockHeld は鍵を生きた持ち主が持っているか。
func LockHeld(root string) bool {
	b, err := os.ReadFile(lockPath(root))
	if err != nil {
		return false
	}
	f := strings.Fields(string(b))
	if len(f) != 2 {
		// 書きかけ（作った直後）は持たれているとみなす。ごく短い間だけ
		info, err := os.Stat(lockPath(root))
		return err == nil && time.Since(info.ModTime()) < 2*time.Second
	}
	pid, _ := strconv.Atoi(f[0])
	at, _ := strconv.ParseInt(f[1], 10, 64)
	if time.Since(time.Unix(at, 0)) > lockStale {
		return false
	}
	return pid > 0 && pidAlive(pid)
}

// Release は鍵を返す。
func (l *Lock) Release() {
	if l != nil {
		os.Remove(l.path)
	}
}
