package doclookup

// 何を守るか: bin/fge guide が節の問いは節を丸ごと、語の問いは全部の種類から当たりの強い順に、
// 規約データ（docsearch.json）の上限と字で出すこと。

import (
	"os"
	"path/filepath"
	"strings"
	"testing"
)

// guideEngine は節・モジュール・API・文書・スキルを少しずつ持ち、本物の規約データを写した engine。
func guideEngine(t *testing.T) string {
	t.Helper()
	engine := t.TempDir()
	write(t, filepath.Join(engine, "agents-pack", "AGENTS.core.md"), "# core\n\n## 文書の引き方\n\n- 丸ごと読まない\n\n## やりたいこと → 道具\n\n"+
		"### 共通\n\n| やりたいこと | 使う道具 |\n|---|---|\n| 並べる | Sort |\n")
	write(t, filepath.Join(engine, "agents-pack", "guide", "3d.md"), "### 3D\nsummary: 3D の光と影\n\n| やりたいこと | 使う道具 |\n|---|---|\n| 3D の光 | Scene3d.light |\n| 3D の霧 | Scene3d.fog |\n")
	write(t, filepath.Join(engine, "agents-pack", "skills", "pixel-art", "SKILL.md"), "---\nname: pixel-art\ndescription: \"ドット絵を描くときに読む\"\n---\n")
	write(t, filepath.Join(engine, "docs", "modules", "render.md"), "# 描画\n\n| やりたいこと | モジュール |\n|---|---|\n| 絵を傾ける | Render（turned） |\n")
	write(t, filepath.Join(engine, "docs", "api-digest", "engine_world.md"), "# API\n\n## Render — `engine_world/src/Render.flix`\n- 全テクスチャのスプライト。\n  `pub def sprite(texture: String, zIndex: Int32): Item`\n")
	write(t, filepath.Join(engine, "docs", "performance.md"), "# 重さ\n\n## 霧の値段\n\n霧は画面全体に掛かる。\n")
	write(t, filepath.Join(engine, "docs", "engine-dev.md"), "# engine を直す人へ\n\n## 霧の実装\n\n内部の話。\n")
	write(t, filepath.Join(engine, "bin", "lint-rules", "stage-engine.json"), `{"items": [{"src": "docs/performance.md", "dest": "docs/performance.md"}]}`)
	for _, p := range []string{RulesPath, SynonymsPath} {
		b, err := os.ReadFile(filepath.Join(engineRoot, p))
		if err != nil {
			t.Fatal(err)
		}
		write(t, filepath.Join(engine, p), string(b))
	}
	return engine
}

func guide(t *testing.T, engine, q string, opt GuideOptions) (string, int) {
	t.Helper()
	var b strings.Builder
	code := Guide(&b, engine, q, opt)
	return b.String(), code
}

func TestGuideSectionPrintsWholeSection(t *testing.T) {
	got, _ := guide(t, guideEngine(t), "3D", GuideOptions{})
	if !strings.HasPrefix(got, "### 3D\n") || !strings.Contains(got, "| 3D の霧 |") || strings.Contains(got, "summary:") {
		t.Errorf("節の本文を丸ごと出す:\n%s", got)
	}
}

func TestGuideWithoutWordListsSections(t *testing.T) {
	got, code := guide(t, guideEngine(t), "", GuideOptions{})
	if code != 1 || !strings.Contains(got, "3d") || !strings.Contains(got, "3D の光と影") {
		t.Errorf("code=%d\n%s", code, got)
	}
}

func TestGuideWordShowsGuideRowAsArrowFirst(t *testing.T) {
	got, _ := guide(t, guideEngine(t), "fog", GuideOptions{})
	if first := strings.SplitN(got, "\n", 2)[0]; first != "[guide:3d] 3D の霧 → Scene3d.fog" {
		t.Errorf("1 行目: %q\n%s", first, got)
	}
}

func TestGuideNamesTheSectionsOfGuideHits(t *testing.T) {
	got, _ := guide(t, guideEngine(t), "fog", GuideOptions{})
	if !strings.Contains(got, "当たった節: 3d") {
		t.Errorf("節ごとの引き方を出す:\n%s", got)
	}
}

func TestGuideFindsHeadBullets(t *testing.T) {
	got, _ := guide(t, guideEngine(t), "丸ごと", GuideOptions{})
	if !strings.Contains(got, "[guide:core] 丸ごと読まない") {
		t.Errorf("頭の箇条書きも引ける:\n%s", got)
	}
}

func TestGuideGroupsAPIHitsByMod(t *testing.T) {
	got, _ := guide(t, guideEngine(t), "スプライト", GuideOptions{})
	if !strings.Contains(got, "[api] Render（1 件）: sprite  → bin/fge api Render") {
		t.Errorf("api は Mod ごとに 1 行（件数・名前・引き口）:\n%s", got)
	}
}

func TestGuideShowsModuleWithFileAndLine(t *testing.T) {
	got, _ := guide(t, guideEngine(t), "傾ける", GuideOptions{})
	if !strings.Contains(got, "[module] docs/modules/render.md:5  絵を傾ける → Render（turned）") {
		t.Errorf("module はファイルと行つき:\n%s", got)
	}
}

func TestGuidePrefixesFilesFromAGame(t *testing.T) {
	got, _ := guide(t, guideEngine(t), "傾ける", GuideOptions{Prefix: "../engine/"})
	if !strings.Contains(got, "[module] ../engine/docs/modules/render.md:5") {
		t.Errorf("ゲームから引くと engine の前置きが付く:\n%s", got)
	}
}

func TestGuideSkillHitTellsHowToUseIt(t *testing.T) {
	got, _ := guide(t, guideEngine(t), "ドット絵", GuideOptions{})
	if !strings.Contains(got, "[skill] pixel-art — ドット絵を描くときに読む") || !strings.Contains(got, "/pixel-art") {
		t.Errorf("skill の当たりに使い方を添える:\n%s", got)
	}
}

func TestGuideIndexesOnlyShippedDocs(t *testing.T) {
	got, _ := guide(t, guideEngine(t), "霧", GuideOptions{})
	if !strings.Contains(got, "docs/performance.md") || strings.Contains(got, "engine-dev.md") {
		t.Errorf("engine の zip に運ばない docs は引かない:\n%s", got)
	}
}

func TestGuideSaysWhenItCouldNotFilterByShipList(t *testing.T) {
	engine := guideEngine(t)
	os.Remove(filepath.Join(engine, "bin", "lint-rules", "stage-engine.json"))
	got, _ := guide(t, engine, "霧", GuideOptions{})
	if !strings.Contains(got, "engine-dev.md") || !strings.Contains(got, "stage-engine.json が無い") {
		t.Errorf("一覧が無い engine では絞らず、その旨を出す:\n%s", got)
	}
}

func TestGuideKindFilter(t *testing.T) {
	got, _ := guide(t, guideEngine(t), "霧", GuideOptions{Kinds: []Kind{KindDoc}})
	if strings.Contains(got, "[guide:") || !strings.Contains(got, "[doc] docs/performance.md:3  ## 霧の値段 — 霧は画面全体に掛かる。") {
		t.Errorf("--kind doc は文書だけ:\n%s", got)
	}
}

func TestGuideNoHitPointsToOtherEntrances(t *testing.T) {
	got, _ := guide(t, guideEngine(t), "zzqx", GuideOptions{})
	if !strings.Contains(got, "'zzqx' に当たりなし") || !strings.Contains(got, "bin/fge refactor search") || !strings.Contains(got, "bin/fge api") {
		t.Errorf("当たりなしは別の引き口を出す:\n%s", got)
	}
}

func TestGuideWarnsWhenTopHitLacksSomeWords(t *testing.T) {
	got, _ := guide(t, guideEngine(t), "fog zzqx qqzz", GuideOptions{})
	if !strings.HasPrefix(got, "[guide] 'fog zzqx qqzz' の語の多くを含む行はありません") {
		t.Errorf("語の一部しか当たらない時は頭で言う:\n%s", got)
	}
}

func TestGuideCapsLinesAndCountsTheRest(t *testing.T) {
	engine := guideEngine(t)
	var rows strings.Builder
	for i := 0; i < 30; i++ {
		rows.WriteString("| 霧を足す | Fog |\n")
	}
	write(t, filepath.Join(engine, "docs", "modules", "fx.md"), "# 粒\n\n| やりたいこと | モジュール |\n|---|---|\n"+rows.String())
	got, _ := guide(t, engine, "霧", GuideOptions{})
	if n := strings.Count(got, "[module] ") + strings.Count(got, "[guide:"); n != 8 || !strings.Contains(got, "ほか 25 件（--all で広げる") {
		t.Errorf("上位 8 件まで（%d 件）で、残りの数を出す:\n%s", n, got)
	}
	all, _ := guide(t, engine, "霧", GuideOptions{All: true})
	if n := strings.Count(all, "[module] docs/modules/fx.md"); n != 30 {
		t.Errorf("--all は広げる（%d 件）", n)
	}
}

func TestGuideFallsBackToTheToolRules(t *testing.T) {
	engine := guideEngine(t)
	os.Remove(filepath.Join(engine, RulesPath))
	if got, code := guide(t, engine, "fog", GuideOptions{}); code != 1 || !strings.Contains(got, "規約ファイルを読めません") {
		t.Errorf("規約が無ければ止める: code=%d %s", code, got)
	}
	if got, _ := guide(t, engine, "fog", GuideOptions{RulesFallback: engineRoot}); !strings.Contains(got, "Scene3d.fog") {
		t.Errorf("engine に規約が無ければ全体の fge の根の物で引く:\n%s", got)
	}
}

func TestGuideRefusesASectionInBothPlaces(t *testing.T) {
	engine := guideEngine(t)
	write(t, filepath.Join(engine, "agents-pack", "AGENTS.core.md"), "# core\n\n## やりたいこと → 道具\n\n### 共通\n\n| a | b |\n\n### 3D\n\n| c | d |\n")
	if got, code := guide(t, engine, "3d", GuideOptions{}); code != 1 || !strings.Contains(got, "AGENTS.core.md にもあります") {
		t.Errorf("code=%d %s", code, got)
	}
}

func testRules(t *testing.T) *Rules {
	t.Helper()
	r, err := LoadRules(engineRoot)
	if err != nil {
		t.Fatal(err)
	}
	return r
}

func TestSplitWordsAtHiraganaAndScriptChange(t *testing.T) {
	got := strings.Join(splitWords("敵が多くてFPSが落ちるITEMS.caps.tsv", true, true), "|")
	if got != "敵|多|FPS|落|ITEMS.caps.tsv" {
		t.Errorf("got %s", got)
	}
}

func TestQueryWordsKeepHiraganaOnlyBlocks(t *testing.T) {
	for raw, want := range map[string]string{
		"ばね":        "ばね",
		"ばね カメラ":    "ばね|カメラ",
		"敵が多くて重い":   "敵|多|重",
		"カメラ を 動かす": "カメラ|動",
	} {
		if got := strings.Join(queryWords(raw, true), "|"); got != want {
			t.Errorf("%s: got %s want %s", raw, got, want)
		}
	}
}

func TestSplitWordsAtScriptChangeOnly(t *testing.T) {
	if got := strings.Join(splitWords("生成テクスチャ", false, true), "|"); got != "生成|テクスチャ" {
		t.Errorf("got %s", got)
	}
}

func TestQueryAddsSynonymsToShortQuestions(t *testing.T) {
	q := BuildQuery("引数", testRules(t))
	if !q.WithSynonyms || len(q.Terms) <= q.Primary {
		t.Errorf("短い問いには synonym を足す: %+v", q)
	}
}

func TestQuerySkipsSynonymsOverMaxWordsCountedByHiraganaSplit(t *testing.T) {
	r := testRules(t)
	r.SynonymCountBy, r.SynonymMaxWords = countByHiraganaSplit, 1
	// ひらがなで切ると「生成テクスチャ」「描く」の前の 2 語（字の種類の境では数えない）。
	if q := BuildQuery("生成テクスチャに描く", r); q.WithSynonyms {
		t.Errorf("2 語 > 1 なので足さない: %+v", q)
	}
	if q := BuildQuery("生成テクスチャ", r); !q.WithSynonyms {
		t.Errorf("1 語なので足す: %+v", q)
	}
}

func TestQuerySkipsSynonymsOverMaxWordsCountedByFullSplit(t *testing.T) {
	r := testRules(t)
	r.SynonymCountBy, r.SynonymMaxWords = countByFullSplit, 1
	if q := BuildQuery("生成テクスチャ", r); q.WithSynonyms {
		t.Errorf("字の種類の境まで切ると 2 語 > 1 なので足さない: %+v", q)
	}
}

func TestQueryLooksUpSynonymsWithOkurigana(t *testing.T) {
	q := BuildQuery("敵が多くて重い", testRules(t))
	var syn []string
	for _, term := range q.Terms[q.Primary:] {
		syn = append(syn, term.Text)
	}
	if !contains(syn, "heavy") {
		t.Errorf("「重」に「い」を足した「重い」の synonym を足す: %v", syn)
	}
}

func TestGuideDisplayUnescapesPipesInCells(t *testing.T) {
	if got := guideDisplay("3d", "| 並べる | `a \\|> b` |"); got != "[guide:3d] 並べる → `a |> b`" {
		t.Errorf("got %q", got)
	}
}

func TestTimingDiscoveryWithoutAPINames(t *testing.T) {
	for _, tc := range []struct{ query, api string }{
		{"攻撃モーション", "Timeline"}, {"被弾", "Timeline"}, {"同時再生", "Timeline"}, {"固定更新で音が抜ける", "Emit"}, {"ヒットストップ", "TimeScale"},
	} {
		got, _ := guide(t, engineRoot, tc.query, GuideOptions{})
		lines := strings.Split(got, "\n")
		if !strings.Contains(strings.Join(lines[:min(3, len(lines))], "\n"), tc.api) {
			t.Errorf("%s: %s", tc.query, lines[0])
		}
	}
}

func TestSearchPutsTheWrittenPhraseFirst(t *testing.T) {
	r := testRules(t)
	items := []Item{
		{Kind: KindModule, Display: "画面の矩形", Text: "画面の矩形", Boost: 1},
		{Kind: KindModule, Display: "解像度の切り替え", Text: "解像度の切り替え", Boost: 1},
		{Kind: KindModule, Display: "wanted", Text: "場面転換・画面遷移・画面の切り替え・シーン切り替え・暗転・フェード・ワイプ・覆う・晴らす", Boost: 1},
	}
	hits := BuildIndex(items, r).Search(BuildQuery("画面の切り替え", r), 0)
	if len(hits) == 0 || hits[0].Item.Display != "wanted" || hits[0].Coverage != 1 {
		t.Errorf("言い回しがそのまま書いてある行を先頭に出す: %+v", hits)
	}
}
