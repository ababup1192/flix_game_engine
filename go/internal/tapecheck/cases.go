package tapecheck

import (
	"encoding/json"
	"fmt"
	"hash/fnv"
	"net/url"
	"slices"
)

// Case は tape の頁を 1 つ開いて確かめる 1 行。Go の手続きは持たない（持てない物は表に入れない）。
// どの行にも芯（core.go の runner.run）が付く: 始まりの状態・window.__errs が配列で空・init の行はその行だけ新しい頁。
type Case struct {
	Name    string
	Fixture string // fixtures.go の名前（sample・fork・forkSolo・built:…・twoTapes・views・viewsNoRange・forkViews）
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

// groupCases は group_test.go の本物の Chrome のテスト 27 本と、頁の fnv1a の 1 行。
var groupCases = []Case{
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

// Cases は表の全部。group・wide・script・page・views の本物の Chrome のテストの行。
var Cases = slices.Concat(groupCases, wideCases, scriptCases, pageCases, viewsCases, fingersCases)

func jsonOf(v any) string {
	b, _ := json.Marshal(v)
	return string(b)
}

func fnvHex(s string) string {
	h := fnv.New32a()
	h.Write([]byte(s))
	return fmt.Sprintf("%08x", h.Sum32())
}

const (
	builtSample  = builtPrefix + "sample:43.6:960x540"
	builtOther   = builtPrefix + "other:6.2:540x960"
	builtOtherLs = builtPrefix + "other:6.2:960x540"
)

// gridSetup は 13 コマの strip を 5 列 3 行の格子と見なして帯と見出しの絵を並べ直す。
const gridSetup = `(() => { TAPE.strip = { ...TAPE.strip, cols: 5, rows: 3 }; applyStrip(); layoutTimeline(); return true; })()`

// wideCases は wide_test.go の本物の Chrome のテスト（絵の比べの 3 本と起動画面の 1 本を除く）。
var wideCases = []Case{
	plain(Case{Name: "3 列では #t=20 で動画が 20 秒へ送られる", Fixture: fixSample, Page: pageTape, URL: "/#t=20", View: desktop, Steps: settle,
		Expect: Expect{Expr: `Math.abs(video.currentTime - 20) <= .05 && form === "three"`, Op: "true"}, Was: "TestHashTimeSeeksVideoOnThreeColumns"}),
	plain(Case{Name: "3 列では #t=20 でタイムラインの位置が 20 秒", Fixture: fixSample, Page: pageTape, URL: "/#t=20", View: desktop, Steps: settle,
		Expect: Expect{Expr: `Math.abs(scroller.scrollLeft / PPS - 20) <= .05`, Op: "true"}, Was: "TestHashTimeMovesTimelineOnThreeColumns"}),
	plain(Case{Name: "横長の動画でも #t=20 で動画とタイムラインが 20 秒", Fixture: builtSample, URL: "/#t=20", View: desktop, Steps: settle,
		Expect: Expect{Expr: `Math.abs(video.currentTime - 20) <= .05 && Math.abs(scroller.scrollLeft / PPS - 20) <= .05`, Op: "true"}, Was: "TestHashTimeMovesTimelineWithLandscapeVideo"}),
	plain(Case{Name: "13 コマの strip のテープは広い画面でも 13 コマ分の幅", Fixture: builtOther, URL: "/", View: desktop,
		Expect: Expect{Expr: `TAPE.strip.count === 13 && film.children[0].style.width === PPS / TAPE.stripPerSec * 13 + "px"`, Op: "true"}, Was: "TestOtherTapeFilmUsesItsOwnStripCountOnWide"}),
	plain(Case{Name: "格子の strip の帯は 1 行を 1 つの区間にして行の順につなぐ", Fixture: builtOther, URL: "/", View: desktop, Steps: []Step{{Eval: gridSetup}},
		Expect: Expect{Expr: `film.children.length === 3 && film.children[2].style.left === 10 * PPS / TAPE.stripPerSec + "px" && film.children[2].style.width === 3 * PPS / TAPE.stripPerSec + "px"`, Op: "true"}, Was: "TestGridStripFilmHasOneSpanPerRow"}),
	plain(Case{Name: "格子の strip の区間 r の背景は strip の r 行目", Fixture: builtOther, URL: "/", View: phone, Steps: []Step{{Eval: gridSetup}},
		Expect: Expect{Expr: `film.children[1].style.backgroundPosition`, Op: "eq", Want: "0px -44px"}, Was: "TestGridStripFilmShowsTheRowOfItsSpan"}),
	plain(Case{Name: "5 列の格子では 7 コマ目の見出しの絵は 2 行目の 3 列目", Fixture: builtOther, URL: "/", View: phone, Steps: []Step{{Eval: gridSetup}},
		Expect: Expect{Expr: `thumbPos(3.5) === (-2 * THUMB_W) + "px -60px"`, Op: "true"}, Was: "TestGridStripThumbFindsTheRowAndColumn"}),
	plain(Case{Name: "広い画面ではノードの欄が右の欄に出て隣の頁の秒へ移る", Fixture: fixFork, URL: "/light/", View: desktop,
		Steps:  []Step{{Eval: `(() => { openChapters(true); pickNode("Sleep"); $("insp").querySelector('#nodePanel .gact[data-href]').click(); return true; })()`}},
		Expect: Expect{Expr: `location.pathname.startsWith("/dark/") && location.hash === "#t=4"`, Op: "true"}, Was: "TestGraphInLeftPanelMovesToTheOtherPage"}),
	plain(Case{Name: "広い画面の右の欄の「このコマ」は今の行のノードを出す", Fixture: fixFork, URL: "/light/", View: desktop,
		Expect: Expect{Expr: `(() => { seek(4.5); openInfo(); return $("infoBody").textContent; })()`, Op: "has", Want: "ノードTower"}, Was: "TestInfoInPanelShowsTheNodeOfTheLine"}),
	plain(Case{Name: "広い画面の「ここから遊ぶ」は jump の先のノードで talk= を作る", Fixture: fixFork, URL: "/light/", View: desktop,
		Expect: Expect{Expr: `(() => { seek(4.5); $("playHereBtn").addEventListener("click", e => e.preventDefault()); $("playHereBtn").click(); return $("playHereBtn").href; })()`, Op: "has", Want: "?talk=Tower&line=13&"}, Was: "TestPlayLinkOnWideUsesTheNodeAfterTheJump"}),
}

// scriptCases は script_test.go の本物の Chrome のテストのうち Case で書ける物（他の 3 本は uiCase）。
var scriptCases = []Case{
	{Name: "左の欄の「シナリオ原稿 .md」はゲームの名前で落とす", Fixture: fixSample, Page: pageTape, URL: "/", View: desktop,
		Expect: Expect{Op: "eq", Want: true, Expr: `(async () => {
		  let a = null; HTMLAnchorElement.prototype.click = function () { a = this; };
		  openChapters(false); $("binBody").querySelector(".scriptdl").click();
		  for (let i = 0; i < 50 && !a; i++) await new Promise(r => setTimeout(r, 20));
		  const md = await (await fetch(a.href)).text();
		  return a.download === "blood-scale.md" && md.includes("# シナリオ原稿") && md.includes("〔Lair〕");
		})()`}, Was: "TestScriptDownloadSavesGameNamedMarkdown"},
}

// 書き出しの鍵（page_test.go の exportKeys）。
var exportKeys = []string{`"game"`, `"commit"`, `"flow"`, `"fps"`, `"reproduce"`, `"scriptEdits"`, `"annotations"`,
	`"id"`, `"track"`, `"kind"`, `"target"`, `"scene"`, `"frame"`, `"seconds"`, `"rect"`, `"script"`, `"note"`, `"probes"`,
	`"file"`, `"node"`, `"line"`, `"speaker"`, `"before"`, `"after"`}

// addNote は注釈を 1 つ・直しを 1 つ付ける。
const addNote = `seek(2.5); $("sceneNote").click(); $("noteText").value = "a の注釈"; $("noteText").dispatchEvent(new Event("input")); $("noteSave").click();
	  seek(2.5); openEdit(4); $("editText").value = "a の直し"; $("editText").dispatchEvent(new Event("input")); $("editSave").click();`

// gotoPage は同じ頁の中で path へ移り、動画が読めるまで待つ手。
func gotoPage(path string) []Step {
	return []Step{
		{Eval: fmt.Sprintf(`location.href = %q, true`, path)},
		{Wait: fmt.Sprintf(`location.pathname === %q && document.readyState === "complete" && typeof video !== "undefined" && video.readyState >= 1`, path)},
	}
}

var playEdits = "&edit.4=" + url.PathEscape("今夜は風が凪いだ。／船は来る") + "&was.4=" + fnvHex("今夜は風が強い。／船は来るだろうか") +
	"&edit.8=" + url.PathEscape("灯台守は灯りを点けた") + "&was.8=" + fnvHex("灯台守は階段を上った")

// pageCases は page_test.go の本物の Chrome のテスト（モックとの絵の比べを除く）。
var pageCases = []Case{
	{Name: "スマホの形で開くと起動画面の canvas を持っている", Fixture: fixSample, Page: pageOther, URL: "/", View: phone,
		Expect: Expect{Op: "eq", Want: true, Expr: `splash.el instanceof HTMLCanvasElement`}},
	{Name: "分岐の無いテープは分岐を出さず、題名は灯台守の夜", Fixture: fixSample, Page: pageOther, URL: "/", View: phone,
		Expect: Expect{Op: "eq", Want: map[string]any{"Forks": 0, "Branch": false, "PlayHere": "none", "Title": "テープ — 灯台守の夜"},
			Expr: `(() => { openChapters(false); return {Forks: $("forks").children.length, Branch: $("chapBody").querySelector(".ctxline").textContent.includes("分岐"),
		  PlayHere: getComputedStyle($("playHereBtn")).display, Title: document.title}; })()`}, Was: "TestOtherTapeHasNoForkAndExportsAllFields"},
	{Name: "注釈と直しを付けた書き出しに全部の欄の鍵がある", Fixture: fixSample, Page: pageOther, URL: "/", View: phone,
		Expect: Expect{Op: "eq", Want: []string{},
			Expr: `(() => {
		  seek(2.5); $("sceneNote").click(); $("noteText").value = "風の音が小さい"; $("noteText").dispatchEvent(new Event("input")); $("noteSave").click();
		  seek(2.5); openEdit(4); $("editText").value = "今夜は風が強い"; $("editText").dispatchEvent(new Event("input")); $("editSave").click();
		  const md = buildPrompt(); return ` + jsonOf(exportKeys) + `.filter(k => !md.includes(k)); })()`}, Was: "TestOtherTapeHasNoForkAndExportsAllFields"},
	plain(Case{Name: "横長の動画では canvas が動画の映っている矩形に重なり枠が頁の外へ出ない", Fixture: builtOtherLs, URL: "/", View: phone,
		Steps: []Step{{Eval: `seek(2.5), true`}, {Wait: `!video.seeking && Math.abs(video.currentTime - 2.5) < 0.05`}, {Eval: `select({track: "video"}), setMode("pick"), redraw(), true`}},
		Expect: Expect{Op: "true", Expr: `(() => {
		  const c = canvas.getBoundingClientRect(), v = video.getBoundingClientRect(), f = $("frame").getBoundingClientRect();
		  const k = Math.min(v.width / video.videoWidth, v.height / video.videoHeight), w = video.videoWidth * k, h = video.videoHeight * k;
		  const near = (a, b) => Math.abs(a - b) < 1, mid = toN({clientX: c.left + c.width / 2, clientY: c.top + c.height / 2});
		  return TAPE.strip.w === 54 && TAPE.strip.h === 96 && near(c.left, v.left + (v.width - w) / 2) && near(c.top, v.top + (v.height - h) / 2)
		    && near(c.width, w) && near(c.height, h) && f.right <= innerWidth + .5 && near(mid.x * 100, 50) && near(mid.y * 100, 50); })()`}, Was: "TestLandscapeVideoOverlaysWhereItIsShown"}),
	{Name: "直した行が「ここから遊ぶ」の URL に edit と was で乗る", Fixture: fixSample, Page: pageOther, URL: "/", View: phone,
		Expect: Expect{Op: "suffix", Want: playEdits, Expr: `(() => { edits[4] = "今夜は風が凪いだ。／船は来る"; edits[8] = "灯台守は灯りを点けた"; const r = playLink(2.5); return r.dropped === 0 ? r.href : "落とした " + r.dropped; })()`}, Was: "TestPlayLinkCarriesEdits"},
	{Name: "msg.when がそろわない時は直した台詞を重ねない", Fixture: fixSample, Page: pageOther, URL: "/", View: phone,
		Expect: Expect{Op: "eq", Want: "none,true", Expr: `(() => {
		  const k = Object.keys(TAPE.probes)[0], now = String(probesAt(2.5)[k]);
		  edits[4] = "今夜は風が凪いだ"; seek(2.5);
		  MSG.when = { [k]: now + "_別" }; redraw(); const off = getComputedStyle($("editPill")).display;
		  MSG.when = { [k]: now }; redraw(); const on = getComputedStyle($("editPill")).display;
		  return off + "," + (on !== "none"); })()`}, Was: "TestEditOverlayFollowsMsgWhen"},
	{Name: "直しが 8000 字を超える時は載せられない分をトーストで言う", Fixture: fixSample, Page: pageOther, URL: "/", View: phone,
		Expect: Expect{Op: "eq", Want: map[string]any{"OK": true, "Toast": "直しの一部（1 件）は URL に乗らないので当てずに開きます"},
			Expr: `(() => { const long = "あ".repeat(400); edits[4] = long; edits[6] = long; edits[8] = long;
		  const link = playLink(2.5); $("playHereBtn").onclick();
		  return {OK: link.href.length <= 8000 && link.dropped === 1 && link.href.includes("&edit.4="), Toast: $("toast").textContent}; })()`}, Was: "TestPlayLinkDropsEditsPastTheLimit"},
	plain(Case{Name: "同じ origin の別の頁は注釈と直しを読まない", Fixture: fixTwoTapes, URL: "/a/", View: phone,
		Steps:  append([]Step{{Eval: `(() => { ` + addNote + ` return true; })()`}}, gotoPage("/b/")...),
		Expect: Expect{Op: "true", Expr: `anns.length === 0 && Object.keys(edits).length === 0`}, Was: "TestOtherPageOnSameOriginDoesNotShareNotes"}),
	plain(Case{Name: "別の頁へ行って戻ると自分の注釈と直しが残っている", Fixture: fixTwoTapes, URL: "/a/", View: phone,
		Steps:  slices.Concat([]Step{{Eval: `(() => { ` + addNote + ` return true; })()`}}, gotoPage("/b/"), gotoPage("/a/")),
		Expect: Expect{Op: "true", Expr: `anns.length === 1 && Object.keys(edits).length === 1`}, Was: "TestOtherPageOnSameOriginDoesNotShareNotes"}),
	plain(Case{Name: "知らない物を指す注釈と直しは読む時に捨てる", Fixture: fixTwoTapes, URL: "/a/", View: phone,
		Steps: []Step{{Eval: `(() => { localStorage.setItem(KEY, JSON.stringify({
		    anns: [
		      { kind: "scene", target: { id: "gone", name: "消えたシーン" }, scene: "gone", seconds: 1, frame: 30, note: "古い" },
		      { kind: "sound", target: { name: "se_gone" }, scene: TAPE.scenes[0].id, seconds: 1, frame: 30, note: "古い音" },
		      { kind: "script", target: { line: 999 }, scene: TAPE.scenes[0].id, seconds: 1, frame: 30, note: "古い行" },
		      { kind: "scene", target: { id: TAPE.scenes[0].id, name: TAPE.scenes[0].name }, scene: TAPE.scenes[0].id, seconds: 1, frame: 30, note: "今もある" }
		    ],
		    edits: { 999: "消えた行の直し", 3: "演出コマンドの直し", 4: "今もある行の直し" } })); return true; })()`}, {Reload: true}},
		Expect: Expect{Op: "eq", Want: map[string]any{"Notes": "今もある", "Edits": "4", "InMD": true},
			Expr: `({Notes: anns.map(a => a.note).join(), Edits: Object.keys(edits).join(), InMD: buildPrompt().includes("今もある")})`}, Was: "TestStoredNotesPointingAtUnknownThingsAreDropped"}),
}

// shownViewJS は今の動画の向き・URL の query・ボタンの字・はじめから遊ぶの href・MSG の cy。
const shownViewJS = `({Tall: video.videoHeight > video.videoWidth, Search: location.search, Button: $("viewBtn").textContent,
  Start: $("startBtn").getAttribute("href"), Cy: MSG.cy, StartHidden: $("startBtn").hidden, ButtonHidden: $("viewBtn").hidden})`

// shown は shownViewJS の値 g についての条件 cond を式にする。
func shown(cond string) string {
	return "(() => { const g = " + shownViewJS + "; return " + cond + "; })()"
}

// pressView は 3.0 秒で止めてから切り替えのボタンを presses 回押し、動画が替わるのを待つ手。
func pressView(presses int) []Step {
	steps := []Step{{Eval: `seek(3), true`}, {Wait: `!video.seeking && Math.abs(video.currentTime - 3) < 0.05`}, {Eval: nextFrame}}
	for i := 0; i < presses; i++ {
		want := "video.videoHeight < video.videoWidth"
		if i%2 == 1 {
			want = "video.videoHeight > video.videoWidth"
		}
		steps = append(steps, Step{Eval: `$("viewBtn").click(), true`}, Step{Wait: want + " && !video.seeking && Math.abs(video.currentTime - 3) < 0.05"})
	}
	return steps
}

// topBarJS は一番狭い形にして上の帯のボタンが画面の中に収まり、互いに重ならないかを調べ、重なり・はみ出しを 1 つずつ返す。
const topBarJS = `(() => {
  const ids = ["listBtn", "chapBtn", "modes", "viewBtn", "startBtn", "exportBtn"], out = [];
  $("modes").style.display = "";
  const r = ids.map(id => [id, $(id).getBoundingClientRect()]);
  r.forEach(([id, b]) => { if (b.left < 0 || b.right > innerWidth + .5 || b.top < 0 || b.width === 0) out.push(id + " が外" + JSON.stringify([b.left, b.right, b.top, b.width, innerWidth])); });
  r.forEach(([a, x], i) => r.slice(i + 1).forEach(([b, y]) => {
    if (x.left < y.right - .5 && y.left < x.right - .5 && x.top < y.bottom - .5 && y.top < x.bottom - .5) out.push(a + " と " + b + " が重なる");
  }));
  const t = $("tapeTitle").getBoundingClientRect(), c = $("chapBtn").getBoundingClientRect();
  if (t.top < c.top - .5 || t.bottom > c.bottom + .5) out.push("題名が枠の外");
  if (!$("startBtn").textContent.includes("はじめから遊ぶ") || $("startBtn").querySelector(".long").offsetWidth === 0) out.push("はじめから遊ぶの字が出ない");
  return out.join(" / ");
})()`

// stripSwitch は縦の strip を 5 列 3 行の格子と見なして縦へ替え、js の値を返す式にする。
// WhyNot: 縦の strip をそのまま使わない。試験の 2 本は同じ長さで格子の形も同じになり、描き直しを抜いても値が変わらない。
func stripSwitch(js string) string {
	return `(() => { VIEWS.phone.strip = { ...VIEWS.phone.strip, cols: 5, rows: 3 }; setTapeView("phone"); return ` + js + `; })()`
}

// viewsCases は views_test.go の本物の Chrome のテスト。
var viewsCases = slices.Concat(
	[]Case{
		plain(Case{Name: "縦と横の 2 本のテープは縦の動画で開く", Fixture: fixViews, URL: "/", View: desktop,
			Expect: Expect{Op: "true", Expr: shown(`g.Tall && g.Button === "PC の画面" && g.Cy === 0.31`)}, Was: "TestPageOpensPhoneVideoByDefault"}),
		plain(Case{Name: "?view=pc なら横の動画で開く", Fixture: fixViews, URL: "/?view=pc", View: phone,
			Expect: Expect{Op: "true", Expr: shown(`!g.Tall && g.Button === "スマホの画面" && g.Cy !== 0.31`)}, Was: "TestPageOpensPcVideoWithViewQuery"}),
		plain(Case{Name: "はじめから遊ぶは動画の向きで play を開く", Fixture: fixViews, URL: "/", View: phone,
			Expect: Expect{Op: "true", Expr: shown(`!g.StartHidden && g.Start === "play/index.html?orientation=portrait"`)}, Was: "TestStartButtonOpensPlayInTheViewOrientation"}),
		plain(Case{Name: "古いテープには切り替えもはじめから遊ぶも出ない", Fixture: builtOtherLs, URL: "/", View: desktop,
			Expect: Expect{Op: "true", Expr: shown(`g.StartHidden && g.ButtonHidden`)}, Was: "TestOldTapeHasNeitherButton"}),
		plain(Case{Name: "横へ切り替えてもタイムラインの位置が保たれる", Fixture: fixViews, URL: "/", View: desktop, Steps: pressView(1),
			Expect: Expect{Op: "true", Expr: shown(`!g.Tall && g.Search === "?view=pc" && g.Start === "play/index.html?orientation=landscape" && Math.abs(scroller.scrollLeft / PPS - 3) <= .05`)}, Was: "TestSwitchToPcKeepsTheTimelinePosition"}),
		plain(Case{Name: "縦へ戻すと query が消える", Fixture: fixViews, URL: "/", View: phone, Steps: pressView(2),
			Expect: Expect{Op: "true", Expr: shown(`g.Tall && g.Search === "" && g.Cy === 0.31 && Math.abs(scroller.scrollLeft / PPS - 3) <= .05`)}, Was: "TestSwitchBackToPhoneDropsTheQuery"}),
		plain(Case{Name: "Range を返さない置き場でも切り替えで秒が頭へ戻らない", Fixture: fixViewsNoRange, URL: "/", View: phone, Steps: pressView(1),
			Expect: Expect{Op: "true", Expr: shown(`!g.Tall && Math.abs(scroller.scrollLeft / PPS - 3) <= .05`)}, Was: "TestSwitchWithoutRangeKeepsTheTime"}),
		plain(Case{Name: "囲んだ注釈の書き出しに画面が残る", Fixture: fixViews, URL: "/", View: phone,
			Steps: []Step{{Eval: `seek(2.5), true`}, {Wait: `!video.seeking && Math.abs(video.currentTime - 2.5) < 0.05`}},
			Expect: Expect{Op: "eq", Want: true, Expr: `(() => { pending = { track: "video", kind: "rect", target: { name: "囲んだ所" }, scene: TAPE.scenes[0].id, frame: 75, seconds: 2.5, rect: { x: .1, y: .1, w: .2, h: .2 } };
		  $("noteText").value = "ここ"; $("noteSave").onclick(); const md = buildPrompt(); return md.includes('"screen": "phone"') && md.includes("スマホの画面] ここ"); })()`}, Was: "TestRectNoteRemembersTheScreen"}),
		plain(Case{Name: "横で見ている時は隣の頁へのリンクにも ?view=pc を持っていく", Fixture: fixViews, URL: "/?view=pc", View: phone,
			Expect: Expect{Op: "eq", Want: "../dark/index.html?view=pc#t=4|../dark/index.html#t=4",
				Expr: `[withTapeView("../dark/index.html#t=4"), (setTapeView("phone"), withTapeView("../dark/index.html#t=4"))].join("|")`}, Was: "TestBranchLinkCarriesPcView"}),
		plain(Case{Name: "グラフの箱から隣の頁へ移っても横の選びが続く", Fixture: fixForkViews, URL: "/light/?view=pc", View: phone,
			Steps:  []Step{{Eval: `(() => { openChapters(true); $("gwrap").querySelector('.gbox[data-node="Sleep"]').dispatchEvent(new MouseEvent("click", { bubbles: true })); $("nodePanel").querySelector('.gact[data-href]').click(); return true; })()`}},
			Expect: Expect{Op: "true", Expr: `location.pathname.startsWith("/dark/") && location.search === "?view=pc" && location.hash === "#t=4" && typeof video !== "undefined" && video.readyState >= 1 && video.videoWidth > video.videoHeight`}, Was: "TestGraphJumpToTheOtherPageKeepsPcView"}),
		plain(Case{Name: "切り替えのボタンを押した直後に「切り替え中…」が出る", Fixture: fixViews, URL: "/", View: phone,
			Expect: Expect{Op: "eq", Want: "true PC の画面に切り替え中…", Expr: `($("viewBtn").click(), $("viewPill").classList.contains("on") + " " + $("viewPill").textContent)`}, Was: "TestSwitchShowsProgressAtOnce"}),
		plain(Case{Name: "切り替えの様子は動画が替わると消える", Fixture: fixViews, URL: "/", View: phone, Steps: []Step{{Eval: `$("viewBtn").click(), true`}},
			Expect: Expect{Op: "true", Expr: `!$("viewPill").classList.contains("on") && video.videoWidth > video.videoHeight`}, Was: "TestSwitchShowsProgressAtOnce"}),
		plain(Case{Name: "縦へ替えると見出しの絵の背景の大きさは縦の strip の格子から出し直す", Fixture: fixViews, URL: "/?view=pc", View: phone,
			Expect: Expect{Op: "eq", Want: true, Expr: stripSwitch(`document.documentElement.style.getPropertyValue("--chap-bg") === (CHAP_W * 5) + "px " + (53 * 3) + "px"`)}, Was: "TestSwitchingViewSetsTheThumbSizeOfTheNewStrip"}),
		plain(Case{Name: "縦へ替えると映像の帯は縦の strip の行の数だけの区間に並べ直す", Fixture: fixViews, URL: "/?view=pc", View: phone,
			Expect: Expect{Op: "eq", Want: true, Expr: stripSwitch(`film.children.length === 3`)}, Was: "TestSwitchingViewLaysTheFilmOutAgain"}),
		plain(Case{Name: "縦へ替えても今のシーンの強調が残る", Fixture: fixViews, URL: "/?view=pc", View: phone,
			Expect: Expect{Op: "eq", Want: true, Expr: stripSwitch(`!!$("scenes").querySelector(".scene.cur")`)}, Was: "TestSwitchingViewKeepsTheCurrentScene"}),
	},
	topBarCases(),
)

// topBarCases は上の帯が 5 つの幅で収まる行（TestTopBarFitsNarrowPhones）。
func topBarCases() []Case {
	var cs []Case
	for _, w := range []int{360, 375, 411, 768, 1280} {
		cs = append(cs, plain(Case{Name: fmt.Sprintf("上の帯のボタンは幅 %d で収まり重ならない", w), Fixture: fixViews, URL: "/", View: view{w, 800, w < 720, w < 720},
			Expect: Expect{Op: "eq", Want: "", Expr: topBarJS}, Was: "TestTopBarFitsNarrowPhones"}))
	}
	return cs
}

// UISuites は keys_test.go の uiCase の表を置き場で包んだ物（tap・swipe・pinch の行だけ落とした）。
var UISuites = []uiSuite{
	{Name: "keys", Fixture: fixSample, Page: pageTape, Cases: keyCases},
	{Name: "buttons", Fixture: fixSample, Page: pageTape, Cases: buttonCases},
	{Name: "save", Fixture: fixSample, Page: pageTape, Cases: saveCases},
	{Name: "formChange", Fixture: fixSample, Page: pageTape, Cases: formChangeCases},
	{Name: "soundNote", Fixture: fixSample, Page: pageTape, Cases: soundNoteCases},
	{Name: "zoom", Fixture: fixSample, Page: pageTape, Cases: zoomCases},
	{Name: "scrollEnd/tape", Fixture: fixSample, Page: pageTape, Cases: scrollEndCases()},
	{Name: "scrollEnd/other", Fixture: fixSample, Page: pageOther, Cases: scrollEndCases()},
	{Name: "keyboard", Fixture: fixSample, Page: pageTape, Cases: keyboardCases},
	{Name: "landscape", Fixture: builtOtherLs, Cases: landscapeCases},
	{Name: "wideForm", Fixture: fixSample, Page: pageTape, Cases: wideFormCases()},
	{Name: "script/tape", Fixture: fixSample, Page: pageTape, Cases: scriptTapeCases},
	{Name: "script/other", Fixture: fixSample, Page: pageOther, Cases: scriptOtherCases},
}

// fingersCases は fge-web.js の canvas の指の扱い（fgeGesture*）。頁は fixture の fingers（400x400・canvas は上 300・下 100 が pad）。
// 期待は frame() の JSON の文字列で、1 コマ 1 つ（{click, down, x, y}）。
// WhyNot: 押している状態を 1 コマごとに別の式へ分けない。1 回のタップが 2 回の押しになる再発は、コマの並びで初めて見える。
var fingersView = view{400, 400, false, false}

func fingersCase(name, was, script, want string) Case {
	return Case{Name: name, Fixture: fixFingers, URL: "/index.html", View: fingersView, Open: openBare,
		Expect: Expect{Expr: "scenario(async () => { " + script + " })", Op: "eq", Want: want}, Was: was}
}

var fingersCases = []Case{
	fingersCase("パッドに置いた主な指とは別の canvas の指のタップがクリックになる", "TestCanvasFingers",
		`finger("pointerdown", 1, 50, 350, true, "pad");
		  finger("pointerdown", 2, 120, 80); finger("pointerup", 2, 121, 81); return pick([frame()], "click", "x", "y");`,
		`[{"click":true,"x":120,"y":80}]`),
	fingersCase("同じコマに来た 2 本のタップは次のコマへ 1 つずつ出る", "TestCanvasFingers",
		`finger("pointerdown", 1, 50, 50, true); finger("pointerdown", 2, 200, 100);
		  finger("pointerup", 2, 200, 100); finger("pointerup", 1, 50, 50); return pick([frame(), frame()], "click", "x");`,
		`[{"click":true,"x":200},{"click":true,"x":50}]`),
	fingersCase("主な指の横のドラッグ中の 2 本目のタップはクリックにもカーソルの跳びにもならない", "TestCanvasFingers",
		`finger("pointerdown", 1, 50, 50, true); finger("pointermove", 1, 90, 52, true);
		  finger("pointerdown", 2, 300, 200); finger("pointerup", 2, 300, 200); return pick([frame()], "click", "x", "down");`,
		`[{"click":false,"x":90,"down":true}]`),
	fingersCase("大きく動かした 2 本目の指はクリックにならない", "TestCanvasFingers",
		`finger("pointerdown", 1, 50, 50, true); finger("pointerdown", 2, 200, 100);
		  finger("pointermove", 2, 240, 100); finger("pointerup", 2, 240, 100); return pick([frame()], "click");`,
		`[{"click":false}]`),
	fingersCase("指を置いている間は置いた所で押している状態になる", "TestCanvasFingers",
		`finger("pointerdown", 1, 70, 60, true); return pick([frame()], "down", "click", "x", "y");`,
		`[{"down":true,"click":false,"x":70,"y":60}]`),
	fingersCase("押しを読んだコマの後に離したタップは、離した後のコマで押し直しにならない", "90e1463b4",
		`finger("pointerdown", 1, 70, 60, true); var a = frame(); var b = frame();
		  fgeBeginFrame(); finger("pointerup", 1, 70, 60, true); var mid = fgePointerDown(0);
		  var c = frame(); return [a.down, b.down, mid, c.down];`,
		`[true,true,false,false]`),
	fingersCase("コマの始まりとゲームが読む間に置いて離したタップはクリックになる", "90e1463b4",
		`fgeBeginFrame(); finger("pointerdown", 1, 70, 60, true); fgeBeginFrame();
		  finger("pointerup", 1, 70, 60, true); return pick([frame()], "click", "x");`,
		`[{"click":true,"x":70}]`),
	fingersCase("縦のドラッグに決まると押している状態が落ちる", "TestCanvasFingers",
		`finger("pointerdown", 1, 70, 60, true); finger("pointermove", 1, 70, 120, true); return pick([frame()], "down");`,
		`[{"down":false}]`),
	fingersCase("2 本置くとカーソルは後の指・後の指を離すと先の指の押しが残る", "TestCanvasFingers",
		`finger("pointerdown", 1, 50, 50, true); finger("pointerdown", 2, 200, 100); var a = frame();
		  finger("pointerup", 2, 200, 100); frame(); var b = frame(); return pick([a, b], "x", "down");`,
		`[{"x":200,"down":true},{"x":50,"down":true}]`),
	fingersCase("主でない指だけで置いた指も押している状態になる", "TestCanvasFingers",
		`finger("pointerdown", 1, 50, 350, true, "pad"); finger("pointerdown", 2, 150, 90); return pick([frame()], "down", "x");`,
		`[{"down":true,"x":150}]`),
	fingersCase("長押しに決まると押している状態が落ち、離すと長押しのキーだけが出る", "TestCanvasFingers",
		`fgeWeb.touchGestures = { longPress: "Escape" }; var keep = fgeLongPressMs; fgeLongPressMs = 30;
		  finger("pointerdown", 1, 70, 60, true); await new Promise(r => setTimeout(r, 80)); fgeLongPressMs = keep;
		  var held = frame(); finger("pointerup", 1, 70, 60, true); var f = frame();
		  return { held: held.down, click: f.click, escaped: !!fgeFrameLatch.Escape };`,
		`{"held":false,"click":false,"escaped":true}`),
	fingersCase("離した合図の来なかった指は次の主な指で捨てられる", "TestCanvasFingers",
		`finger("pointerdown", 1, 50, 350, true, "pad"); finger("pointerdown", 2, 50, 50);
		  finger("pointerdown", 3, 200, 100, true); finger("pointermove", 3, 200, 160, true); return pick([frame()], "down");`,
		`[{"down":false}]`),
	fingersCase("touch の event に canvas の指が無ければ残った追い先を捨てる", "TestCanvasFingers",
		`finger("pointerdown", 1, 50, 350, true, "pad"); finger("pointerdown", 2, 50, 50);
		  dispatchEvent(new TouchEvent("touchend", { touches: [] })); await new Promise(r => setTimeout(r, 200));
		  return fgePointer.buttons[0] || fgeGesture !== null;`,
		`false`),
}
