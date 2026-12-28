package javacmd

import (
	"os"
	"strconv"
	"strings"

	"github.com/ababup1192/flix_game_engine/go/internal/hooks"
)

// HeadlessHeapCapMB はウィンドウを開かない JVM のヒープの既定の上限（MB）。
// bin/java-resolve.sh の fge_headless_ram_percent と同じ値。片方を直したらもう片方も直す。
const HeadlessHeapCapMB = 6 * 1024

// cgroupLimitFiles はコンテナのメモリの上限を書いたファイル（v2・v1）。
var cgroupLimitFiles = []string{"/sys/fs/cgroup/memory.max", "/sys/fs/cgroup/memory/memory.limit_in_bytes"}

// HeadlessRAMPercent はウィンドウを開かない JVM の MaxRAMPercentage の値。FGE_MAX_RAM_PERCENT があればその値。
// Windows は物理メモリを読まないので 50。
func HeadlessRAMPercent() string {
	if v := os.Getenv("FGE_MAX_RAM_PERCENT"); v != "" {
		return v
	}
	total, _ := hooks.MachineMemoryBytes()
	return FormatPercent(min(50, HeadlessCapPercent(containerMemory(total, cgroupLimitFiles))))
}

// HeadlessCapPercent は HeadlessHeapCapMB が物理メモリの何 % か。物理メモリが分からない（0）時は 100。
func HeadlessCapPercent(totalBytes int64) float64 {
	if totalBytes <= 0 {
		return 100
	}
	return min(100, HeadlessHeapCapMB*1024*1024*100/float64(totalBytes))
}

// FormatPercent は MaxRAMPercentage へ渡す字。
func FormatPercent(pct float64) string { return strconv.FormatFloat(pct, 'f', 4, 64) }

// containerMemory は物理メモリとコンテナの上限の小さい方。JVM はコンテナの上限に割合を掛ける。
func containerMemory(totalBytes int64, limitFiles []string) int64 {
	for _, path := range limitFiles {
		raw, err := os.ReadFile(path)
		if err != nil {
			continue
		}
		limit, err := strconv.ParseInt(strings.TrimSpace(string(raw)), 10, 64)
		if err == nil && (totalBytes <= 0 || limit < totalBytes) {
			totalBytes = limit
		}
	}
	return totalBytes
}
