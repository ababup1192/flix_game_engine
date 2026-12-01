package main

import (
	"fmt"
	"sort"
	"strings"
)

// startupTotalsLine は k:"startup" の合計（列ごとの ms）を 1 行にする。
func startupTotalsLine(rec map[string]any) string {
	totals, _ := rec["totals"].(map[string]any)
	parts := []string{}
	for _, c := range []string{"cpu", "compile", "query", "draw1", "upload", "await", "submit"} {
		parts = append(parts, fmt.Sprintf("%s=%v", c, totals[c]))
	}
	return fmt.Sprintf("frames=%v  %s  100ms超=%v  最大cpu=%v@f%v", rec["frames"], strings.Join(parts, " "), rec["over100"], rec["cpuMax"], rec["cpuMaxFrame"])
}

// startupReport は k:"startup" の 1 行（コマごとの配列を含む長い JSON）を、tail で読める数行にする。
// cpu − await は見積もり（待ちは別の API の待ちと重なりうる）。
func startupReport(rec map[string]any) string {
	var b strings.Builder
	sid, _ := rec["sid"].(string)
	why, _ := rec["why"].(string)
	backend, _ := rec["backend"].(string)
	fmt.Fprintf(&b, "[%s] startup(%s) backend=%s  %s\n", sid, why, backend, startupTotalsLine(rec))
	if o, ok := rec["origin"].(map[string]any); ok {
		fmt.Fprintf(&b, "  起点(頁を開いてからの ms)  ready=%v  tap=%v  firstFrame=%v  now=%v\n", o["readyAt"], o["tapAt"], o["firstFrameAt"], o["nowAt"])
	}
	if cpu, aw := startupCpuAwait(rec); cpu > 0 {
		fmt.Fprintf(&b, "  見積もり  wasm の実行 ≒ cpu − await = %.1f ms（cpu %.1f・await %.1f）\n", cpu-aw, cpu, aw)
	}
	if cats, ok := rec["cats"].(map[string]any); ok {
		names := make([]string, 0, len(cats))
		for n := range cats {
			names = append(names, n)
		}
		sort.Slice(names, func(i, j int) bool { return num(cats[names[i]].(map[string]any)["ms"]) > num(cats[names[j]].(map[string]any)["ms"]) })
		fmt.Fprintf(&b, "  名前ごと（ms の多い順・押す前の分は preTap）\n")
		for _, n := range names {
			c := cats[n].(map[string]any)
			fmt.Fprintf(&b, "    %-28s n=%-5v ms=%-8v max=%-7v preTap n=%v ms=%v\n", n, c["n"], c["ms"], c["max"], c["preTapN"], c["preTapMs"])
		}
	}
	if top, ok := rec["top"].([]any); ok && len(top) > 0 {
		fmt.Fprintf(&b, "  遅い呼び出し上位\n")
		for _, t := range top {
			if m, ok := t.(map[string]any); ok {
				line := fmt.Sprintf("    %6v ms  %-24v f=%v at=%v", m["ms"], m["name"], m["f"], m["at"])
				if m["len"] != nil {
					line += fmt.Sprintf(" len=%v", m["len"])
				}
				b.WriteString(line + "\n")
			}
		}
	}
	if lt, ok := rec["longTasks"].([]any); ok && len(lt) > 0 {
		fmt.Fprintf(&b, "  長いタスク [開始 ms, 長さ ms] %v\n", lt)
	}
	if th, _ := rec["rowsThinned"].(bool); th {
		fmt.Fprintf(&b, "  （コマの行は 32 KB に収めるため、何も無いコマを落とした）\n")
	}
	return strings.TrimRight(b.String(), "\n")
}

// startupCpuAwait は最初のコマ以後（f>0）の cpu と await の合計（ms）。
func startupCpuAwait(rec map[string]any) (cpu, await float64) {
	cols, _ := rec["cols"].([]any)
	rows, _ := rec["rows"].([]any)
	ci, ai := -1, -1
	for i, c := range cols {
		switch c {
		case "cpu":
			ci = i
		case "await":
			ai = i
		}
	}
	if ci < 0 || ai < 0 {
		return 0, 0
	}
	for _, r := range rows {
		row, _ := r.([]any)
		if len(row) <= ai || num(row[0]) == 0 {
			continue
		}
		cpu += num(row[ci])
		await += num(row[ai])
	}
	return cpu, await
}
