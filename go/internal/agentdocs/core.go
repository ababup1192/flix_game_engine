package agentdocs

import (
	"fmt"
	"strings"
)

// TableHeading は早見表の見出し（この行より前が頭・後ろが早見表）。
const TableHeading = "## やりたいこと → 道具"

// CoreDoc は AGENTS.core.md を頭・早見表の前置き・節に分けた物。
type CoreDoc struct {
	Head     string // 早見表の見出しより前（.flix の名前を探す表・判断の向き）
	Intro    string // 早見表の見出しから最初の節の前まで
	Sections []CoreSection
}

// CoreSection は早見表の節 1 つ（Body は `### ` の見出しの行から次の見出しの前まで）。
type CoreSection struct {
	Section
	Body string
	Rows []string // 表の本文の行（`| やりたいこと |` の頭と `|---` を除く）
}

// ParseCore は AGENTS.core.md を分ける。節の名前が Sections に無い・節の外に表の行がある・同じ節が 2 回あれば誤り。
func ParseCore(text string) (CoreDoc, error) {
	lines := strings.Split(strings.TrimRight(text, "\n"), "\n")
	var doc CoreDoc
	start := -1
	for i, l := range lines {
		if strings.HasPrefix(l, TableHeading) {
			start = i
			break
		}
	}
	// WhyNot: 早見表の無い core を誤りにしない — 全文を頭として載せれば前と同じ AGENTS.md になる（形の検査は sync-agents --check-manifest）。
	if start < 0 {
		doc.Head = strings.Join(lines, "\n")
		return doc, nil
	}
	doc.Head = strings.Join(lines[:start], "\n")
	byHeading := map[string]Section{}
	for _, s := range Sections {
		byHeading[s.Heading] = s
	}
	seen := map[string]bool{}
	var intro []string
	var cur *CoreSection
	var body []string
	flush := func() {
		if cur != nil {
			cur.Body = strings.TrimRight(strings.Join(body, "\n"), "\n")
			doc.Sections = append(doc.Sections, *cur)
		}
	}
	for i := start; i < len(lines); i++ {
		l := lines[i]
		if strings.HasPrefix(l, "## ") && i > start {
			return doc, fmt.Errorf("AGENTS.core.md の %d 行: 早見表の後ろに ## の見出しは置かない（節は ### で・頭に置く物は %q より前へ）", i+1, TableHeading)
		}
		if h, ok := strings.CutPrefix(l, "### "); ok {
			s, known := byHeading[h]
			if !known {
				return doc, fmt.Errorf("AGENTS.core.md の %d 行: 早見表の節 %q は決まった一覧（agentdocs.Sections）にありません", i+1, h)
			}
			if seen[s.ID] {
				return doc, fmt.Errorf("AGENTS.core.md の %d 行: 早見表の節 %q が 2 回あります", i+1, h)
			}
			seen[s.ID] = true
			flush()
			cur = &CoreSection{Section: s}
			body = []string{l}
			continue
		}
		if cur == nil {
			if strings.HasPrefix(l, "| ") && !strings.HasPrefix(l, "| やりたいこと |") {
				return doc, fmt.Errorf("AGENTS.core.md の %d 行: 早見表の行が節（### ）の外にあります", i+1)
			}
			intro = append(intro, l)
			continue
		}
		body = append(body, l)
		if strings.HasPrefix(l, "|") && !strings.HasPrefix(l, "| やりたいこと |") && !strings.HasPrefix(l, "|---") {
			cur.Rows = append(cur.Rows, l)
		}
	}
	flush()
	doc.Intro = strings.TrimRight(strings.Join(intro, "\n"), "\n")
	return doc, nil
}

// Find は id か見出しの字で節を引く。
func (d CoreDoc) Find(key string) (CoreSection, bool) {
	for _, s := range d.Sections {
		if s.ID == key || s.Heading == key {
			return s, true
		}
	}
	return CoreSection{}, false
}

// Table は選んだ節だけをつないだ早見表（前置きと節）。
func (d CoreDoc) Table(c Choice) string {
	parts := []string{d.Intro}
	for _, s := range d.Sections {
		if c.Includes(s.Section) {
			parts = append(parts, "", s.Body)
		}
	}
	return strings.Join(parts, "\n")
}

// Omitted は載せなかった節。
func (d CoreDoc) Omitted(c Choice) []CoreSection {
	var out []CoreSection
	for _, s := range d.Sections {
		if !c.Includes(s.Section) {
			out = append(out, s)
		}
	}
	return out
}
