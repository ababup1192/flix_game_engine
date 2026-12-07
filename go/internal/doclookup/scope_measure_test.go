package doclookup

// 計画 plans/scope-guide.md §5.1 の門の測り（claude -p なし・一時）。
// FGE_SCOPE_MEASURE=<出力ファイル> を付けた時だけ流れる（既定では飛ばす）。
// 前（今の guide）と、後（scope の絞り・legacy の沈め・Mod まとめ・全部）の出し方を同じ索引で真似て、
// ① 上位 8 件に入る範囲外の件数 ② 期待の語の順位 ③ 出力の行数 を数える。

import (
	"fmt"
	"os"
	"path/filepath"
	"regexp"
	"sort"
	"strings"
	"testing"

	"github.com/ababup1192/flix_game_engine/go/internal/scopes"
)

type measureQ struct {
	n       int
	setting string // P = core+2d-pixel・D = core+3d
	q       string
	expect  string // Mod・Mod.名前・末尾 * は Mod の頭
}

var measureQs = []measureQ{
	{1, "P", "sprite 描く", "PxSprite.draw"},
	{2, "P", "中心 四角 置く", "RawDraw.boxAt"},
	{3, "P", "傾ける 1周", "Render.turned"},
	{4, "P", "効果音 時計 時刻表", "Timeline.soundsOnClock"},
	{5, "P", "後がけ ブルーム 毎コマ", "App.withPostStackParams"},
	{6, "P", "light", "Render.lightAt"},
	{7, "P", "y ソート", "Depth.orderAt"},
	{8, "P", "手前 クリック 当たり", "SortingLayer.pickFrom"},
	{9, "P", "追いかける 壁", "Steering.chase"},
	{10, "P", "camera", "Camera"},
	{11, "P", "headless gif", "HeadlessRender.renderGifFull"},
	{12, "P", "ピクセル アニメ 歩き", "PxSprite"},
	{13, "D", "金属 つや", "Scene3d.withMetallicRoughness"},
	{14, "D", "後がけ 夕方 ブルーム", "PostStack"},
	{15, "D", "同じ形 大量 毎コマ", "MultiMesh3d.build"},
	{16, "D", "1 体 色 変える", "Scene3d.withTint"},
	{17, "D", "歩く 壁 止まる", "CharacterBody3d.moveAndSlide"},
	{18, "D", "効果音 時刻表", "Timeline.build"},
	{19, "D", "light", "Light*"},
	{20, "D", "camera", "Camera3d"},
}

var (
	apiModRe  = regexp.MustCompile(`^(\S+) — `)
	apiNameRe = regexp.MustCompile("pub\\s+(?:(?:opaque|lawful|sealed)\\s+)*(?:def|enum|type\\s+alias|type|trait|eff)\\s+([A-Za-z_][A-Za-z0-9_]*)")
	camelRe   = regexp.MustCompile(`[A-Z][A-Za-z0-9]*(?:\.[A-Z][A-Za-z0-9]*)*`)
)

// unit は出力の 1 単位（件 1 つ、または Mod まとめの 1 行）。
type unit struct {
	items []*Item
	lines int
	oor   bool
	mod   string
}

type measurer struct {
	s      *searcher
	tb     *scopes.Table
	m      *scopes.Manifest
	legacy map[string]bool
}

func itemMod(it *Item) (mod, name string) {
	if it.Kind != KindAPI {
		return "", ""
	}
	if m := apiModRe.FindStringSubmatch(it.Text); m != nil {
		mod = m[1]
	}
	if parts := strings.SplitN(it.Display, "\n", 2); len(parts) == 2 {
		if m := apiNameRe.FindStringSubmatch(parts[1]); m != nil {
			name = m[1]
		}
	}
	return mod, name
}

// outOfScope は件が開いている scope の外か（api は Mod.名前 の振り・module は行に出る Mod が全部範囲外の時）。
func (me *measurer) outOfScope(it *Item, open map[string]bool) bool {
	switch it.Kind {
	case KindAPI:
		mod, name := itemMod(it)
		a, ok := me.tb.Of(mod, name)
		return ok && !scopes.IsOpen(open, true, a)
	case KindModule:
		found, outside := 0, 0
		for _, tok := range camelRe.FindAllString(it.Text, -1) {
			top := strings.SplitN(tok, ".", 2)[0]
			if a, ok := me.tb.Of(top, ""); ok {
				found++
				if !scopes.IsOpen(open, true, a) {
					outside++
				}
			}
		}
		return found > 0 && found == outside
	}
	return false
}

func (me *measurer) isLegacy(it *Item) bool {
	mod, name := itemMod(it)
	return mod != "" && (me.legacy[mod] || me.legacy[mod+"."+name])
}

func matchesExpect(it *Item, expect string) bool {
	mod, name := itemMod(it)
	if mod == "" {
		return false
	}
	if p, ok := strings.CutSuffix(expect, "*"); ok {
		return strings.HasPrefix(mod, p)
	}
	if em, en, ok := strings.Cut(expect, "."); ok {
		return mod == em && name == en
	}
	return mod == expect
}

// shape は並んだ当たりを、計画の出し方（group なら api を Mod ごとに 1 行）で単位にし、上限（8 件・20 行）の中を切る。
func (me *measurer) shape(hits []Hit, group bool, open map[string]bool) (shown []unit, lines int, rest int) {
	r := me.s.rules
	var units []unit
	idx := map[string]int{}
	for i := range hits {
		it := hits[i].Item
		oor := open != nil && me.outOfScope(it, open)
		if group && it.Kind == KindAPI {
			mod, _ := itemMod(it)
			if j, ok := idx[mod]; ok {
				units[j].items = append(units[j].items, it)
				continue
			}
			idx[mod] = len(units)
			units = append(units, unit{items: []*Item{it}, lines: 1, oor: oor, mod: mod})
			continue
		}
		l := len(strings.Split(it.Display, "\n"))
		if it.Skill != "" {
			l++
		}
		units = append(units, unit{items: []*Item{it}, lines: l, oor: oor})
	}
	for _, u := range units {
		if len(shown) >= r.MaxHits || lines+u.lines > r.MaxLines {
			break
		}
		shown = append(shown, u)
		lines += u.lines
	}
	rest = len(units) - len(shown)
	if rest > 0 {
		lines++
	}
	return shown, lines, rest
}

func unitRank(shown []unit, expect string) int {
	for i, u := range shown {
		for _, it := range u.items {
			if matchesExpect(it, expect) {
				return i + 1
			}
		}
	}
	return 99
}

func countOOR(shown []unit) int {
	n := 0
	for _, u := range shown {
		if u.oor {
			n++
		}
	}
	return n
}

func (me *measurer) sinkLegacy(hits []Hit, ix *Index) []Hit {
	out := make([]Hit, len(hits))
	copy(out, hits)
	for i := range out {
		if me.isLegacy(out[i].Item) {
			out[i].Score *= 0.5
		}
	}
	ix.sortHits(out)
	return out
}

func (me *measurer) dropOutOfScope(hits []Hit, open map[string]bool) (kept []Hit, dropped int) {
	for _, h := range hits {
		if me.outOfScope(h.Item, open) {
			dropped++
			continue
		}
		kept = append(kept, h)
	}
	return kept, dropped
}

type variantRes struct {
	rank, lines, oor, units int
}

func TestMeasureScopeGate(t *testing.T) {
	outPath := os.Getenv("FGE_SCOPE_MEASURE")
	if outPath == "" {
		t.Skip("FGE_SCOPE_MEASURE=<出力ファイル> で流す一時の測り")
	}
	s, err := newSearcher(engineRoot, "", "")
	if err != nil {
		t.Fatal(err)
	}
	m, err := scopes.LoadEngine(engineRoot)
	if err != nil {
		t.Fatal(err)
	}
	entries, err := scopes.ReadDigest(engineRoot)
	if err != nil {
		t.Fatal(err)
	}
	me := &measurer{s: s, m: m, tb: m.BuildTable(entries), legacy: map[string]bool{}}
	for k := range m.Legacy {
		me.legacy[k] = true
	}
	opens := map[string]map[string]bool{}
	for set, tp := range map[string][]string{"P": {"2d-pixel"}, "D": {"3d"}} {
		open, restrict, err := m.Open(scopes.Topics{Topics: tp}, nil)
		if err != nil || !restrict {
			t.Fatal(err)
		}
		if os.Getenv("FGE_SCOPE_OPEN_TOOLS") != "" {
			open["tools"] = true // 後付けの what-if: tools を常に開く
		}
		opens[set] = open
	}
	var b strings.Builder
	for _, kinds := range [][]Kind{nil, {KindAPI}} {
		label := "全種類"
		if kinds != nil {
			label = "--kind api"
		}
		fmt.Fprintf(&b, "\n## %s\n\n| # | 設 | q | 当たり | 前 oor | 前 順位 | 前 行 | 絞り 順位 | 絞り 行 | legacy 順位 | まとめ 順位 | まとめ 行 | 全部 順位 | 全部 行 |\n|---|---|---|---|---|---|---|---|---|---|---|---|---|---|\n", label)
		var sumBefore, sumGroup, sumAll, sumScope int
		oorQs, n := 0, 0
		drop := map[string]int{}
		for _, mq := range measureQs {
			var sink strings.Builder
			if handled, _ := s.route(&sink, mq.q, GuideOptions{}); handled {
				fmt.Fprintf(&b, "| %d | %s | %s | route（名指し・絞らない） | | | | | | | | | | |\n", mq.n, mq.setting, mq.q)
				continue
			}
			if _, ok := s.section(mq.q); ok {
				fmt.Fprintf(&b, "| %d | %s | %s | 節 | | | | | | | | | | |\n", mq.n, mq.setting, mq.q)
				continue
			}
			open := opens[mq.setting]
			hits := s.search(mq.q, kinds)
			bShown, bLines, _ := me.shape(hits, false, open)
			before := variantRes{rank: unitRank(bShown, mq.expect), lines: bLines, oor: countOOR(bShown)}
			kept, dropN := me.dropOutOfScope(hits, open)
			sShown, sLines, _ := me.shape(kept, false, open)
			if dropN > 0 {
				sLines++ // 範囲外の 1 行
			}
			scope := variantRes{rank: unitRank(sShown, mq.expect), lines: sLines}
			lShown, _, _ := me.shape(me.sinkLegacy(hits, s.index), false, open)
			legacy := variantRes{rank: unitRank(lShown, mq.expect)}
			gShown, gLines, _ := me.shape(hits, true, open)
			group := variantRes{rank: unitRank(gShown, mq.expect), lines: gLines, oor: countOOR(gShown)}
			aKept, _ := me.dropOutOfScope(me.sinkLegacy(hits, s.index), open)
			aShown, aLines, _ := me.shape(aKept, true, open)
			if dropN > 0 {
				aLines++
			}
			all := variantRes{rank: unitRank(aShown, mq.expect), lines: aLines}
			n++
			if before.oor > 0 {
				oorQs++
			}
			sumBefore += before.lines
			sumGroup += group.lines
			sumAll += all.lines
			sumScope += scope.lines
			for name, v := range map[string]variantRes{"絞り": scope, "legacy": legacy, "まとめ": group, "全部": all} {
				if v.rank > before.rank {
					drop[name]++
				}
			}
			fmt.Fprintf(&b, "| %d | %s | %s | %d | %d | %s | %d | %s | %d | %s | %s | %d | %s | %d |\n", mq.n, mq.setting, mq.q, len(hits), before.oor,
				rk(before.rank), before.lines, rk(scope.rank), scope.lines, rk(legacy.rank), rk(group.rank), group.lines, rk(all.rank), all.lines)
		}
		names := make([]string, 0, len(drop))
		for k := range drop {
			names = append(names, k)
		}
		sort.Strings(names)
		fmt.Fprintf(&b, "\n数えた問い %d（route・節を除く）。上位 8 件に範囲外が入った問い: %d。行の合計 前 %d・絞り %d・まとめ %d・全部 %d。\n期待の順位が下がった問い:", n, oorQs, sumBefore, sumScope, sumGroup, sumAll)
		for _, k := range names {
			fmt.Fprintf(&b, " %s %d 本", k, drop[k])
		}
		if len(names) == 0 {
			b.WriteString(" 0 本（全部の出し方）")
		}
		b.WriteString("\n")
	}
	if err := os.WriteFile(filepath.Clean(outPath), []byte(b.String()), 0o644); err != nil {
		t.Fatal(err)
	}
}

func rk(r int) string {
	if r == 99 {
		return "圏外"
	}
	return fmt.Sprint(r)
}
