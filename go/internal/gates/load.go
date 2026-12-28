package gates

import (
	"fmt"
	"os"
	"os/exec"
	"runtime"
	"strconv"
	"strings"

	"github.com/ababup1192/flix_game_engine/go/internal/javacmd"
)

// SystemLoad は 1 分のロードアベレージ。読めない機械（Windows）では false。
func SystemLoad() (float64, bool) {
	if b, err := os.ReadFile("/proc/loadavg"); err == nil {
		return firstFloat(string(b))
	}
	out, err := exec.Command("sysctl", "-n", "vm.loadavg").Output()
	if err != nil {
		return 0, false
	}
	return firstFloat(strings.Trim(strings.TrimSpace(string(out)), "{} "))
}

func firstFloat(s string) (float64, bool) {
	f := strings.Fields(s)
	if len(f) == 0 {
		return 0, false
	}
	v, err := strconv.ParseFloat(f[0], 64)
	return v, err == nil
}

// BusyNote は load がコア数を超えている時の 1 行（超えていなければ空）。
// WhyNot: 混んでいても止めない — 門の答えは変わらず、遅いだけなので、待つか流すかは人が決める。
func BusyNote(load float64, cores int) string {
	if load <= float64(cores) {
		return ""
	}
	return fmt.Sprintf("[verify] 機械が混んでいます（ロードアベレージ %.0f・%d コア）。門は gates.json の目安の 1.5〜2 倍かかる見込みです", load, cores)
}

func (r *Runner) busyNote() string {
	if r.Load == nil {
		return ""
	}
	load, ok := r.Load()
	if !ok {
		return ""
	}
	return BusyNote(load, runtime.NumCPU())
}

// SystemMem は物理メモリのバイト数。読めない機械（Windows）では false。
func SystemMem() (uint64, bool) {
	if b, err := os.ReadFile("/proc/meminfo"); err == nil {
		for _, line := range strings.Split(string(b), "\n") {
			if rest, ok := strings.CutPrefix(line, "MemTotal:"); ok {
				kb, err := strconv.ParseUint(strings.TrimSuffix(strings.TrimSpace(rest), " kB"), 10, 64)
				return kb * 1024, err == nil
			}
		}
		return 0, false
	}
	out, err := exec.Command("sysctl", "-n", "hw.memsize").Output()
	if err != nil {
		return 0, false
	}
	v, err := strconv.ParseUint(strings.TrimSpace(string(out)), 10, 64)
	return v, err == nil
}

// teavmDefaultMB は TeaVM の JVM の既定の上限（go/exportweb_build.go の teavmHeap の 6g）。これより大きい値は足さない。
const teavmDefaultMB = 6 * 1024

// ParallelEnv は n 本を同時に流す組の子へ足す環境変数。JVM の上限を
// 物理メモリの 50% を本数で割った割合と、1 本の既定の上限（javacmd.HeadlessHeapCapMB）の小さい方にする（FGE_MAX_RAM_PERCENT）。
// TeaVM は 1 組に 1 本（writes の teavm）なので、同じ割合の MB を上限にする。
// WhyNot: 人が自分で置いた値は上書きしない — 小さく絞って流している時に広げない。
func ParallelEnv(n int, env []string, mem func() (uint64, bool)) []string {
	if n <= 1 {
		return nil
	}
	has := func(name string) bool {
		for _, kv := range env {
			if strings.HasPrefix(kv, name+"=") {
				return true
			}
		}
		return false
	}
	pct := 50 / n
	if pct < 10 {
		pct = 10
	}
	var add []string
	total, known := uint64(0), false
	if mem != nil {
		total, known = mem()
	}
	share := int(total / (1024 * 1024) * uint64(pct) / 100)
	if !has("FGE_MAX_RAM_PERCENT") {
		ram := min(float64(pct), javacmd.HeadlessCapPercent(int64(total)))
		add = append(add, "FGE_MAX_RAM_PERCENT="+strconv.FormatFloat(ram, 'f', -1, 64))
	}
	if !has("FLIX_GE_TEAVM_XMX") && known {
		if mb := max(share, 1024); mb < teavmDefaultMB {
			add = append(add, fmt.Sprintf("FLIX_GE_TEAVM_XMX=%dm", mb))
		}
	}
	return add
}
