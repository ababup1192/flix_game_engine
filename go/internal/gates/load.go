package gates

import (
	"fmt"
	"os"
	"os/exec"
	"runtime"
	"strconv"
	"strings"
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
