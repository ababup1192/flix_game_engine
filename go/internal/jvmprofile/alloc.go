package jvmprofile

import (
	"fmt"
	"sort"
	"strings"
	"time"
)

// AllocRow は割り当ての表の 1 行（バイト）。
type AllocRow struct {
	Name  string  `json:"name"`
	Bytes int64   `json:"bytes"`
	Share float64 `json:"share"`
}

// AllocReport は --alloc の表。Bytes は JFR の標本が代表する割り当ての見積もりの合計で、実際の合計ではない。
type AllocReport struct {
	Samples    int        `json:"samples"`
	TotalBytes int64      `json:"totalBytes"`
	GCCount    int        `json:"gcCount"`
	GCPauseMs  float64    `json:"gcPauseMs"`
	ByPlace    []AllocRow `json:"byPlace"`
	ByType     []AllocRow `json:"byType"`
}

// BuildAlloc は割り当ての標本から、割り当てた場所（stack の先頭）と型の上位の表を作る。thread が空でなければそのスレッドだけ。
// WhyNot: 場所は先頭の 1 frame だけで数える — 含む側（呼び元）まで混ぜると、同じバイトが何度も数えられて合計を超える。
func BuildAlloc(allocs []Alloc, gc GCStats, thread string, top int) *AllocReport {
	rep := &AllocReport{GCCount: gc.Count, GCPauseMs: float64(gc.Pauses) / float64(time.Millisecond)}
	place, typ := map[string]int64{}, map[string]int64{}
	for _, a := range allocs {
		if thread != "" && a.Thread != thread {
			continue
		}
		rep.Samples++
		rep.TotalBytes += a.Bytes
		place[a.Frames[0]] += a.Bytes
		typ[a.Class] += a.Bytes
	}
	rep.ByPlace = allocRows(place, rep.TotalBytes, top)
	rep.ByType = allocRows(typ, rep.TotalBytes, top)
	return rep
}

func allocRows(m map[string]int64, total int64, top int) []AllocRow {
	out := make([]AllocRow, 0, len(m))
	for n, b := range m {
		r := AllocRow{Name: n, Bytes: b}
		if total > 0 {
			r.Share = float64(b) / float64(total)
		}
		out = append(out, r)
	}
	sort.Slice(out, func(i, j int) bool {
		if out[i].Bytes != out[j].Bytes {
			return out[i].Bytes > out[j].Bytes
		}
		return out[i].Name < out[j].Name
	})
	if top > 0 && len(out) > top {
		out = out[:top]
	}
	return out
}

// CollapsedAlloc は割り当ての flame graph 用 collapsed stacks（Collapsed と同じ形・重さはバイト）。
func CollapsedAlloc(allocs []Alloc, thread string) string {
	counts := map[string]int64{}
	for _, a := range allocs {
		if thread != "" && a.Thread != thread {
			continue
		}
		parts := make([]string, 0, len(a.Frames)+1)
		parts = append(parts, fmt.Sprintf("jvm-%d", a.PID))
		for i := len(a.Frames) - 1; i >= 0; i-- {
			parts = append(parts, strings.ReplaceAll(strings.ReplaceAll(a.Frames[i], " ", "_"), ";", ":"))
		}
		counts[strings.Join(parts, ";")] += a.Bytes
	}
	keys := make([]string, 0, len(counts))
	for k := range counts {
		keys = append(keys, k)
	}
	sort.Strings(keys)
	var b strings.Builder
	for _, k := range keys {
		fmt.Fprintf(&b, "%s %d\n", k, counts[k])
	}
	return b.String()
}

// GCLine は GC がどれだけ時間を取ったかの 1 行（表の頭に出す）。
func GCLine(a *AllocReport) string {
	return fmt.Sprintf("GC: %d 回・停止の合計 %.1f ms", a.GCCount, a.GCPauseMs)
}

// AllocText は割り当ての 2 つの表。
func AllocText(a *AllocReport) string {
	var b strings.Builder
	table := func(title string, rs []AllocRow) {
		fmt.Fprintf(&b, "\n%s（標本 %d 個・見積もりの合計 %s）\n", title, a.Samples, humanBytes(a.TotalBytes))
		for _, r := range rs {
			fmt.Fprintf(&b, "  %5.1f%%  %10s  %s\n", r.Share*100, humanBytes(r.Bytes), r.Name)
		}
	}
	table("割り当てた場所（stack の先頭・バイト）", a.ByPlace)
	table("割り当てた型（バイト）", a.ByType)
	return b.String()
}

func humanBytes(n int64) string {
	switch {
	case n >= 1<<30:
		return fmt.Sprintf("%.1f GB", float64(n)/(1<<30))
	case n >= 1<<20:
		return fmt.Sprintf("%.1f MB", float64(n)/(1<<20))
	case n >= 1<<10:
		return fmt.Sprintf("%.1f KB", float64(n)/(1<<10))
	}
	return fmt.Sprintf("%d B", n)
}
