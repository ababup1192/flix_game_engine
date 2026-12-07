package explainerror

// --at <file[:行]>: 保存済みのログから、その行を含むブロックだけを全文で出す。JVM を起こさない。

import (
	"fmt"
	"io"
	"strconv"
	"strings"
)

const maxAtBlocks = 6

// runAt は log の中から o.At のブロックを全文で出す。
// `file:行` はその行のブロック（同じ行に複数あれば先頭の maxAtBlocks 件）、`file` はそのファイルの全部（連鎖の畳みなし）。
func runAt(out io.Writer, r *Rules, log string, o Options) (int, error) {
	file, lineStr, hasLine := strings.Cut(o.At, ":")
	line := 0
	if hasLine {
		n, err := strconv.Atoi(lineStr)
		if err != nil {
			return 2, fmt.Errorf("--at は file か file:行 で渡す（%q）", o.At)
		}
		line = n
	}
	lines := splitLines(r.Ansi.ReplaceAllString(log, ""))
	blocks := parseBlocks(r, lines)
	var hits []int
	var seen []string
	for i, b := range blocks {
		if !sameFile(b.path, file) {
			continue
		}
		n, _ := strconv.Atoi(b.lineno)
		if hasLine && n != line {
			seen = append(seen, b.lineno)
			continue
		}
		hits = append(hits, i)
	}
	if len(hits) == 0 {
		if len(seen) > 0 {
			fmt.Fprintf(out, "%s の %d 行のブロックは無い。このファイルのブロックの行: %s\n", file, line, strings.Join(firstN(seen, 30), ","))
		} else {
			fmt.Fprintf(out, "%s のブロックは保存したログに無い\n", file)
		}
		return 1, nil
	}
	for k, i := range hits {
		if k >= maxAtBlocks && hasLine {
			fmt.Fprintf(out, "（ほか %d 件。--at %s で全部）\n", len(hits)-k, file)
			break
		}
		fmt.Fprintln(out, blockText(lines, blocks, i))
		fmt.Fprintln(out)
	}
	return 0, nil
}

func sameFile(logPath, want string) bool {
	return logPath == want || strings.HasSuffix(logPath, "/"+want) || strings.HasSuffix(want, "/"+logPath)
}

func firstN(s []string, n int) []string {
	if len(s) > n {
		return s[:n]
	}
	return s
}
