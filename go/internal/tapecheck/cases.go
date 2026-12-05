package tapecheck

// Case は tape の頁を 1 つ開いて確かめる 1 行。Go の手続きは持たない（持てない物は表に入れない）。
type Case struct {
	Name    string
	Fixture string // forkGroup（light・dark の 2 本を --group で束ねた物）| forkSolo（1 本を --dir で組んだ物）
	URL     string // fixture の置き場からの path（# 付き可）
	View    string // phone | desktop | tablet
	Steps   []Step
	Expect  Expect
	// Was は今の go のテスト（internal/tape の _test.go）の名前。対応表の元。
	Was string
}

// Step は頁での 1 手。Eval は式を流し、Wait は式が true になるまで待つ。
type Step struct{ Eval, Wait string }

// Expect は最後に評価する式 Expr の値への期待。
// Op は eq（JSON が等しい）| has（含む）| suffix | between（Want は [lo, hi]）| true（Expr が true になるまで待つ）。
type Expect struct {
	Expr string
	Op   string
	Want any
}

const (
	forkGroup = "forkGroup"
	forkSolo  = "forkSolo"
)

const chapterRows = `(() => { openChapters(false); return [...$("chapBody").children].map(n => n.classList.contains("fpt") ? "◇" : n.classList.contains("chap") ? n.querySelector(".nm").textContent : "").filter(Boolean).join(","); })()`

const seeked = `!video.seeking && video.readyState >= 2`

// Cases は表。上の 6 本が group の分岐、下の 3 本が頁の普通の確かめ。
var Cases = []Case{
	{Name: "ジャンプの先のノードの行は先のノードで talk= を作る", Fixture: forkGroup, URL: "/light/", View: "phone",
		Expect: Expect{Expr: `playLink(4.5).href`, Op: "has", Want: "?talk=Tower&line=13&"},
		Was:    "TestPlayLinkUsesTheNodeAfterTheJump"},
	{Name: "隣のテープに映る 2 つ先のノードは、その頁の秒へ移るボタン", Fixture: forkGroup, URL: "/light/", View: "phone",
		Expect: Expect{Op: "suffix", Want: "dark/index.html#t=5", Expr: `(() => { const r = TAPE.branches[0].routes[1]; r.starts.Far = 5; GRAPH.detail.Far = { rows: [], incoming: [], out: [], file: TAPE.yarn, head_text: "遠く" };
	  GRAPH.v.nodes.push({ id: "Far", head: "遠く", x: 0, y: 0, sub: "" }); openChapters(true); pickNode("Far"); return $("nodePanel").querySelector(".gact[data-href]").dataset.href; })()`},
		Was: "TestGraphNodeTwoStepsAheadOnOtherRoute"},
	{Name: "分岐の点は浜辺の後・灯台の前に挟まる", Fixture: forkGroup, URL: "/light/", View: "phone",
		Expect: Expect{Expr: chapterRows, Op: "eq", Want: "はじまり,浜辺,◇,灯台"},
		Was:    "TestChaptersPutTheForkBetweenItsScenes"},
	{Name: "#t=3.2 で開くと 3.2 秒から", Fixture: forkGroup, URL: "/dark/index.html#t=3.2", View: "phone",
		Steps:  []Step{{Wait: seeked}},
		Expect: Expect{Expr: `video.currentTime`, Op: "between", Want: []any{3.15, 3.25}},
		Was:    "TestHashTimeSeeksWhenOpened"},
	{Name: "チャプターの隣のテープへのリンクは PC の画面のまま移る", Fixture: forkGroup, URL: "/light/", View: "phone",
		Steps:  []Step{{Eval: `(() => { tapeView = "pc"; openChapters(false); $("chapBody").querySelector(".route.link").click(); return true; })()`}},
		Expect: Expect{Expr: `location.pathname.startsWith("/dark/") && location.search === "?view=pc" && location.hash === "#t=3.2"`, Op: "true"},
		Was:    "TestChapterForkLinkCarriesThePCView"},
	{Name: "1 本のテープの選択肢は、選んだ道と撮っていない道を分けて分岐の点にする", Fixture: forkSolo, URL: "/solo/", View: "phone",
		Expect: Expect{Op: "eq", Want: "here:灯をともす,none:眠る", Expr: `(() => { openChapters(false); return [...$("chapBody").querySelectorAll(".fpt .route")].map(n => n.className.replace("route ", "") + ":" + n.querySelector(".lb").textContent).join(","); })()`},
		Was:    "TestSingleTapeShowsItsChoiceAsAFork"},

	{Name: "分岐のマーカーがタイムラインに 1 つ出る", Fixture: forkGroup, URL: "/light/", View: "phone",
		Expect: Expect{Expr: `$("forks").children.length`, Op: "eq", Want: 1},
		Was:    "TestForkMarkerIsShownOnTheTimeline"},
	{Name: "グラフはシナリオの全部のノードを箱にする（desktop）", Fixture: forkGroup, URL: "/light/", View: "desktop",
		Expect: Expect{Expr: `(() => { openChapters(true); return [...$("gwrap").querySelectorAll(".gbox")].map(n => n.dataset.node).join(","); })()`, Op: "eq", Want: "Shore,Tower,Sleep"},
		Was:    "TestGraphKeepsAllNodesOfTheScript"},
	{Name: "頁の fnv1a は Go の FNV-1a と同じ 8 桁（tablet）", Fixture: forkGroup, URL: "/light/", View: "tablet",
		Expect: Expect{Expr: `fnv1a("今夜は風が強い。／船は来るだろうか")`, Op: "eq", Want: "db27e017"},
		Was:    "TestPageMatchesMockOnPhone の fnvPairs"},
}
