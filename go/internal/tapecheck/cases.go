package tapecheck

// Case は tape の頁を 1 つ開いて確かめる 1 行。Go の手続きは持たない（持てない物は表に入れない）。
// どの行にも芯（core.go の runner.run）が付く: 始まりの状態・window.__errs が配列で空・init の行はその行だけ新しい頁。
type Case struct {
	Name    string
	Fixture string // fixtures.go の名前（sample・fork・forkSolo・built:…・twoTapes・views・viewsNoRange）
	Page    string // sample の origin（tape・other・mock）。ほかの fixture は空
	URL     string // origin からの path（# 付き可）
	View    view
	Open    string // openLoad（既定）| openPlain
	Init    string // 頁のどの script より先に流す script。ある行はその行だけ新しい頁で開く
	Steps   []Step
	Expect  Expect
	// Was は今の go のテスト（internal/tape の _test.go）の名前。対応表の元。
	Was string
}

// Step は頁での 1 手。Eval は式を流し、Wait は式が true になるまで待ち、Reload は頁を開き直す
// （localStorage を仕込んだ後の行用。仕込みは頁を開いた後の Steps で行い、芯の始まりの状態の確かめと食い違わない）。
type Step struct {
	Eval, Wait string
	Reload     bool
}

// Expect は最後に評価する式 Expr の値への期待。
// Op は eq（JSON が等しい）| has（含む）| suffix | between（Want は [lo, hi]）| true（Expr が true になるまで待つ）。
type Expect struct {
	Expr string
	Op   string
	Want any
}

// plain は行を openPlain で開く（group の元のテストは loadPlain で開いていた）。
func plain(c Case) Case {
	c.Open = openPlain
	return c
}

const chapterRows = `(() => { openChapters(false); return [...$("chapBody").children].map(n => n.classList.contains("fpt") ? "◇" : n.classList.contains("chap") ? n.querySelector(".nm").textContent : "").filter(Boolean).join(","); })()`

const seeked = `!video.seeking && video.readyState >= 2`

// settle は頁を開いた時のシーク（#t=）が済んだ後、頁が 2 コマ描くのを待つ。
var settle = []Step{{Wait: seeked}, {Eval: nextFrame}}

const manyRoutes = `TAPE.choices[0].options = ["灯をともす", "眠る", "海を見る", "歌う", "帰る"];`

// Cases は表。group_test.go の本物の Chrome のテスト 27 本と、頁の fnv1a の 1 行。
var Cases = []Case{
	plain(Case{Name: "このテープに映らないノードの箱は、隣の頁の秒へ移る", Fixture: fixFork, URL: "/light/", View: phone,
		Steps:  []Step{{Eval: `(() => { openChapters(true); $("gwrap").querySelector('.gbox[data-node="Sleep"]').dispatchEvent(new MouseEvent("click", { bubbles: true })); $("nodePanel").querySelector('.gact[data-href]').click(); return true; })()`}},
		Expect: Expect{Expr: `location.pathname.startsWith("/dark/") && location.hash === "#t=4"`, Op: "true"},
		Was:    "TestGraphNodeOnOtherRouteMovesToTheOtherPage"}),
	plain(Case{Name: "隣のテープに映る 2 つ先のノードは、その頁の秒へ移るボタン", Fixture: fixFork, URL: "/light/", View: phone,
		Expect: Expect{Op: "suffix", Want: "dark/index.html#t=5", Expr: `(() => { const r = TAPE.branches[0].routes[1]; r.starts.Far = 5; GRAPH.detail.Far = { rows: [], incoming: [], out: [], file: TAPE.yarn, head_text: "遠く" };
	  GRAPH.v.nodes.push({ id: "Far", head: "遠く", x: 0, y: 0, sub: "" }); openChapters(true); pickNode("Far"); return $("nodePanel").querySelector(".gact[data-href]").dataset.href; })()`},
		Was: "TestGraphNodeTwoStepsAheadOnOtherRoute"}),
	plain(Case{Name: "playUrl の無いテープは「ここから遊ぶ」を出さない", Fixture: fixFork, URL: "/light/", View: phone,
		Expect: Expect{Expr: `(() => { TAPE.playUrl = ""; openChapters(true); pickNode("Tower"); return $("nodePanel").querySelectorAll("a.gact").length; })()`, Op: "eq", Want: 0},
		Was:    "TestGraphHidesPlayWithoutPlayUrl"}),
	plain(Case{Name: "#t=3.2 で開くと 3.2 秒から", Fixture: fixFork, URL: "/dark/index.html#t=3.2", View: phone,
		Steps:  settle,
		Expect: Expect{Expr: `video.currentTime`, Op: "between", Want: []any{3.15, 3.25}},
		Was:    "TestHashTimeSeeksWhenOpened"}),
	plain(Case{Name: "#t が無ければ 0 秒から", Fixture: fixFork, URL: "/dark/index.html", View: phone,
		Steps:  settle,
		Expect: Expect{Expr: `video.currentTime`, Op: "eq", Want: 0},
		Was:    "TestNoHashStartsAtZero"}),
	plain(Case{Name: "#t=0 は 0 秒から", Fixture: fixFork, URL: "/dark/index.html#t=0", View: phone,
		Steps:  settle,
		Expect: Expect{Expr: `video.currentTime`, Op: "eq", Want: 0},
		Was:    "TestHashTimeZeroStartsAtZero"}),
	plain(Case{Name: "このテープに映るノードの「この場面へ」はその最初の行の秒へ送る", Fixture: fixFork, URL: "/light/", View: phone,
		Expect: Expect{Expr: `(() => { seek(0.5); openChapters(true); pickNode("Tower"); $("nodePanel").querySelector('.gact[data-go]').click(); return location.pathname === "/light/" && viewMode === "video" ? video.currentTime : -1; })()`, Op: "between", Want: []any{4.0, 4.1}},
		Was:    "TestGraphNodeOnThisTapeSeeksToItsFirstLine"}),
	plain(Case{Name: "箱の行の列のうち、このテープに映る行を押すとその行の秒へ送る", Fixture: fixFork, URL: "/light/", View: phone,
		Expect: Expect{Expr: `(() => { openChapters(true); pickNode("Shore"); $("nodePanel").querySelector('.grows li.here[data-ln="4"]').click(); return video.currentTime; })()`, Op: "between", Want: []any{2.0, 2.1}},
		Was:    "TestGraphRowOnThisTapeSeeksToTheLine"}),
	plain(Case{Name: "最初のノードの行の「ここから遊ぶ」はそのノードで talk= を作る", Fixture: fixFork, URL: "/light/", View: phone,
		Expect: Expect{Expr: `playLink(2.5).href`, Op: "has", Want: "?talk=Shore&line=4&"},
		Was:    "TestPlayLinkUsesTheNodeOfTheFirstNode"}),
	plain(Case{Name: "ジャンプの先のノードの行は先のノードで talk= を作る", Fixture: fixFork, URL: "/light/", View: phone,
		Expect: Expect{Expr: `playLink(4.5).href`, Op: "has", Want: "?talk=Tower&line=13&"},
		Was:    "TestPlayLinkUsesTheNodeAfterTheJump"}),
	plain(Case{Name: "シナリオの行への注釈の node はその行のノード", Fixture: fixFork, URL: "/light/", View: phone,
		Expect: Expect{Expr: `scriptRef(13).node`, Op: "eq", Want: "Tower"},
		Was:    "TestScriptRefUsesTheNodeOfTheLine"}),
	plain(Case{Name: "「このコマ」のノードの欄は今の行のノード", Fixture: fixFork, URL: "/light/", View: phone,
		Expect: Expect{Expr: `(() => { seek(4.5); openInfo(); return $("infoBody").textContent; })()`, Op: "has", Want: "ノードTower"},
		Was:    "TestInfoSheetShowsTheNodeOfTheLine"}),
	plain(Case{Name: "書き出しは script.node と script.line で始める書き方", Fixture: fixFork, URL: "/light/", View: phone,
		Expect: Expect{Expr: `buildPrompt()`, Op: "has", Want: "start talk node=<script.node> line=<script.line>"},
		Was:    "TestExportTellsToStartFromTheScriptNode"}),
	plain(Case{Name: "分岐のマーカーがタイムラインに 1 つ出る", Fixture: fixFork, URL: "/light/", View: phone,
		Expect: Expect{Expr: `$("forks").children.length`, Op: "eq", Want: 1},
		Was:    "TestForkMarkerIsShownOnTheTimeline"}),
	plain(Case{Name: "分岐のマーカーから開くと、その選択肢のあるノードの箱を選ぶ", Fixture: fixFork, URL: "/light/", View: phone,
		Expect: Expect{Expr: `(() => { openChapters(true, 0); return $("gwrap").querySelector(".gbox.pick").dataset.node; })()`, Op: "eq", Want: "Shore"},
		Was:    "TestForkMarkerPicksTheNodeOfTheBranch"}),
	plain(Case{Name: "撮った分岐には「例」の文言が出ない", Fixture: fixFork, URL: "/light/", View: phone,
		Expect: Expect{Expr: `(() => { openChapters(true); return !$("chapBody").textContent.includes("例"); })()`, Op: "true"},
		Was:    "TestForkCardHasNoExampleLabel"}),
	plain(Case{Name: "箱の「ここから遊ぶ」はそのノードで talk= を作る", Fixture: fixFork, URL: "/light/", View: phone,
		Expect: Expect{Expr: `(() => { openChapters(true); pickNode("Sleep"); return $("nodePanel").querySelector("a.gact").href; })()`, Op: "suffix", Want: "?talk=Sleep"},
		Was:    "TestGraphPlayLinkStartsAtTheNode"}),
	plain(Case{Name: "グラフはシナリオの全部のノードを箱にする", Fixture: fixFork, URL: "/light/", View: phone,
		Expect: Expect{Expr: `(() => { openChapters(true); return [...$("gwrap").querySelectorAll(".gbox")].map(n => n.dataset.node).join(","); })()`, Op: "eq", Want: "Shore,Tower,Sleep"},
		Was:    "TestGraphKeepsAllNodesOfTheScript"}),
	plain(Case{Name: "分岐の点は浜辺の後・灯台の前に挟まる", Fixture: fixFork, URL: "/light/", View: phone,
		Expect: Expect{Expr: chapterRows, Op: "eq", Want: "はじまり,浜辺,◇,灯台"},
		Was:    "TestChaptersPutTheForkBetweenItsScenes"}),
	plain(Case{Name: "見出しの「分岐 N」は挟んだ分岐の点の数と同じ", Fixture: fixFork, URL: "/light/", View: phone,
		Expect: Expect{Expr: `(() => { openChapters(false); return $("chapBody").querySelector(".ctxline").textContent.includes("分岐 " + $("chapBody").querySelectorAll(".fpt").length); })()`, Op: "true"},
		Was:    "TestChapterHeadCountsTheForkRows"}),
	plain(Case{Name: "隣のテープで撮った道は、そのテープの分岐の秒へ移るリンク", Fixture: fixFork, URL: "/light/", View: phone,
		Expect: Expect{Expr: `(() => { openChapters(false); return $("chapBody").querySelector(".route.link").href; })()`, Op: "suffix", Want: "/dark/index.html#t=3.2"},
		Was:    "TestChapterForkLinksTheOtherTape"}),
	plain(Case{Name: "チャプターの隣のテープへのリンクは PC の画面のまま移る", Fixture: fixFork, URL: "/light/", View: phone,
		Steps:  []Step{{Eval: `(() => { tapeView = "pc"; openChapters(false); $("chapBody").querySelector(".route.link").click(); return true; })()`}},
		Expect: Expect{Expr: `location.pathname.startsWith("/dark/") && location.search === "?view=pc" && location.hash === "#t=3.2"`, Op: "true"},
		Was:    "TestChapterForkLinkCarriesThePCView"}),

	plain(Case{Name: "1 本のテープの選択肢は、選んだ道と撮っていない道を分けて分岐の点にする", Fixture: fixForkSolo, URL: "/solo/", View: phone,
		Expect: Expect{Op: "eq", Want: "here:灯をともす,none:眠る", Expr: `(() => { openChapters(false); return [...$("chapBody").querySelectorAll(".fpt .route")].map(n => n.className.replace("route ", "") + ":" + n.querySelector(".lb").textContent).join(","); })()`},
		Was:    "TestSingleTapeShowsItsChoiceAsAFork"}),
	plain(Case{Name: "撮っていない道が多い分岐は畳んで数だけ出す", Fixture: fixForkSolo, URL: "/solo/", View: phone,
		Expect: Expect{Expr: `(() => { ` + manyRoutes + ` openChapters(false); return $("chapBody").querySelector("details summary .lb").textContent; })()`, Op: "eq", Want: "ほか 4 本"},
		Was:    "TestManyRoutesNotFilmedAreFolded"}),
	plain(Case{Name: "1 本のテープの選択肢もタイムラインに分岐の印を出す", Fixture: fixForkSolo, URL: "/solo/", View: phone,
		Expect: Expect{Expr: `$("forks").children.length`, Op: "eq", Want: 1},
		Was:    "TestTimelineMarksTheChoiceOfASingleTape"}),
	plain(Case{Name: "シーンの頭と同じ秒の分岐の点は、そのシーンの下に並ぶ", Fixture: fixForkSolo, URL: "/solo/", View: phone,
		Expect: Expect{Expr: `(() => { TAPE.scenes[2].t = 3.2; return ` + chapterRows + `; })()`, Op: "eq", Want: "はじまり,浜辺,灯台,◇"},
		Was:    "TestForkAtTheHeadOfASceneGoesUnderThatScene"}),
	plain(Case{Name: "開いた「ほか N 本」は描き直しても開いたまま", Fixture: fixForkSolo, URL: "/solo/", View: phone,
		Expect: Expect{Expr: `(async () => { ` + manyRoutes + ` openChapters(false);
	  $("chapBody").querySelector("details").open = true; await new Promise(r => setTimeout(r, 50)); renderChapters($("chapBody"), "fork");
	  return $("chapBody").querySelector("details").open; })()`, Op: "eq", Want: true},
		Was: "TestOpenedFoldStaysOpenAfterRedraw"}),

	plain(Case{Name: "頁の fnv1a は Go の FNV-1a と同じ 8 桁（tablet）", Fixture: fixFork, URL: "/light/", View: tablet,
		Expect: Expect{Expr: `fnv1a("今夜は風が強い。／船は来るだろうか")`, Op: "eq", Want: "db27e017"},
		Was:    "TestPageMatchesMockOnPhone の fnvPairs"}),
}

// UISuites は keys_test.go の uiCase の表を置き場で包んだ物。表は段 3 で keys_test から移す。
// 今は芯・fixture・uiCase の守りを通す最小（scrollEnd の 2 つの頁・init の行・built の fixture）だけ。
var UISuites = []uiSuite{
	{Name: "scrollEnd/tape", Fixture: fixSample, Page: pageTape, Cases: scrollEndCases()},
	{Name: "scrollEnd/other", Fixture: fixSample, Page: pageOther, Cases: scrollEndCases()},
	{Name: "keyboard", Fixture: fixSample, Page: pageTape, Cases: keyboardCases},
	{Name: "landscape", Fixture: builtPrefix + "other:6.2:960x540", Cases: landscapeCases},
}
