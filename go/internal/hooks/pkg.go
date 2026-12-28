package hooks

// 触ったパッケージの置き場と根探し、機械のメモリ（bin/fge resident の数の上限が読む）。

import (
	"crypto/sha1"
	"encoding/hex"
	"errors"
	"fmt"
	"os"
	"os/exec"
	"path/filepath"
	"runtime"
	"strconv"
	"strings"
	"syscall"
	"time"
)

// CacheDir は触った印と検査の記録を集めて置く根 (~ は展開済み)。
func CacheDir(r *Rules) string { return expandHome(*r.FlixWork.CacheDir) }

// FlixlintDir は flixlint の版ごとの置き場（shim の jar と本体の src/ を置く）。hooks.json に flixlint の節が無ければ ""。
// version は fge-go が持つ flixlint の launcher の版（launch.Version）。
// WhyNot: hooks.json の flixlintVersion を使わない — 本体を流すのは fge-go の中の launcher で、置き場はその版と 1 対 1 でなければならない。
func FlixlintDir(r *Rules, version string) string {
	if r.Flixlint.FlixlintVersion == nil || r.Flixlint.CacheDir == nil {
		return ""
	}
	return filepath.Join(expandHome(*r.Flixlint.CacheDir), version)
}

// StateDir はそのパッケージの状態の置き場。
// WhyNot: パスをそのままフォルダ名にしないのは、長さや記号で壊れるため。
func StateDir(r *Rules, pkg string) string {
	sum := sha1.Sum([]byte(pkg))
	h := hex.EncodeToString(sum[:])[:*r.FlixWork.StateHashLen]
	return filepath.Join(CacheDir(r), h)
}

func expandHome(path string) string {
	if !strings.HasPrefix(path, "~") {
		return path
	}
	home, err := os.UserHomeDir()
	if err != nil {
		return path
	}
	return filepath.Join(home, filepath.FromSlash(strings.TrimPrefix(path, "~/")))
}

// FindPkg は編集ファイルから flix.toml まで遡ってパッケージの根を探す（無ければ空）。
// 置き換える前の写し元（古い版の make new-game の雛形）はパッケージとして扱わない。
func FindPkg(r *Rules, path string) string {
	pkg := findPkgRoot(r, path)
	if pkg != "" && isUnfilledTemplate(pkg) {
		return ""
	}
	return pkg
}

// unfilledTemplateToken は古い版の make new-game が置き換える字。project.json に残っていれば写し元のまま。
// 今の game-starter は字を持たない本物の既定値なので、これには当たらず普通のパッケージとして検査される。
// WhyNot: templates/game-starter の名前で外さない。名前で外すと、雛形を足した・名前を変えた時に
// 型検査が通らない写し元をまた検査して赤を出す（engine の Makefile の new-game も同じ字で見分ける）。
const unfilledTemplateToken = "__NAME__"

func isUnfilledTemplate(pkg string) bool {
	body, err := os.ReadFile(filepath.Join(pkg, "project.json"))
	return err == nil && strings.Contains(string(body), unfilledTemplateToken)
}

func findPkgRoot(r *Rules, path string) string {
	d, err := filepath.EvalSymlinks(path)
	if err != nil {
		d = path
	}
	d = filepath.Dir(mustAbs(d))
	for i := 0; i < *r.FlixWork.PkgSearchDepth; i++ {
		if isFile(filepath.Join(d, "flix.toml")) {
			return d
		}
		parent := filepath.Dir(d)
		if parent == d {
			return ""
		}
		d = parent
	}
	return ""
}

func mustAbs(path string) string {
	abs, err := filepath.Abs(path)
	if err != nil {
		return path
	}
	return abs
}

// Detach は起こす子を親のセッション（Windows ではコンソール）から切り離す。
func Detach(cmd *exec.Cmd) { detach(cmd) }

// PidAlive はその pid のプロセスが居るか。シグナルは送らない。
//
// WhyNot: Windows で os.Process.Signal を使わないのは、0 を送るつもりでも
// 相手を止めてしまう（TerminateProcess に化ける）ため。
func PidAlive(pid int) bool {
	if runtime.GOOS == "windows" {
		out, err := exec.Command("tasklist", "/FI", fmt.Sprintf("PID eq %d", pid), "/NH").Output()
		if err != nil {
			return true // 確かめられない時は「居る」に倒す (誤って乗っ取らない)
		}
		return strings.Contains(string(out), strconv.Itoa(pid))
	}
	proc, err := os.FindProcess(pid)
	if err != nil {
		return false
	}
	err = proc.Signal(syscall.Signal(0))
	if errors.Is(err, os.ErrProcessDone) || errors.Is(err, syscall.ESRCH) {
		return false
	}
	return true // 権限エラー等は「居る」扱い
}

// CountDaemons は MaxDaemons の決め方から常駐（bin/fge resident）の数の上限を出す。機械の物理メモリから決まり、
// 環境変数で上書きできる。
func CountDaemons(m MaxDaemons) int {
	n := *m.Fallback
	if mb, ok := MachineMemoryMB(); ok && *m.GBPerDaemon > 0 {
		n = int(float64(mb) / 1024 / *m.GBPerDaemon)
		if n < 1 {
			n = 1
		}
		if n > *m.Cap {
			n = *m.Cap
		}
	}
	if v := os.Getenv(*m.EnvVar); v != "" {
		if parsed, err := strconv.Atoi(v); err == nil {
			n = parsed
		}
	}
	if n < 1 {
		n = 1
	}
	return n
}

// MachineMemoryMB はこの機械の物理メモリ (MB)。分からなければ ok=false。
func MachineMemoryMB() (int64, bool) {
	n, ok := MachineMemoryBytes()
	return n / (1024 * 1024), ok
}

// MachineMemoryBytes はこの機械の物理メモリ (バイト)。分からなければ ok=false。
func MachineMemoryBytes() (int64, bool) {
	switch runtime.GOOS {
	case "darwin":
		out, err := exec.Command("/usr/sbin/sysctl", "-n", "hw.memsize").Output()
		if err != nil {
			return 0, false
		}
		n, err := strconv.ParseInt(strings.TrimSpace(string(out)), 10, 64)
		if err != nil {
			return 0, false
		}
		return n, true
	case "linux":
		raw, err := os.ReadFile("/proc/meminfo")
		if err != nil {
			return 0, false
		}
		for _, line := range strings.Split(string(raw), "\n") {
			if !strings.HasPrefix(line, "MemTotal:") {
				continue
			}
			fields := strings.Fields(line)
			if len(fields) < 2 {
				return 0, false
			}
			kb, err := strconv.ParseInt(fields[1], 10, 64)
			if err != nil {
				return 0, false
			}
			return kb * 1024, true
		}
	}
	return 0, false
}

func isFile(path string) bool {
	info, err := os.Stat(path)
	return err == nil && info.Mode().IsRegular()
}

func seconds(v float64) time.Duration {
	return time.Duration(v * float64(time.Second))
}
