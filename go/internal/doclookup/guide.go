package doclookup

import (
	"fmt"
	"io"
	"path/filepath"
	"strconv"
	"strings"

	"github.com/ababup1192/flix_game_engine/go/internal/agentdocs"
)

// GuideOptions は bin/fge guide の旗。
type GuideOptions struct {
	// Prefix は出すファイルの頭に付ける engine の前置き（engine の根で打てば空・ゲームでは "<engine>/"）。
	Prefix string
	// RulesFallback は engine の根に規約データが無い時に読む根（全体の fge の根）。
	RulesFallback string
	// All は件数の上限を外す（行の上限は maxLinesAll）。
	All bool
	// Kinds は種類で絞る（空なら全部）。
	Kinds []Kind
	// Game はゲームの根（src の宣言を引く。空なら引かない）。
	Game string
}

// searcher は 1 回の引きに要る物（規約・索引・節）。
type searcher struct {
	rules   *Rules
	index   *Index
	doc     agentdocs.CoreDoc
	shipped bool
	// 名前の表（api・src は最初から・標準ライブラリは要る時に足す）と、標準ライブラリを読む jar・Flix の版。
	names      *NameTable
	flix       string
	jarPath    string
	stdlibDone bool
	stdlibOK   bool
}

func newSearcher(engine, game, fallback string) (*searcher, error) {
	doc, err := agentdocs.LoadCoreFile(filepath.Join(engine, "agents-pack", agentdocs.CoreFile))
	if err != nil {
		return nil, fmt.Errorf("engine の agents-pack/AGENTS.core.md と guide/ が読めません: %v", err)
	}
	r, err := LoadRules(engine)
	if err != nil && fallback != "" {
		r, err = LoadRules(fallback)
	}
	if err != nil {
		return nil, err
	}
	names := loadNames(engine, game, r)
	items, shipped, err := LoadItems(engine, r, names)
	if err != nil {
		return nil, err
	}
	s := &searcher{rules: r, index: BuildIndex(items, r), doc: doc, shipped: shipped, names: names, flix: flixVersion(engine, r)}
	if src := s.stdlibSource(); src != nil {
		s.jarPath = filepath.Join(engine, filepath.FromSlash(src.Jar))
	}
	return s, nil
}

// section は q が節の id か見出しに完全一致すればその節。
func (s *searcher) section(q string) (agentdocs.CoreSection, bool) {
	if sec, ok := s.doc.Find(strings.ToLower(q)); ok {
		return sec, true
	}
	return s.doc.Find(q)
}

// search は語の問いを BM25 で引き、種類で絞った当たり（全部）を返す。
func (s *searcher) search(q string, kinds []Kind) []Hit {
	hits := s.index.Search(BuildQuery(q, s.rules), 0)
	if len(kinds) == 0 {
		return hits
	}
	var out []Hit
	for _, h := range hits {
		if containsKind(kinds, h.Item.Kind) {
			out = append(out, h)
		}
	}
	return out
}

func containsKind(ks []Kind, k Kind) bool {
	for _, x := range ks {
		if x == k {
			return true
		}
	}
	return false
}

// Guide は engine の早見表・モジュール・API・文書・スキルを引く。
// q が節の id か見出しならその節を丸ごと、それ以外は全部から当たりの強い順に出す。
func Guide(out io.Writer, engine, q string, opt GuideOptions) int {
	s, err := newSearcher(engine, opt.Game, opt.RulesFallback)
	if err != nil {
		fmt.Fprintf(out, "[guide] %v\n", err)
		return 1
	}
	q = strings.TrimSpace(q)
	m := s.rules.Messages
	if q == "" {
		fmt.Fprintln(out, *m.Usage)
		for _, sec := range s.doc.Sections {
			fmt.Fprintf(out, "  %-14s %s（%d 行）%s\n", sec.ID, sec.Heading, len(sec.Rows), summarySuffix(sec))
		}
		return 1
	}
	if sec, ok := s.section(q); ok {
		fmt.Fprintln(out, sec.Body)
		return 0
	}
	handled, q := s.route(out, q, opt)
	if handled {
		return 0
	}
	hits := s.search(q, opt.Kinds)
	if len(hits) == 0 {
		fmt.Fprintln(out, format(*m.None, map[string]string{"q": q, "items": strconv.Itoa(s.index.Len())}))
		fmt.Fprintln(out, *m.SeeAlso)
		return 0
	}
	s.writeHits(out, q, hits, opt)
	return 0
}

// writeHits は上位を上限の中で出す（1 件 1 行・api だけ 2 行・1 行は maxChars 字で切る）。
func (s *searcher) writeHits(out io.Writer, q string, hits []Hit, opt GuideOptions) {
	r, m := s.rules, s.rules.Messages
	if hits[0].Coverage < r.WeakCoverage {
		fmt.Fprintln(out, format(*m.Weak, map[string]string{"q": q}))
	}
	maxLines, maxHits := r.MaxLines, r.MaxHits
	if opt.All {
		maxLines, maxHits = r.MaxLinesAll, len(hits)
	}
	lines, shown := 0, 0
	var sections []string
	for _, h := range hits {
		if shown >= maxHits || lines+len(strings.Split(h.Item.Display, "\n")) > maxLines {
			break
		}
		lines += s.showHit(out, h, opt)
		if h.Item.SectionID != "" && !contains(sections, h.Item.SectionID) {
			sections = append(sections, h.Item.SectionID)
		}
		shown++
	}
	if rest := len(hits) - shown; rest > 0 {
		fmt.Fprintln(out, format(*m.More, map[string]string{"n": strconv.Itoa(rest)}))
	}
	if len(sections) > 0 {
		fmt.Fprintln(out, format(*m.SectionHint, map[string]string{"sections": strings.Join(sections, "・")}))
	}
	if !s.shipped {
		fmt.Fprintln(out, *m.NoShipList)
	}
}

// showHit は当たり 1 件を出し、出した行数を返す（api だけ 2 行・skill は使い方の行も）。
func (s *searcher) showHit(out io.Writer, h Hit, opt GuideOptions) int {
	r := s.rules
	disp := strings.Split(h.Item.Display, "\n")
	for i, l := range disp {
		if i == 0 && opt.Prefix != "" && h.Item.Kind != KindGuide && h.Item.Kind != KindSrc {
			l = strings.Replace(l, h.Item.File, opt.Prefix+h.Item.File, 1)
		}
		fmt.Fprintln(out, clip(l, r.MaxChars))
	}
	if h.Item.Skill != "" {
		fmt.Fprintln(out, format(*r.Messages.SkillHint, map[string]string{"skill": h.Item.Skill}))
		return len(disp) + 1
	}
	return len(disp)
}

// clip は s を n 字（rune）までにし、切った時は … を付ける。
func clip(s string, n int) string {
	rs := []rune(s)
	if len(rs) <= n {
		return s
	}
	return string(rs[:n]) + "…"
}

func summarySuffix(s agentdocs.CoreSection) string {
	if s.Summary == "" {
		return ""
	}
	return " — " + s.Summary
}
