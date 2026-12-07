package precommit

// 検査の出力の振り分け。止めた検査の本文は末尾に 1 塊で出し、止めなかった検査の本文は build/precommit.log へ回す。
//
// WhyNot: 判定（終了コード）には触れない。ここは出力を置く場所を変えるだけで、
// 止める・通すは各検査の終了コードのまま。

import (
	"encoding/json"
	"fmt"
	"io"
	"os"
	"path/filepath"
	"regexp"
	"strconv"
	"strings"
)

// LogPath は止めなかった検査の出力を回す先（根からの相対）。
var LogPath = filepath.Join("build", "precommit.log")

// section は 1 本の検査の出力。
type section struct {
	id   string
	code int
	body string
}

// settle は検査 1 本の結果を、止めた物と止めなかった物へ振り分ける。
func (r *runner) settle(id string, code int, body string) {
	if code == 0 {
		if strings.TrimSpace(body) != "" {
			r.quiet = append(r.quiet, section{id, 0, body})
		}
		return
	}
	body, noise := splitNoise(id, body)
	if strings.TrimSpace(noise) != "" {
		r.quiet = append(r.quiet, section{id + "（止めなかった知らせ）", 0, noise})
	}
	r.stops = append(r.stops, section{id, code, body})
}

// splitNoise は止めた検査の本文から、止めない知らせの行を分ける。
// WhyNot: jargon は error と warn を 1 本の出力に混ぜて返す。warn（止めない）を塊へ残すと止めた行が埋もれる。
func splitNoise(id, body string) (kept, noise string) {
	var k, n []string
	lines := strings.Split(strings.TrimRight(body, "\n"), "\n")
	for i := 0; i < len(lines); i++ {
		l := lines[i]
		switch {
		case id == "jargon" && strings.HasPrefix(l, "  注意 "):
			n = append(n, l)
			if i+1 < len(lines) && strings.HasPrefix(lines[i+1], "      ") {
				i++
				n = append(n, lines[i])
			}
		case id == "jargon" && strings.HasPrefix(l, "[lint-jargon] 注意"):
			n = append(n, l)
		case strings.HasPrefix(l, "flixlint facts:"):
			n = append(n, l)
		default:
			k = append(k, l)
		}
	}
	return joinLines(k), joinLines(n)
}

func joinLines(ls []string) string {
	if len(ls) == 0 {
		return ""
	}
	return strings.Join(ls, "\n") + "\n"
}

// flixlintLine は flixlint の 1 件の頭の行（path:行: 規則 id: 文）。続く行の最初が直し方。
var flixlintLine = regexp.MustCompile(`^(\S+?):(\d+): ([a-z][a-z0-9-]*): (.*)$`)

type finding struct {
	file string
	line int
	rule string
	msg  string
	fix  string
}

// findingsOf は本文から flixlint の件を取り出す。直し方は直後の字下げした 1 行目。
func findingsOf(body string) []finding {
	lines := strings.Split(body, "\n")
	var out []finding
	for i, l := range lines {
		m := flixlintLine.FindStringSubmatch(l)
		if m == nil {
			continue
		}
		n, _ := strconv.Atoi(m[2])
		f := finding{file: m[1], line: n, rule: m[3], msg: m[4]}
		if i+1 < len(lines) && strings.HasPrefix(lines[i+1], "    ") {
			f.fix = strings.TrimSpace(lines[i+1])
		}
		out = append(out, f)
	}
	return out
}

// ruleCountsLine は件を規則 id ごとに数えた 1 行（出てきた順）。無ければ空。
func ruleCountsLine(fs []finding) string {
	var order []string
	n := map[string]int{}
	for _, f := range fs {
		if n[f.rule] == 0 {
			order = append(order, f.rule)
		}
		n[f.rule]++
	}
	if len(order) == 0 {
		return ""
	}
	parts := make([]string, len(order))
	for i, id := range order {
		parts[i] = fmt.Sprintf("%s %d 件", id, n[id])
	}
	return "  規則ごと: " + strings.Join(parts, " / ") + "\n"
}

// writeTail は止めた検査の本文を末尾の 1 塊として書き、止めなかった検査の出力を build/precommit.log へ回す。
// 返す文は塊の後ろに添える 1 行（回す物が無ければ空）。
func (r *runner) writeTail() string {
	if r.opts.JSON {
		io.WriteString(r.opts.Stdout, r.jsonStops())
	} else if len(r.stops) > 0 {
		var b strings.Builder
		fmt.Fprintf(&b, "[pre-commit] 止めた検査 %d 本の出力（ここから）\n", len(r.stops))
		for _, s := range r.stops {
			fmt.Fprintf(&b, "── %s（終了コード %d）\n", s.id, s.code)
			b.WriteString(ruleCountsLine(findingsOf(s.body)))
			b.WriteString(strings.TrimRight(s.body, "\n") + "\n")
		}
		io.WriteString(r.opts.Stdout, b.String())
	}
	if len(r.quiet) == 0 {
		return ""
	}
	lines := 0
	var log strings.Builder
	for _, s := range r.quiet {
		fmt.Fprintf(&log, "== %s ==\n%s", s.id, s.body)
		lines += strings.Count(strings.TrimRight(s.body, "\n"), "\n") + 1
	}
	path := filepath.Join(r.root, LogPath)
	if err := os.MkdirAll(filepath.Dir(path), 0o755); err == nil {
		if err = os.WriteFile(path, []byte(log.String()), 0o644); err == nil {
			return fmt.Sprintf("[pre-commit] 止めなかった検査 %d 本・%d 行の出力は %s へ回しました\n", len(r.quiet), lines, filepath.ToSlash(LogPath))
		}
	}
	// WhyNot: 書けない時に黙って捨てない。出力が消えると、通ったのか見られなかったのか分からなくなる。
	if !r.opts.JSON {
		io.WriteString(r.opts.Stdout, log.String())
	}
	return ""
}

// --json の 1 件。bin/fge check --json（explainerror）と同じ並び（code・level・status・scope・where・fix.hint・msg）。
type jsonItem struct {
	Code   string     `json:"code"`
	Level  string     `json:"level"`
	Status string     `json:"status"`
	Scope  string     `json:"scope"`
	Where  *jsonWhere `json:"where,omitempty"`
	Fix    *jsonFix   `json:"fix,omitempty"`
	Msg    string     `json:"msg"`
}

type jsonWhere struct {
	File string `json:"file"`
	Line int    `json:"line,omitempty"`
}

type jsonFix struct {
	Hint string `json:"hint"`
}

// jsonStops は止めた検査を JSON の配列にする（止めた物が無ければ空の配列）。
// flixlint の件は 1 件ずつ、それ以外の検査は 1 本を 1 件にする。
func (r *runner) jsonStops() string {
	items := []jsonItem{}
	for _, s := range r.stops {
		fs := findingsOf(s.body)
		if len(fs) == 0 {
			items = append(items, jsonItem{Code: "precommit.stop", Level: "gate", Status: "fail", Scope: "file",
				Msg: s.id + ": " + strings.TrimSpace(s.body)})
			continue
		}
		for _, f := range fs {
			it := jsonItem{Code: "precommit.stop", Level: "gate", Status: "fail", Scope: "file",
				Where: &jsonWhere{f.file, f.line}, Msg: f.rule + ": " + f.msg}
			if f.fix != "" {
				it.Fix = &jsonFix{f.fix}
			}
			items = append(items, it)
		}
	}
	data, err := json.Marshal(items)
	if err != nil {
		return fmt.Sprintf("{\"error\":%q}\n", err.Error())
	}
	return string(data) + "\n"
}
