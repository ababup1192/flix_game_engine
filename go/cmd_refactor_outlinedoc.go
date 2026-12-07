package main

import (
	"bytes"
	"encoding/json"
	"fmt"
	"os"
	"path/filepath"
	"regexp"
	"strings"
)

// outlineDocMax は outline の行に足す説明の長さ（字）。
// WhyNot: 長い説明で 1 行を折り返させない — 目次として 1 画面に収めるのが目的。
const outlineDocMax = 60

// outlineDocSep は宣言の行と説明の間。
const outlineDocSep = "  — "

// firstDocLine は宣言の上の /// コメントの 1 行目（空でない最初の行）。長ければ outlineDocMax 字で切って …。
// WhyNot: 2 行目以降は出さない — 全文は show で引ける。
func firstDocLine(lines []string, line int) string {
	for _, l := range strings.Split(docAbove(lines, line), "\n") {
		if l = strings.TrimSpace(l); l != "" {
			return clipText(l, outlineDocMax)
		}
	}
	return ""
}

var outlineHeadRe = regexp.MustCompile(`^outline (\S+)`)
var outlineDeclRe = regexp.MustCompile(`^(\s+)(\d+)  (.*)$`)

// readLinesIn は root からの相対パスの行（読めなければ nil）。同じファイルは 1 回だけ読む。
func readLinesIn(root string, cache map[string][]string, f string) []string {
	if ls, ok := cache[f]; ok {
		return ls
	}
	var ls []string
	if b, err := os.ReadFile(filepath.Join(root, f)); err == nil {
		ls = strings.Split(string(b), "\n")
	}
	cache[f] = ls
	return ls
}

// addOutlineDocsText は outline の出力（flixlint が出した物）の各宣言の行の後ろへ、その宣言の /// の 1 行目を足す。
// WhyNot: flixlint（別リポジトリ）は直さない — ソースを読み直せる Go 側で、--cached と同じ見た目にそろえる。
func addOutlineDocsText(root, text string) string {
	cache := map[string][]string{}
	file := ""
	lines := strings.Split(text, "\n")
	for i, l := range lines {
		if m := outlineHeadRe.FindStringSubmatch(l); m != nil {
			file = m[1]
			continue
		}
		m := outlineDeclRe.FindStringSubmatch(l)
		if m == nil || file == "" {
			continue
		}
		var n int
		fmt.Sscanf(m[2], "%d", &n)
		if doc := firstDocLine(readLinesIn(root, cache, file), n); doc != "" {
			lines[i] = l + outlineDocSep + doc
		}
	}
	return strings.Join(lines, "\n")
}

// addOutlineDocsJSON は outline の --json の found の各要素へ doc（/// の 1 行目）を足す。読めない・形が違う時は元のまま返す。
func addOutlineDocsJSON(root, text string) string {
	dec := json.NewDecoder(strings.NewReader(text))
	dec.UseNumber()
	var top map[string]any
	if err := dec.Decode(&top); err != nil {
		return text
	}
	found, ok := top["found"].([]any)
	if !ok {
		return text
	}
	cache := map[string][]string{}
	for _, x := range found {
		e, ok := x.(map[string]any)
		if !ok {
			continue
		}
		file, _ := e["file"].(string)
		n, _ := e["line"].(json.Number)
		line, err := n.Int64()
		if file == "" || err != nil {
			continue
		}
		if doc := firstDocLine(readLinesIn(root, cache, file), int(line)); doc != "" {
			e["doc"] = doc
		}
	}
	var buf bytes.Buffer
	enc := json.NewEncoder(&buf)
	enc.SetEscapeHTML(false)
	if err := enc.Encode(top); err != nil {
		return text
	}
	return buf.String()
}
