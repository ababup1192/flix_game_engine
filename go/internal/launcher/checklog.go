package launcher

// 落ちた check の全文を連番で残す（.test-logs/check.<連番>.log・最新 maxKeptCheckLogs 本まで）。
//
// WhyNot: check.log は次の check で上書きされ、緑の 1 回で落ちた全文が消える。直し方の道具（explain-error）を
// 後から同じ全文で試せるよう、落ちた分だけを古い順に消しながら残す。

import (
	"os"
	"path/filepath"
	"regexp"
	"sort"
	"strconv"
)

const maxKeptCheckLogs = 20

var keptCheckLogRe = regexp.MustCompile(`^check\.(\d+)\.log$`)

// keepFailedCheckLog は logPath（.test-logs/check.log）を check.<連番>.log へ写し、古い物を消す。失敗は黙って捨てる。
func keepFailedCheckLog(logPath string) {
	dir := filepath.Dir(logPath)
	entries, err := os.ReadDir(dir)
	if err != nil {
		return
	}
	var nums []int
	for _, e := range entries {
		if m := keptCheckLogRe.FindStringSubmatch(e.Name()); m != nil {
			n, _ := strconv.Atoi(m[1])
			nums = append(nums, n)
		}
	}
	sort.Ints(nums)
	next := 1
	if len(nums) > 0 {
		next = nums[len(nums)-1] + 1
	}
	data, err := os.ReadFile(logPath)
	if err != nil {
		return
	}
	if os.WriteFile(filepath.Join(dir, "check."+strconv.Itoa(next)+".log"), data, 0o644) != nil {
		return
	}
	nums = append(nums, next)
	for len(nums) > maxKeptCheckLogs {
		_ = os.Remove(filepath.Join(dir, "check."+strconv.Itoa(nums[0])+".log"))
		nums = nums[1:]
	}
}
