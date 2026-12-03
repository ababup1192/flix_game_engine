package hooks

// 大きなファイルを丸ごと画面へ出す Bash の形を拾う（hook-read-guard）。
//
// WhyNot: cat だけでなく head -n 400・tail・less・bat・awk・長い sed の範囲・`cat x | head -n 400` まで拾うのは、
// cat を止められた担当が次に同じ量を別の道具で出したため（丸読みの道は 1 本だけ塞いでも別の道が開く）。

import (
	"path/filepath"
	"regexp"
	"strconv"
	"strings"
)

var (
	stderrRedirect = regexp.MustCompile(`\d?>&\d|\d>\s*/dev/null|&>\s*/dev/null`)
	sedRange       = regexp.MustCompile(`^(\d+),(\d+)p$`)
	headCount      = regexp.MustCompile(`^-(?:n\s*)?(\d+)$`)
)

// BroadReadTargets は丸ごと読む形のコマンドが出すファイルの引数を拾う。拾う形:
//   - g.ReadCommands（head・tail は -n の数が g.MaxLines を超える時だけ・less・more・bat は常に）
//   - awk（NR で範囲を決めていない時）
//   - sed -n 'A,Bp'（範囲が g.MaxRangeLines を超える時）
//   - `cat X | head -n N`（N が g.MaxLines を超える時）・`cat X | less`
//
// パイプの先で grep や wc に渡す形・リダイレクトで書き出す形は拾わない（画面へ出ない）。
func BroadReadTargets(cmd string, g *ReadGuard) []string {
	var out []string
	for _, seg := range shellSplit.Split(cmd, -1) {
		seg = stderrRedirect.ReplaceAllString(seg, "")
		if strings.ContainsAny(seg, "><`") || strings.Contains(seg, "$(") {
			continue
		}
		stages := strings.Split(seg, "|")
		first := stageWords(stages[0])
		if len(first) == 0 {
			continue
		}
		name := filepath.Base(first[0])
		var rest [][]string
		for _, s := range stages[1:] {
			rest = append(rest, stageWords(s))
		}
		switch {
		case name == "cat" && len(rest) > 0:
			if tailShowsALot(rest, g) {
				out = append(out, fileArgs(first[1:])...)
			}
		case len(rest) > 0:
			// cat 以外の先頭で、パイプの先がある形（grep -n x f | head など）は絞っているので拾わない。
		case name == "head" || name == "tail":
			if n, ok := lineCount(first[1:]); ok && n > g.MaxLines {
				out = append(out, fileArgs(first[1:])...)
			}
		case contains(g.ReadCommands, name) && name != "head" && name != "tail":
			out = append(out, fileArgs(first[1:])...)
		case name == "awk":
			if !awkSelectsRows(first[1:]) {
				out = append(out, fileArgs(first[2:])...)
			}
		case name == "sed":
			out = append(out, sedWideRange(first[1:], g.MaxRangeLines)...)
		}
	}
	return out
}

func stageWords(s string) []string {
	var w []string
	for _, f := range shellWords(strings.TrimSpace(s)) {
		w = append(w, f)
	}
	// 先頭の VAR=値 は飛ばす。
	for len(w) > 0 && strings.Contains(w[0], "=") && !strings.HasPrefix(w[0], "-") {
		w = w[1:]
	}
	return w
}

// tailShowsALot は cat の先のパイプが、まだ多くを画面へ出す形か（head -n 400・less・bat）。
func tailShowsALot(rest [][]string, g *ReadGuard) bool {
	last := rest[len(rest)-1]
	if len(last) == 0 {
		return false
	}
	switch name := filepath.Base(last[0]); {
	case name == "head" || name == "tail":
		n, ok := lineCount(last[1:])
		return ok && n > g.MaxLines
	case contains(g.ReadCommands, name):
		return true
	}
	return false
}

// lineCount は head・tail の引数から行の数を読む（-n 400・-n400・-400・--lines=400）。バイト（-c）や数が無い形は ok=false。
func lineCount(args []string) (int, bool) {
	for i, a := range args {
		switch {
		case a == "-n" && i+1 < len(args):
			n, err := strconv.Atoi(strings.TrimPrefix(args[i+1], "+"))
			return n, err == nil
		case strings.HasPrefix(a, "-n") && len(a) > 2:
			n, err := strconv.Atoi(strings.TrimPrefix(a[2:], "+"))
			return n, err == nil
		case strings.HasPrefix(a, "--lines="):
			n, err := strconv.Atoi(strings.TrimPrefix(strings.TrimPrefix(a, "--lines="), "+"))
			return n, err == nil
		}
		if m := headCount.FindStringSubmatch(a); m != nil {
			n, _ := strconv.Atoi(m[1])
			return n, true
		}
	}
	return 0, false
}

// fileArgs はオプション以外の引数（ファイルの名前に見える物）。
func fileArgs(args []string) []string {
	var out []string
	skipNext := false
	for _, a := range args {
		if skipNext {
			skipNext = false
			continue
		}
		if a == "-n" || a == "-c" || a == "-s" {
			skipNext = true
			continue
		}
		if a != "" && !strings.HasPrefix(a, "-") && !strings.HasPrefix(a, "+") {
			out = append(out, a)
		}
	}
	return out
}

// awkSelectsRows は awk のプログラムが行の範囲や模様で絞っているか（NR・/模様/・~）。
func awkSelectsRows(args []string) bool {
	for _, a := range args {
		if strings.HasPrefix(a, "-") {
			continue
		}
		return strings.Contains(a, "NR") || strings.Contains(a, "/") || strings.Contains(a, "~")
	}
	return true
}

// sedWideRange は `sed -n 'A,Bp' file` の範囲が max 行を超える時のファイルの引数。
func sedWideRange(args []string, max int) []string {
	if max <= 0 {
		return nil
	}
	hasN := false
	var script string
	var files []string
	for _, a := range args {
		switch {
		case a == "-n":
			hasN = true
		case strings.HasPrefix(a, "-"):
		case script == "":
			script = a
		default:
			files = append(files, a)
		}
	}
	m := sedRange.FindStringSubmatch(script)
	if !hasN || m == nil {
		return nil
	}
	from, _ := strconv.Atoi(m[1])
	to, _ := strconv.Atoi(m[2])
	if to-from+1 <= max {
		return nil
	}
	return files
}
