package agentdocs

import (
	"fmt"
	"os"
	"path/filepath"
	"sort"
	"strings"
)

// GuideDir は早見表の節を 1 ファイル 1 節で置く所（AGENTS.core.md と同じフォルダの guide/）。
const GuideDir = "guide"

// TableHeading は早見表の見出し（この行より前が頭・後ろが早見表）。
const TableHeading = "## やりたいこと → 道具"

// CoreDoc は AGENTS.core.md を頭・早見表の前置き・節に分けた物。
type CoreDoc struct {
	Head     string // 早見表の見出しより前（.flix の名前を探す表・判断の向き）
	Intro    string // 早見表の見出しから最初の節の前まで
	Sections []CoreSection
	// Split は節が guide/ の 1 ファイル 1 節に分かれた engine か（無ければ全部の節が AGENTS.core.md の中にある古い形）。
	Split bool
}

// CoreSection は早見表の節 1 つ（Body は `### ` の見出しの行から次の見出しの前まで）。
type CoreSection struct {
	Section
	Body string
	Rows []string // 表の本文の行（`| やりたいこと |` の頭と `|---` を除く）
	// RowLines は Rows の各行の、File の中の行番号（1 から）。
	RowLines []int
	// File は節を読んだファイルの agents-pack からの相対（AGENTS.core.md か guide/<id>.md）。
	File string
	// Summary と Keywords は guide/ のファイルの頭の `summary:`・`keywords:` の行（目次の 1 行に使う）。
	Summary  string
	Keywords string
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
			cur = &CoreSection{Section: s, File: CoreFile}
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
		if isTableRow(l) {
			cur.Rows = append(cur.Rows, l)
			cur.RowLines = append(cur.RowLines, i+1)
		}
	}
	flush()
	doc.Intro = strings.TrimRight(strings.Join(intro, "\n"), "\n")
	return doc, nil
}

// CoreFile は核のファイルの名前（agents-pack の直下）。
const CoreFile = "AGENTS.core.md"

// HeadRows は頭（早見表より前）の表の本文の行と箇条書きの行、と各々の行番号（AGENTS.core.md の中・1 から）。
// 表の頭の行（直後が `|---` の行）と区切りの行は除く。
func (d CoreDoc) HeadRows() (rows []string, lines []int) {
	ls := strings.Split(d.Head, "\n")
	for i, l := range ls {
		switch {
		case strings.HasPrefix(l, "|---"):
		case strings.HasPrefix(l, "|") && i+1 < len(ls) && strings.HasPrefix(ls[i+1], "|---"):
		case strings.HasPrefix(l, "|"), strings.HasPrefix(l, "- "):
			rows = append(rows, l)
			lines = append(lines, i+1)
		}
	}
	return rows, lines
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

// isTableRow は早見表の本文の行（見出しの行と区切りの行は除く）。
func isTableRow(l string) bool {
	return strings.HasPrefix(l, "|") && !strings.HasPrefix(l, "| やりたいこと |") && !strings.HasPrefix(l, "|---")
}

// GuideNotePrefix は guide/<id>.md の頭に置く案内の行の始まり（`> この節は bin/fge guide … で引く`）。
const GuideNotePrefix = "> "

// ParseGuideSection は guide/<id>.md の 1 ファイルを節 1 つにする。
// 形は `### <見出し>` の行 → 省略できる `summary:`・`keywords:`・`> ` の案内の行 → 空行 → 表。見出しは決まった一覧（Sections）にある物だけ。
//
// WhyNot: summary・keywords を本文（Body）に入れない。Body は guide <節> がそのまま出す物で、
// 目次（AGENTS.md）の 1 行に使う字を毎回の出力へ混ぜないため。
func ParseGuideSection(text, name string) (CoreSection, error) {
	lines := strings.Split(strings.TrimRight(text, "\n"), "\n")
	if len(lines) == 0 {
		return CoreSection{}, fmt.Errorf("%s が空です", name)
	}
	h, ok := strings.CutPrefix(lines[0], "### ")
	if !ok {
		return CoreSection{}, fmt.Errorf("%s の 1 行目は `### <見出し>` にしてください: %q", name, lines[0])
	}
	var sec *Section
	for i := range Sections {
		if Sections[i].Heading == h {
			sec = &Sections[i]
		}
	}
	if sec == nil {
		return CoreSection{}, fmt.Errorf("%s の見出し %q は決まった一覧（agentdocs.Sections）にありません", name, h)
	}
	if want := sec.ID + ".md"; want != name {
		return CoreSection{}, fmt.Errorf("%s の見出し %q は %s に置く節です", name, h, want)
	}
	cs := CoreSection{Section: *sec, File: GuideDir + "/" + name}
	body := []string{lines[0]}
	for i, l := range lines[1:] {
		switch {
		case strings.HasPrefix(l, "summary: "):
			cs.Summary = strings.TrimPrefix(l, "summary: ")
		case strings.HasPrefix(l, "keywords: "):
			cs.Keywords = strings.TrimPrefix(l, "keywords: ")
		case strings.HasPrefix(l, GuideNotePrefix):
			// 案内の行はファイルを直に開いた人にだけ見せる行。Body には入れない。
		default:
			body = append(body, l)
			if isTableRow(l) {
				cs.Rows = append(cs.Rows, l)
				cs.RowLines = append(cs.RowLines, i+2)
			}
		}
	}
	cs.Body = strings.TrimRight(strings.Join(body, "\n"), "\n")
	return cs, nil
}

// LoadCoreFile は AGENTS.core.md と、同じフォルダの guide/*.md を読んで 1 つの CoreDoc にする。
// guide/ が無ければ今までどおり AGENTS.core.md だけ（古い engine の形）。節は Sections の並びにそろえる。
//
// WhyNot: 読み手を両方の形に対応させるのは、全体の fge は新しくてもゲームの ENGINE は古い版を指すことがあり、
// その版の agents-pack には guide/ が無いため。同じ節が両方にあれば誤り（片方が古いまま残った）。
func LoadCoreFile(corePath string) (CoreDoc, error) {
	text, err := os.ReadFile(corePath)
	if err != nil {
		return CoreDoc{}, err
	}
	doc, err := ParseCore(string(text))
	if err != nil {
		return doc, err
	}
	dir := filepath.Join(filepath.Dir(corePath), GuideDir)
	entries, err := os.ReadDir(dir)
	if err != nil {
		return doc, nil
	}
	doc.Split = true
	have := map[string]bool{}
	for _, s := range doc.Sections {
		have[s.ID] = true
	}
	for _, e := range entries {
		if e.IsDir() || !strings.HasSuffix(e.Name(), ".md") {
			continue
		}
		b, err := os.ReadFile(filepath.Join(dir, e.Name()))
		if err != nil {
			return doc, err
		}
		sec, err := ParseGuideSection(string(b), e.Name())
		if err != nil {
			return doc, fmt.Errorf("agents-pack/%s/%v", GuideDir, err)
		}
		if have[sec.ID] {
			return doc, fmt.Errorf("agents-pack/%s/%s.md の節 %q が AGENTS.core.md にもあります", GuideDir, sec.ID, sec.Heading)
		}
		have[sec.ID] = true
		doc.Sections = append(doc.Sections, sec)
	}
	order := map[string]int{}
	for i, s := range Sections {
		order[s.ID] = i
	}
	sort.SliceStable(doc.Sections, func(i, j int) bool { return order[doc.Sections[i].ID] < order[doc.Sections[j].ID] })
	return doc, nil
}
