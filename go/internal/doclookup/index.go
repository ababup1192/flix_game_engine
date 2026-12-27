package doclookup

import (
	"fmt"
	"math"
	"path/filepath"
	"sort"
	"strings"
	"unicode"

	"github.com/ababup1192/flix_game_engine/go/internal/agentdocs"
	"github.com/ababup1192/flix_game_engine/go/internal/apidigest"
	"github.com/ababup1192/flix_game_engine/go/internal/stageengine"
)

// Item は索引の 1 件。
// WhyNot（Unit・Document の名前にしない）: Unit は Flix の型、Doc はこのリポジトリの JSON の Doc と取り違える。
type Item struct {
	Kind      Kind
	File      string // engine の根からの相対（/ 区切り）
	Line      int
	Text      string // 索引に入れる字
	Display   string // 出力に出す字（api だけ 2 行）
	SectionID string // guide の節の id（AGENTS.core.md の頭は "core"）
	Skill     string // skill の名前
	Boost     float64
	Order     int    // sources の並び順（同点の時）
	Mod, Name string // api の宣言の Mod と名前（api 以外は空）
}

// LoadItems は規約 r の sources を engine の根から読んで索引の件にする。
// shipped は stage-engine.json で絞ったか（false なら一覧が無い古い engine で、絞らずに読んだ）。
// names は loadNames が読んだ名前（src の件はここから作る）。
func LoadItems(engine string, r *Rules, names *NameTable) (items []Item, shipped bool, err error) {
	ship, shipErr := stageengine.LoadRules(engine)
	shipped = shipErr == nil
	for i, s := range r.Sources {
		if s.Boost == 0 {
			continue
		}
		if s.Kind == KindSrc && s.Walk != "" && s.Root == "game" {
			for _, n := range names.names {
				if n.Kind == KindSrc {
					items = append(items, srcItem(n, s.Boost, i))
				}
			}
			continue
		}
		if s.Glob == "" || s.Root != "engine" {
			return nil, shipped, fmt.Errorf("sources[%d]: kind %s・%s の読み手はまだありません（今読めるのは engine の glob と game の src の walk だけ）", i, s.Kind, firstNonEmpty(s.Walk, s.Jar, s.Root))
		}
		files, _ := filepath.Glob(filepath.Join(engine, filepath.FromSlash(s.Glob)))
		sort.Strings(files)
		for _, f := range files {
			rel, _ := filepath.Rel(engine, f)
			rel = filepath.ToSlash(rel)
			if s.ShippedOnly && shipped && !isShipped(ship, rel) {
				continue
			}
			got, err := readSource(s.Kind, f, rel)
			if err != nil {
				return nil, shipped, err
			}
			for _, it := range got {
				it.Kind, it.Boost, it.Order = s.Kind, s.Boost, i
				items = append(items, it)
			}
		}
	}
	return items, shipped, nil
}

func firstNonEmpty(xs ...string) string {
	for _, x := range xs {
		if x != "" {
			return x
		}
	}
	return ""
}

// isShipped は engine の根からの相対 rel が engine の zip に運ぶ物か（ファイルはそのパス・/* はその glob・フォルダは下の全部・@ は見ない）。
func isShipped(ship *stageengine.Rules, rel string) bool {
	for _, it := range ship.Items {
		src := it.Src
		switch {
		case strings.HasPrefix(src, "@"):
		case src == rel, strings.HasPrefix(rel, strings.TrimSuffix(src, "/")+"/"):
			return true
		case strings.Contains(src, "*"):
			if ok, _ := filepath.Match(src, rel); ok {
				return true
			}
		}
	}
	return false
}

func readSource(kind Kind, path, rel string) ([]Item, error) {
	switch kind {
	case KindGuide:
		return guideItems(path, rel)
	case KindModule:
		return moduleItems(path, rel), nil
	case KindAPI:
		return apiItems(path, rel), nil
	case KindDoc:
		return docItems(path, rel), nil
	case KindSkill:
		return skillItems(path, rel), nil
	}
	return nil, fmt.Errorf("kind %s の読み手はまだありません", kind)
}

func readFileLines(path string) []string {
	var out []string
	eachLine(path, func(_ int, line string) bool {
		out = append(out, line)
		return true
	})
	return out
}

// guideItems は AGENTS.core.md（と同じフォルダの guide/）の表の行と頭の行を 1 件ずつにする。
// WhyNot: 節の見出し・summary・keywords を 1 件にしない — dev と tune272 で上位 5 件が下がった（plans/docsearch-core.notes.md）。
func guideItems(path, rel string) ([]Item, error) {
	doc, err := agentdocs.LoadCoreFile(path)
	if err != nil {
		return nil, err
	}
	dir := strings.TrimSuffix(rel, filepath.Base(rel))
	var out []Item
	rows, lines := doc.HeadRows()
	for i, row := range rows {
		out = append(out, Item{File: rel, Line: lines[i], SectionID: "core", Text: row, Display: guideDisplay("core", row)})
	}
	for _, s := range doc.Sections {
		file := dir + s.File
		for i, row := range s.Rows {
			out = append(out, Item{File: file, Line: s.RowLines[i], SectionID: s.ID, Text: s.Heading + " " + row, Display: guideDisplay(s.ID, row)})
		}
	}
	return out, nil
}

// guideDisplay は表の行 `| a | b |` を `a → b`、箇条書き `- a` を `a` にする。
func guideDisplay(id, row string) string {
	text := strings.TrimPrefix(row, "- ")
	if strings.HasPrefix(row, "|") {
		var cells []string
		for _, c := range strings.Split(strings.Trim(row, "| "), " | ") {
			if c = strings.TrimSpace(c); c != "" {
				cells = append(cells, c)
			}
		}
		text = strings.ReplaceAll(strings.Join(cells, " → "), `\|`, "|")
	}
	return fmt.Sprintf("[guide:%s] %s", id, text)
}

func isTableSep(l string) bool { return strings.Trim(l, "|-: ") == "" }

// moduleItems は docs/modules/*.md の表と箇条書きの 1 行を 1 件ずつにする（字に見出しを前に足す）。
func moduleItems(path, rel string) []Item {
	var out []Item
	head := ""
	for i, l := range readFileLines(path) {
		t := strings.TrimSpace(l)
		if t == "" || isTableSep(t) {
			continue
		}
		if strings.HasPrefix(t, "#") {
			head = strings.TrimLeft(t, "# ")
			continue
		}
		shown, keep := moduleLine(rel, i+1, l)
		if !keep {
			continue
		}
		out = append(out, Item{File: rel, Line: i + 1, Text: head + " " + strings.TrimSuffix(filepath.Base(rel), ".md") + " " + t, Display: "[module] " + shown})
	}
	return out
}

// apiItems は api-digest の宣言 1 つ（説明の行と、続く字下げの行）を 1 件にする。
func apiItems(path, rel string) []Item {
	var out []Item
	for _, e := range apidigest.Entries(readFileLines(path)) {
		shown := "[api] " + e.Head
		if e.Doc != "" {
			shown += "  " + e.Doc
		}
		name, _ := identOf(strings.Trim(e.Decl, "`"))
		out = append(out, Item{Mod: e.Mod, Name: name, File: rel, Line: e.Line, Text: e.Head + " " + strings.Join(e.Parts, " "), Display: shown + "\n      " + e.Decl})
	}
	return out
}

// srcItem はゲームの src の宣言 1 つを 1 件にする（File はゲームの根からの相対）。
func srcItem(n Name, boost float64, order int) Item {
	shown := fmt.Sprintf("[src] %s:%d: %s", n.File, n.Line, n.Signature)
	return Item{Kind: KindSrc, File: n.File, Line: n.Line, Text: n.Mod + " " + n.Ident + " " + n.Signature + " " + n.Doc, Display: shown, Boost: boost, Order: order}
}

// docItems は docs の見出しと、直後の本文の 1 行を 1 件にする（コードの囲みの中の # は見出しにしない）。
func docItems(path, rel string) []Item {
	var out []Item
	lines := readFileLines(path)
	fence := false
	for i, l := range lines {
		if strings.HasPrefix(strings.TrimSpace(l), "```") {
			fence = !fence
			continue
		}
		if fence || !strings.HasPrefix(l, "#") {
			continue
		}
		h := strings.TrimLeft(l, "# ")
		body := ""
		for j := i + 1; j < len(lines) && j < i+6; j++ {
			b := strings.TrimSpace(lines[j])
			if b != "" && !strings.HasPrefix(b, "#") && !strings.HasPrefix(b, "```") && !isTableSep(b) {
				body = b
				break
			}
		}
		shown := fmt.Sprintf("[doc] %s:%d  %s", rel, i+1, strings.TrimSpace(l))
		if body != "" {
			shown += " — " + body
		}
		out = append(out, Item{File: rel, Line: i + 1, Text: h + " " + body, Display: shown})
	}
	return out
}

// skillItems は SKILL.md の頭の description を 1 件にする。
func skillItems(path, rel string) []Item {
	name, desc, line := "", "", 0
	for i, l := range readFileLines(path) {
		if i > 0 && l == "---" {
			break
		}
		if v, ok := strings.CutPrefix(l, "name: "); ok {
			name = strings.Trim(v, `"`)
		}
		if v, ok := strings.CutPrefix(l, "description: "); ok {
			desc, line = strings.Trim(v, `"`), i+1
		}
	}
	if name == "" || desc == "" {
		return nil
	}
	return []Item{{File: rel, Line: line, Skill: name, Text: name + " " + desc, Display: fmt.Sprintf("[skill] %s — %s", name, desc)}}
}

type posting struct {
	doc int32
	tf  int32
}

// Index は文字 2 つ組の BM25 の索引。
type Index struct {
	items []Item
	post  map[gramKey][]posting
	lens  []float64
	avg   float64
	lower []string // 1 文字の語を本文の部分一致で数えるため
	r     *Rules
}

// gramKey は 2 文字の組（1 文字の連なりは 1 文字）を 1 つの数にした物。
// WhyNot: 組を string にしない — 毎回の引きで索引を組み直すので、5 千件の組ごとの割り当てが時間の大半になる。
type gramKey uint64

const singleRune = 0xFFFFFFFF

// grams は英数と CJK の連なりごとに 2 文字の組へ分けて buf に足す。1 文字の連なりはそのまま 1 つ。
func grams(s string, buf []gramKey) []gramKey {
	var prev rune
	n := 0
	flush := func() {
		if n == 1 {
			buf = append(buf, gramKey(uint64(prev)<<32|singleRune))
		}
		n = 0
	}
	for _, r := range s {
		if !unicode.IsLetter(r) && !unicode.IsDigit(r) {
			flush()
			continue
		}
		r = unicode.ToLower(r)
		if n > 0 {
			buf = append(buf, gramKey(uint64(prev)<<32|uint64(uint32(r))))
		}
		prev = r
		n++
	}
	flush()
	return buf
}

// BuildIndex は件を索引にする。
func BuildIndex(items []Item, r *Rules) *Index {
	ix := &Index{items: items, post: map[gramKey][]posting{}, lens: make([]float64, len(items)), lower: make([]string, len(items)), r: r}
	var total float64
	tf := map[gramKey]int32{}
	var buf []gramKey
	for d, it := range items {
		ix.lower[d] = strings.ToLower(it.Text)
		buf = grams(it.Text, buf[:0])
		clear(tf)
		for _, x := range buf {
			tf[x]++
		}
		ix.lens[d] = float64(len(buf))
		total += float64(len(buf))
		for k, n := range tf {
			ix.post[k] = append(ix.post[k], posting{int32(d), n})
		}
	}
	if len(items) > 0 {
		ix.avg = total / float64(len(items))
	}
	return ix
}

// Len は索引の件数。
func (ix *Index) Len() int { return len(ix.items) }

// Hit は当たった 1 件。Coverage は問いそのものの語のうち、この件が含む（synonym で含むも数える）割合。
type Hit struct {
	Item     *Item
	Score    float64
	Coverage float64
}

// Search は問い q で引き、boost を掛けて並べた当たりを返す（limit が 0 以下なら全部）。
// 語ごとに、その語の 2 文字の組が全部そろう件だけを数える。1 文字の語は本文の部分一致で数える。
func (ix *Index) Search(q Query, limit int) []Hit {
	r := ix.r
	phrase := phraseOf(q)
	n := float64(len(ix.items))
	score := map[int32]float64{}
	covered := map[int32]map[int]bool{}
	mark := func(d int32, t Term) {
		if covered[d] == nil {
			covered[d] = map[int]bool{}
		}
		for _, c := range t.Covers {
			covered[d][c] = true
		}
	}
	for _, t := range q.Terms {
		if len([]rune(t.Text)) == 1 {
			lt := strings.ToLower(t.Text)
			for d, x := range ix.lower {
				if c := strings.Count(x, lt); c > 0 {
					score[int32(d)] += t.Weight * r.SingleRuneWeight * float64(c) / (1 + ix.lens[d]/ix.avg)
					mark(int32(d), t)
				}
			}
			continue
		}
		g := grams(t.Text, nil)
		if len(g) == 0 {
			continue
		}
		sum := map[int32]float64{}
		cnt := map[int32]int{}
		for _, x := range g {
			ps := ix.post[x]
			idf := math.Log(1 + (n-float64(len(ps))+0.5)/(float64(len(ps))+0.5))
			for _, p := range ps {
				tf := float64(p.tf)
				sum[p.doc] += idf * tf * (r.K1 + 1) / (tf + r.K1*(1-r.B+r.B*ix.lens[p.doc]/ix.avg))
				cnt[p.doc]++
			}
		}
		for d, s := range sum {
			if cnt[d] == len(g) {
				score[d] += t.Weight * s
				mark(d, t)
			}
		}
	}
	hits := make([]Hit, 0, len(score))
	for d, s := range score {
		cov := 1.0
		if q.Primary > 0 {
			cov = float64(len(covered[d])) / float64(q.Primary)
		}
		if phrase != "" && strings.Contains(ix.lower[d], phrase) {
			s, cov = s*phraseBoost, 1.0
		}
		hits = append(hits, Hit{Item: &ix.items[d], Score: s, Coverage: cov})
	}
	ix.sortHits(hits)
	// WhyNot: rerankDepth の外の件を残さない — boost を掛けない件が掛けた件より上に並んでしまう。
	if r.RerankDepth > 0 && r.RerankDepth < len(hits) {
		hits = hits[:r.RerankDepth]
	}
	for i := range hits {
		hits[i].Score *= hits[i].Item.Boost
	}
	ix.sortHits(hits)
	if limit > 0 && len(hits) > limit {
		hits = hits[:limit]
	}
	return hits
}

// phraseBoost は問いの言い回しがそのまま書いてある件に掛ける倍率。
const phraseBoost = 8.0

// phraseOf は言い回しごと探す字。語が 1 つだけの問いと 3 字以下の問いは空（語の点数と同じ事を 2 度数える）。
// WhyNot: 語に切った点数だけに任せない — 「画面の切り替え」は「画面」「切」「替」に分かれ、短い別の行が、同じ言い回しの長い行に勝つ。
func phraseOf(q Query) string {
	raw := strings.ToLower(strings.TrimSpace(q.Raw))
	if q.Primary < 2 || len([]rune(raw)) <= 3 {
		return ""
	}
	return raw
}

// sortHits は点の高い順・同点は sources の並び順 → ファイル → 行。
func (ix *Index) sortHits(hs []Hit) {
	sort.Slice(hs, func(i, j int) bool {
		a, b := hs[i], hs[j]
		switch {
		case a.Score != b.Score:
			return a.Score > b.Score
		case a.Item.Order != b.Item.Order:
			return a.Item.Order < b.Item.Order
		case a.Item.File != b.Item.File:
			return a.Item.File < b.Item.File
		}
		return a.Item.Line < b.Item.Line
	})
}
