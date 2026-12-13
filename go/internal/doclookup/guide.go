package doclookup

import (
	"fmt"
	"io"
	"path/filepath"
	"slices"
	"strconv"
	"strings"

	"github.com/ababup1192/flix_game_engine/go/internal/agentdocs"
	"github.com/ababup1192/flix_game_engine/go/internal/scopes"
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
	// legacy は古い口（Mod または Mod.名前）→ 新しい口の案内（scopes.json の legacy。無ければ空）。
	legacy map[string]string
	// 名前の表（api・src は最初から・標準ライブラリは要る時に足す）と、標準ライブラリを読む jar・Flix の版。
	names      *NameTable
	flix       string
	jarPath    string
	stdlibDone bool
	stdlibOK   bool
	// engine は engine の根。apiMods は api-digest の Mod 名 → 節のファイル（要る時に 1 回だけ読む）。
	engine  string
	apiMods map[string]string
}

func (s *searcher) digestMods() map[string]string {
	if s.apiMods == nil {
		s.apiMods = DigestMods(s.engine)
	}
	return s.apiMods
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
	s := &searcher{legacy: loadLegacy(engine), rules: r, index: BuildIndex(items, r), doc: doc, shipped: shipped, names: names, flix: flixVersion(engine, r), engine: engine}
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
	hits := s.sinkLegacy(s.index.Search(BuildQuery(q, s.rules), 0))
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

func (opt GuideOptions) visibleHits(hits []Hit) []Hit {
	if opt.All {
		return hits
	}
	return slices.DeleteFunc(hits, func(h Hit) bool {
		return h.Item.Kind == KindAPI && renderingAPI(h.Item.Mod, h.Item.Name)
	})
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
	hits := opt.visibleHits(s.search(q, opt.Kinds))
	if len(hits) == 0 {
		fmt.Fprintln(out, format(*m.None, map[string]string{"q": q, "items": strconv.Itoa(s.index.Len())}))
		fmt.Fprintln(out, *m.SeeAlso)
		writePluginHint(out, engine, q)
		return 0
	}
	s.writeHits(out, q, hits, opt)
	writePluginHint(out, engine, q)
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
	units := s.groupAPI(hits)
	lines, shown, shownHits := 0, 0, 0
	var sections, footText []string
	apiShown := map[string]bool{}
	for _, u := range units {
		if shown >= maxHits || lines+u.lines() > maxLines {
			break
		}
		if u.group != "" {
			fmt.Fprintln(out, clip(s.groupLine(u), r.MaxChars))
			lines++
			apiShown[u.group] = true
		} else {
			lines += s.showHit(out, u.hits[0], opt)
			if k := u.hits[0].Item.Kind; k == KindModule || k == KindGuide || k == KindDoc {
				footText = append(footText, u.hits[0].Item.Display)
			}
			if id := u.hits[0].Item.SectionID; id != "" && !contains(sections, id) {
				sections = append(sections, id)
			}
		}
		shownHits += len(u.hits)
		shown++
	}
	if rest := len(hits) - shownHits; rest > 0 {
		fmt.Fprintln(out, format(*m.More, map[string]string{"n": strconv.Itoa(rest)}))
	}
	if len(sections) > 0 {
		fmt.Fprintln(out, format(*m.SectionHint, map[string]string{"sections": strings.Join(sections, "・")}))
	}
	if f := apiFooter(*m.APIFooter, "guide", footText, s.digestMods(), apiShown); f != "" {
		fmt.Fprintln(out, f)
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

// hitUnit は出力の 1 単位（api は Mod ごとの group・それ以外は当たり 1 件）。
type hitUnit struct {
	group string // api の Mod 名（空なら当たり 1 件）
	hits  []Hit
}

func (u hitUnit) lines() int {
	if u.group != "" {
		return 1
	}
	n := len(strings.Split(u.hits[0].Item.Display, "\n"))
	if u.hits[0].Item.Skill != "" {
		n++
	}
	return n
}

// groupAPI は api の当たりを Mod ごとに 1 単位へまとめる（並びは Mod の最初の当たりの位置）。
// WhyNot: 宣言ごとに 2 行で出さない — 1 つの Mod の宣言が上位 8 件を埋め、別の Mod の当たりが見えなくなる。
func (s *searcher) groupAPI(hits []Hit) []hitUnit {
	var units []hitUnit
	idx := map[string]int{}
	for _, h := range hits {
		if h.Item.Kind != KindAPI || h.Item.Mod == "" {
			units = append(units, hitUnit{hits: []Hit{h}})
			continue
		}
		if i, ok := idx[h.Item.Mod]; ok {
			units[i].hits = append(units[i].hits, h)
			continue
		}
		idx[h.Item.Mod] = len(units)
		units = append(units, hitUnit{group: h.Item.Mod, hits: []Hit{h}})
	}
	return units
}

const groupNames = 3

// groupLine は Mod まとめの 1 行（当たった宣言の名前を先頭 3 つまで・古い口は印）。
func (s *searcher) groupLine(u hitUnit) string {
	m := s.rules.Messages
	var names []string
	seen := map[string]bool{}
	for _, h := range u.hits {
		n := h.Item.Name
		if n == "" || seen[n] {
			continue
		}
		seen[n] = true
		if len(names) < groupNames {
			if to, ok := s.legacy[u.group+"."+n]; ok {
				n += "（古い口 → " + to + "）"
			}
			names = append(names, n)
		}
	}
	list := strings.Join(names, "・")
	if len(seen) > groupNames {
		list += "・ほか"
	}
	mark := ""
	if to, ok := s.legacy[u.group]; ok {
		mark = format(*m.LegacyMark, map[string]string{"to": to})
	}
	return format(*m.APIGroup, map[string]string{"mod": u.group, "n": strconv.Itoa(len(u.hits)), "names": list, "legacy": mark})
}

// sinkLegacy は古い口の当たりの点に legacyFactor を掛けて並べ直す（隠さない）。
func (s *searcher) sinkLegacy(hits []Hit) []Hit {
	if len(s.legacy) == 0 || s.rules.LegacyFactor == 1 {
		return hits
	}
	for i := range hits {
		it := hits[i].Item
		if it.Kind != KindAPI {
			continue
		}
		_, whole := s.legacy[it.Mod]
		_, decl := s.legacy[it.Mod+"."+it.Name]
		if whole || decl {
			hits[i].Score *= s.rules.LegacyFactor
		}
	}
	s.index.sortHits(hits)
	return hits
}

// loadLegacy は engine の scopes.json の legacy を読む（無い・読めない engine では空）。
func loadLegacy(engine string) map[string]string {
	m, err := scopes.LoadEngine(engine)
	if err != nil {
		return nil
	}
	return m.Legacy
}
