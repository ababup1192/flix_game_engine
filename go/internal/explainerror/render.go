package explainerror

// Report の描画（人向けの文と --json）。

import (
	"encoding/json"
	"fmt"
	"sort"
	"strings"
)

const (
	// MaxRunes は人向けの出力の上限（rune）。日本語は 1 字が約 1 トークン。
	MaxRunes     = 2500
	maxRoots     = 3
	maxPerFile   = 3
	maxBodies    = 12
	maxMsgRunes  = 160
	maxDepsMods  = 3
	defaultAtLog = ".test-logs/check.log"
	testLogPath  = ".test-logs/test.log"
)

func clipRunes(s string, n int) string {
	r := []rune(s)
	if len(r) <= n {
		return s
	}
	return string(r[:n-1]) + "…"
}

// Render は Report を人向けの文にする。成功は 1 行。上限を超えたら本文つきの件を減らす。
func (rep Report) Render() string {
	if !rep.Failed {
		note := ""
		if n := rep.warnings(); n > 0 {
			where := ""
			if rep.LogPath != "" {
				where = " — 全文は " + rep.LogPath
			}
			note = fmt.Sprintf(" (警告 %d 件%s)", n, where)
		}
		return "[" + rep.verb() + "] OK" + note
	}
	if rep.passthrough != "" || len(rep.Entries) == 0 {
		return rep.passthrough
	}
	for limit := maxBodies; limit >= 0; limit-- {
		if s := rep.render(limit, maxPerFile); len([]rune(s)) <= MaxRunes {
			return s
		}
	}
	// 本文を 0 にしても超える時は、処方箋を絞ってから切る。
	short := rep
	if len(short.Tips) > 2 {
		short.Tips = short.Tips[:2]
	}
	s := short.render(0, 0)
	if len([]rune(s)) > MaxRunes {
		tail := "\n" + rep.fixAllLine()
		s = clipRunes(strings.TrimSuffix(s, tail), MaxRunes-len([]rune(tail))) + tail
	}
	return s
}

func (rep Report) warnings() int {
	if rep.Failed {
		return 0
	}
	return len(rep.Entries)
}

func (rep Report) atExample() string {
	if len(rep.Roots) > 0 {
		return atOf(rep.Roots[0].Entry)
	}
	if len(rep.Bodies) > 0 {
		return atOf(rep.Bodies[0].Entry)
	}
	return "<file:行>"
}

func atOf(e Entry) string {
	if e.Line == 0 {
		return e.File
	}
	return fmt.Sprintf("%s:%d", e.File, e.Line)
}

func (rep Report) render(bodyLimit, perFile int) string {
	var out []string
	head := fmt.Sprintf("[%s] NG %d 件", rep.verb(), rep.Count)
	if rep.LogPath != "" {
		head += " — 全文 " + rep.LogPath
	}
	head += "・1 件だけ全文は bin/fge explain-error --at " + rep.atExample() + rep.atLogFlag()
	out = append(out, head)

	for i, rt := range rep.Roots {
		if i >= maxRoots {
			out = append(out, fmt.Sprintf("ほか %d ファイルに構文エラー", len(rep.Roots)-maxRoots))
			break
		}
		e := rt.Entry
		out = append(out, fmt.Sprintf("根 %d（%s:%d）%s  %s", i+1, e.File, e.Line, e.Kind+" Error", clipRunes(e.Msg, maxMsgRunes)))
		if rt.Hint != "" {
			out = append(out, "    → "+rt.Hint)
		}
		if rt.Chain > 0 {
			out = append(out, fmt.Sprintf("    同じファイルの後続の %d 件は連鎖の疑い（数だけ）", rt.Chain))
		}
		if rt.Unread > 0 {
			out = append(out, fmt.Sprintf("    他ファイルの %d 件は、このファイル（mod %s）の宣言が読めていない", rt.Unread, rt.Mod))
		}
	}

	switch {
	case rep.DepsUnreadable:
		out = append(out, rep.depsLine())
	case len(rep.UseMissing) > 0:
		out = append(out, "use 漏れの疑い（宣言は engine の api にある）:")
		for _, m := range rep.UseMissing {
			if rep.EngineRepo {
				out = append(out, fmt.Sprintf("  %s ×%d（mod の use・パッケージの置き場を確かめる）", m.Mod, m.Count))
			} else {
				out = append(out, fmt.Sprintf("  %s ×%d（use fge::{%s} を mod の頭に。bin/fge engine-uses で足せる）", m.Mod, m.Count, m.Mod))
			}
		}
	}

	out = append(out, rep.bodyLines(bodyLimit, perFile)...)
	for _, t := range rep.Tips {
		out = append(out, fmt.Sprintf("処方箋: [%s] %s", t.Key, t.Text))
	}
	out = append(out, rep.fixAllLine())
	return strings.Join(out, "\n")
}

// fixAllLine は最後の行に置く。tail で末尾だけ見られても残るように頭ではなく末尾へ。
func (rep Report) fixAllLine() string {
	return fixAllLine(rep.verb(), rep.Count, rep.LogPath)
}

func fixAllLine(verb string, count int, logPath string) string {
	where := ""
	if logPath != "" {
		where = "全文 " + logPath + " を読み、"
	}
	return fmt.Sprintf("→ 次の %s の前に %d 件を全部直す（%s1 件直すたびに %s を打ち直さない）", verb, count, where, verb)
}

func (rep Report) verb() string {
	if rep.Verb == "" {
		return VerbCheck
	}
	return rep.Verb
}

// atLogFlag は --at が既定の check.log でなく test.log を読むための --log。
func (rep Report) atLogFlag() string {
	if rep.verb() != VerbTest {
		return ""
	}
	return " --log " + testLogPath
}

func (rep Report) depsLine() string {
	var tops []string
	total := 0
	for i, m := range rep.UseMissing {
		total += m.Count
		if i < maxDepsMods {
			tops = append(tops, fmt.Sprintf("%s ×%d", m.Mod, m.Count))
		}
	}
	line := "依存（engine の package・lib）が読めていない疑い。flix.toml の依存・use の先を確かめる"
	if len(tops) > 0 {
		line += fmt.Sprintf("（未定義の Mod %d 個・%d 件。上位 %s）", len(rep.UseMissing), total, strings.Join(tops, "・"))
	}
	return line
}

// bodyLines はファイルごとに最初の perFile 件、全体で limit 件までの本文つきの件。
func (rep Report) bodyLines(limit, perFile int) []string {
	type group struct {
		file   string
		bodies []Body
	}
	var groups []*group
	byFile := map[string]*group{}
	for _, b := range rep.Bodies {
		g, ok := byFile[b.Entry.File]
		if !ok {
			g = &group{file: b.Entry.File}
			byFile[g.file] = g
			groups = append(groups, g)
		}
		g.bodies = append(g.bodies, b)
	}
	var out []string
	shown, hidden := 0, 0
	for _, g := range groups {
		counts := map[string]int{}
		var kinds []string
		for _, b := range g.bodies {
			if _, ok := counts[b.Entry.Kind]; !ok {
				kinds = append(kinds, b.Entry.Kind)
			}
			counts[b.Entry.Kind] += b.Same
		}
		var head []string
		for _, k := range kinds {
			head = append(head, fmt.Sprintf("%s %d", k, counts[k]))
		}
		// 直しの案が付いた件を先に出す（出せる件数が限られるので、直しの手がかりが無い件より先に）。
		sort.SliceStable(g.bodies, func(i, j int) bool { return g.bodies[i].Hint != "" && g.bodies[j].Hint == "" })
		var lines []string
		for i, b := range g.bodies {
			if i >= perFile || shown >= limit {
				hidden += b.Same
				continue
			}
			shown++
			lines = append(lines, bodyLine(b))
		}
		if len(lines) > 0 {
			out = append(out, fmt.Sprintf("%s（%s）", g.file, strings.Join(head, "・")))
			out = append(out, lines...)
		}
	}
	if hidden > 0 {
		out = append(out, fmt.Sprintf("ほか %d 件の本文は bin/fge explain-error --at <file> か全文", hidden))
	}
	return out
}

func bodyLine(b Body) string {
	e := b.Entry
	msg := e.Msg
	if msg == "" {
		msg = e.Label
	}
	s := fmt.Sprintf("  :%d  %s", e.Line, clipRunes(msg, maxMsgRunes))
	if b.Hint != "" {
		s += "  → " + b.Hint
	}
	if b.Same > 1 {
		s += fmt.Sprintf("  ×%d", b.Same)
		if len(b.Where) > 0 {
			w := b.Where
			if len(w) > 2 {
				w = append(w[:2:2], "…")
			}
			s += "（" + strings.Join(w, ",") + "）"
		}
	}
	return s
}

// --json の 1 件。checkres の 1 件の並び（code・level・status・where・fix.hint・msg）にそろえる。
//
// WhyNot: code を check.error 1 本にして、種類は msg に入れる。checkres は表に無い code を出せず、
// 種類ごとの code は flixlint（別リポ）の表を先に足してから。
type jsonItem struct {
	Code   string     `json:"code"`
	Level  string     `json:"level"`
	Status string     `json:"status"`
	Metric string     `json:"metric,omitempty"`
	Got    int        `json:"got,omitempty"`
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

// JSON は Report を checkres の並びの JSON 配列にする（成功は空の配列）。
func (rep Report) JSON() string {
	items := []jsonItem{}
	add := func(it jsonItem) {
		it.Code, it.Level, it.Status = "check.error", "gate", "fail"
		if it.Scope == "" {
			it.Scope = "file"
		}
		items = append(items, it)
	}
	for _, rt := range rep.Roots {
		e := rt.Entry
		it := jsonItem{Where: &jsonWhere{e.File, e.Line}, Msg: fmt.Sprintf("構文エラーの根（%s）: %s", e.Label, e.Msg), Got: 1 + rt.Chain}
		it.Metric = "chain"
		if rt.Hint != "" {
			it.Fix = &jsonFix{rt.Hint}
		}
		add(it)
	}
	switch {
	case rep.DepsUnreadable:
		add(jsonItem{Metric: "errors", Got: sumMods(rep.UseMissing), Scope: "spec", Msg: rep.depsLine(),
			Fix: &jsonFix{"flix.toml の依存・use の先を確かめる"}})
	default:
		for _, m := range rep.UseMissing {
			hint := fmt.Sprintf("use fge::{%s} を mod の頭に。bin/fge engine-uses で足せる", m.Mod)
			if rep.EngineRepo {
				hint = "mod の use・パッケージの置き場を確かめる"
			}
			add(jsonItem{Metric: "errors", Got: m.Count, Scope: "spec", Msg: "use 漏れの疑い: " + m.Mod, Fix: &jsonFix{hint}})
		}
	}
	for _, b := range rep.Bodies {
		e := b.Entry
		it := jsonItem{Where: &jsonWhere{e.File, e.Line}, Metric: "errors", Got: b.Same, Msg: fmt.Sprintf("%s: %s", e.Label, e.Msg)}
		if b.Hint != "" {
			it.Fix = &jsonFix{b.Hint}
		}
		add(it)
	}
	for _, t := range rep.Tips {
		add(jsonItem{Scope: "spec", Msg: "処方箋 [" + t.Key + "]", Fix: &jsonFix{t.Text}})
	}
	b, _ := json.Marshal(items)
	return string(b)
}

func sumMods(ms []ModCount) int {
	n := 0
	for _, m := range ms {
		n += m.Count
	}
	return n
}
