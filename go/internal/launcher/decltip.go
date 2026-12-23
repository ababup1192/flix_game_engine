package launcher

// 型検査が落ちた時に、誤りの行を含む宣言を refactor show で読む 1 行を添える。
//
// WhyNot: 誤りの前後を見たいという理由でファイルを丸読みする担当が多かったので、
// 誤りの出力のすぐ後に、本文だけを行番号つきで読む道具の形を渡す。索引は --cached で引く
// （java を起こさない・古い索引や無い索引では何も出さない）。

import (
	"context"
	"encoding/json"
	"fmt"
	"os"
	"os/exec"
	"path/filepath"
	"regexp"
	"strconv"
	"strings"
	"time"
)

var (
	ansiRe   = regexp.MustCompile("\x1b\\[[0-9;]*m")
	flixLoc  = regexp.MustCompile(`((?:\b[A-Za-z]:)?[^\s:()]+\.flix):(\d+)`)
	declWait = 5 * time.Second
)

// errorLocation は check のログの最初の file:line（ファイルは root からの相対）。
func errorLocation(log, root string) (rel string, line int, ok bool) {
	m := flixLoc.FindStringSubmatch(ansiRe.ReplaceAllString(log, ""))
	if m == nil {
		return "", 0, false
	}
	n, err := strconv.Atoi(m[2])
	if err != nil {
		return "", 0, false
	}
	path := m[1]
	if filepath.IsAbs(path) {
		r, err := filepath.Rel(root, path)
		if err != nil || strings.HasPrefix(r, "..") {
			return "", 0, false
		}
		path = r
	}
	return filepath.ToSlash(path), n, true
}

// declAtLine は outline --json の答えから、line を含む宣言（line 以前で最後に始まる宣言）の名前。
func declAtLine(answer string, line int) (sym string, ok bool) {
	start := strings.Index(answer, "{")
	if start < 0 {
		return "", false
	}
	var js struct {
		Found []struct {
			Line int    `json:"line"`
			Kind string `json:"kind"`
			Sym  string `json:"sym"`
		} `json:"found"`
	}
	if json.Unmarshal([]byte(answer[start:]), &js) != nil {
		return "", false
	}
	for _, d := range js.Found {
		if d.Kind != "case" && d.Line <= line && d.Sym != "" {
			sym, ok = d.Sym, true
		}
	}
	return sym, ok
}

// rootLocation は explain-error --root が出す直す最初の位置（構文エラーの根）。出せなければ ok が偽。
// WhyNot: 最初のエラーの位置ではなく根にするのは、Flix がファイル名順に出すため、最初の件が連鎖の末端になりうるため。
func (l *Launcher) rootLocation(log string) (rel string, line int, ok bool) {
	ctx, cancel := context.WithTimeout(context.Background(), declWait)
	defer cancel()
	cmd := exec.CommandContext(ctx, l.Self, "explain-error", "--root")
	cmd.Dir = l.Root
	cmd.Stdin = strings.NewReader(log)
	cmd.WaitDelay = 300 * time.Millisecond
	out, err := cmd.Output()
	if err != nil {
		return "", 0, false
	}
	file, n, found := strings.Cut(strings.TrimSpace(string(out)), ":")
	if !found || file == "" {
		return "", 0, false
	}
	line, err = strconv.Atoi(n)
	if err != nil || line < 1 {
		return "", 0, false
	}
	return filepath.ToSlash(file), line, true
}

// declTip は落ちた check のログから案内の 1 行を作る（作れなければ空）。
func (l *Launcher) declTip(logPath string) string {
	b, err := os.ReadFile(logPath)
	if err != nil {
		return ""
	}
	rel, line, ok := l.rootLocation(string(b))
	if !ok {
		rel, line, ok = errorLocation(string(b), l.Root)
	}
	if !ok {
		return ""
	}
	ctx, cancel := context.WithTimeout(context.Background(), declWait)
	defer cancel()
	cmd := exec.CommandContext(ctx, l.Self, "refactor", "outline", rel, "--cached", "--json")
	cmd.Dir = l.Root
	cmd.WaitDelay = 300 * time.Millisecond
	out, _ := cmd.CombinedOutput()
	sym, ok := declAtLine(string(out), line)
	if !ok {
		return ""
	}
	return fmt.Sprintf("誤りの行（%s:%d）を含む宣言を読む: bin/fge refactor show %s --numbered（ファイルを丸読みしない）", rel, line, sym)
}
