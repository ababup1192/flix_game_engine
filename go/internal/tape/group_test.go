package tape

import (
	"bytes"
	"encoding/json"
	"os"
	"path/filepath"
	"strings"
	"testing"
)

const forkPath = "testdata/fork.tape.json"

// forkTapeWith は分岐の見本（3.2 秒に 2 択・行 10）を読み、edit で直した tape.json を返す。
func forkTapeWith(t *testing.T, edit func(m map[string]any)) []byte {
	t.Helper()
	var m map[string]any
	if err := json.Unmarshal(readFile(t, forkPath), &m); err != nil {
		t.Fatal(err)
	}
	edit(m)
	b, _ := json.Marshal(m)
	return b
}

// forkTape は分岐の見本を picked で選んだ物にする。2 つ目（眠る）を選んだテープは、4 秒から Sleep のノードの行が映る。
func forkTape(t *testing.T, picked int) []byte {
	t.Helper()
	return forkTapeWith(t, func(m map[string]any) {
		firstChoice(m)["picked"] = picked
		if picked == 1 {
			m["lines"].(map[string]any)["22"] = map[string]any{"who": "地の文", "text": "灯台守は眠った", "node": "Sleep"}
			m["timeline"] = []any{[]any{0, nil}, []any{1.5, 3}, []any{2, 4}, []any{3.2, 10}, []any{4, 22}, []any{5.5, nil}}
		}
	})
}

func firstChoice(m map[string]any) map[string]any { return m["choices"].([]any)[0].(map[string]any) }

func parsed(t *testing.T, raw []byte) *Tape {
	t.Helper()
	tp, err := Parse(raw)
	if err != nil {
		t.Fatal(err)
	}
	return tp
}

// lightDark は 1 つ目を選んだ light と 2 つ目を選んだ dark の branches。
func lightDark(t *testing.T) [][]Branch {
	t.Helper()
	return GroupBranches([]string{"light", "dark"}, []*Tape{parsed(t, forkTape(t, 0)), parsed(t, forkTape(t, 1))})
}

func TestGroupBranchesLinkTheOtherRoute(t *testing.T) {
	// light の分岐: 選んだ道は「このテープ」、もう 1 本は dark の頁のその秒への道。問いは直前の台詞の最初の文。
	want := []Branch{{T: 3.2, Line: 10, Question: "今夜は風が強い", Routes: []Route{
		{Label: "灯をともす", Note: "このテープ", Here: true},
		{Label: "眠る", Note: "dark のテープ", Href: "../dark/index.html#t=3.2", Starts: map[string]float64{"Shore": 1.5, "Sleep": 4}},
	}}}
	a, _ := json.Marshal(lightDark(t)[0])
	w, _ := json.Marshal(want)
	if string(a) != string(w) {
		t.Fatalf("light の branches\n got: %s\nwant: %s", a, w)
	}
}

func TestGroupBranchesMarkThisTapesRouteHere(t *testing.T) {
	// dark の分岐では 2 つ目の道が「このテープ」。
	if !lightDark(t)[1][0].Routes[1].Here {
		t.Fatalf("dark の 2 つ目の道が here でない: %+v", lightDark(t)[1])
	}
}

func TestGroupBranchesLinkBackToTheFirstTape(t *testing.T) {
	// dark の 1 つ目の道は light の頁への道。
	if got := lightDark(t)[1][0].Routes[0].Href; got != "../light/index.html#t=3.2" {
		t.Fatalf("dark から light への道: %q", got)
	}
}

func TestGroupSkipsChoiceWhereEveryTapePickedTheSame(t *testing.T) {
	// どのテープも同じ番号を選んだ選択肢は分岐にしない。
	got := GroupBranches([]string{"a", "b"}, []*Tape{parsed(t, forkTape(t, 0)), parsed(t, forkTape(t, 0))})
	if countBranches(got) != 0 {
		t.Fatalf("同じ道しか撮っていないのに分岐ができた: %+v", got)
	}
}

func TestGroupUsesTheLastPickOfTheSameLine(t *testing.T) {
	// 1 本のテープが同じ行の選択肢を 2 回通ったら、最後に選んだ番号がそのテープの道（1 回目に「眠る」、選び直して「灯をともす」）。
	again := forkTapeWith(t, func(m map[string]any) {
		first := firstChoice(m)
		first["picked"] = 1
		second := map[string]any{"t": 4.0, "line": 10, "node": "Shore", "options": first["options"], "picked": 0}
		m["choices"] = append(m["choices"].([]any), second)
	})
	got := GroupBranches([]string{"again", "dark"}, []*Tape{parsed(t, again), parsed(t, forkTape(t, 1))})
	if len(got[0]) != 1 || !got[0][0].Routes[0].Here {
		t.Fatalf("最後に選んだ道が here でない: %+v", got[0])
	}
}

func TestGroupRouteNotFilmedHasNoHref(t *testing.T) {
	// 3 つの道のうち、どのテープも選ばなかった道は「まだ撮っていない」で、移り先が無い。
	three := func(picked int) []byte {
		return forkTapeWith(t, func(m map[string]any) {
			firstChoice(m)["options"] = []any{"灯をともす", "眠る", "海を見る"}
			firstChoice(m)["picked"] = picked
		})
	}
	got := GroupBranches([]string{"light", "dark"}, []*Tape{parsed(t, three(0)), parsed(t, three(1))})
	if r := got[0][0].Routes[2]; r.Href != "" || r.Note != "まだ撮っていない" {
		t.Fatalf("撮っていない道: %+v", r)
	}
}

func TestGroupHrefEscapesTheFolderName(t *testing.T) {
	// フォルダ名は URL の道に逃がして載せる。
	got := GroupBranches([]string{"light", "dark night"}, []*Tape{parsed(t, forkTape(t, 0)), parsed(t, forkTape(t, 1))})
	if h := got[0][0].Routes[1].Href; h != "../dark%20night/index.html#t=3.2" {
		t.Fatalf("href: %q", h)
	}
}

func TestGroupQuestionFallsBackToTheNode(t *testing.T) {
	// choices に question が無ければ、問いはノードの名前。
	silent := forkTapeWith(t, func(m map[string]any) { delete(firstChoice(m), "question") })
	got := GroupBranches([]string{"light", "dark"}, []*Tape{parsed(t, silent), parsed(t, forkTape(t, 1))})
	if q := got[0][0].Question; q != "Shore" {
		t.Fatalf("問い: %q", q)
	}
}

func TestGroupQuestionIsCutToALineOfTheCard(t *testing.T) {
	// 長い問いは 14 字目を「…」にして切る。
	long := forkTapeWith(t, func(m map[string]any) {
		firstChoice(m)["question"] = "灯台の階段は長く、いくら上っても先が見えない"
	})
	got := GroupBranches([]string{"light", "dark"}, []*Tape{parsed(t, long), parsed(t, forkTape(t, 1))})
	if q := got[0][0].Question; q != "灯台の階段は長く、いくら上…" {
		t.Fatalf("問い: %q", q)
	}
}

func TestRouteTargetsReadsTheBranchesOfThePage(t *testing.T) {
	// 置いた頁の branches から、道の先のフォルダ名を逃がしを戻して読む（この頁の道と移り先の無い道は数えない）。
	tp := parsed(t, forkTape(t, 0))
	b, _ := json.Marshal([]Branch{{Routes: []Route{{Here: true}, {Href: "../dark%20night/index.html#t=3.2"}, {Note: "まだ撮っていない"}}}})
	tp.raw["branches"] = b
	page, err := Render(tp, "abc1234", sampleStrip, Splash{})
	if err != nil {
		t.Fatal(err)
	}
	if got := strings.Join(routeTargets(page), ","); got != "dark night" {
		t.Fatalf("道の先: %q", got)
	}
}

func TestParseAcceptsTapeWithoutChoices(t *testing.T) {
	// choices の無い tape.json（前の版のテンプレート）も読める。
	if tp := parsed(t, readFile(t, otherPath)); len(tp.Choices) != 0 {
		t.Fatalf("choices の無い tape.json から選択肢が読めた: %+v", tp.Choices)
	}
}

func TestParseRejectsPickedOutsideOptions(t *testing.T) {
	// picked が options の外なら止める。
	if _, err := Parse(forkTape(t, 2)); err == nil || !strings.Contains(err.Error(), "picked") {
		t.Fatalf("options の外の picked を通した: %v", err)
	}
}

func TestParseArgsTakesGroupFolders(t *testing.T) {
	// --group の後のフォルダを全部受け取る。
	opt, err := parseArgs([]string{"--group", "debug/tape/a", "debug/tape/b"})
	if err != nil || strings.Join(opt.Group, " ") != "debug/tape/a debug/tape/b" {
		t.Fatalf("--group: %+v %v", opt, err)
	}
}

func TestParseArgsRejectsGroupOfOne(t *testing.T) {
	// --group に 1 つだけなら止める（1 つは --dir）。
	if _, err := parseArgs([]string{"--group", "debug/tape/a"}); err == nil {
		t.Fatal("--group に 1 つだけを通した")
	}
}

func TestParseArgsRejectsDirAndGroupTogether(t *testing.T) {
	// --dir と --group を両方渡したら止める。
	if _, err := parseArgs([]string{"--dir", "x", "--group", "a", "b"}); err == nil {
		t.Fatal("--dir と --group の両方を通した")
	}
}

// writeForkDirs は root の下に names のフォルダを作り、tape.json（tapes の同じ並び）と動画を置く。
func writeForkDirs(t *testing.T, root string, names []string, tapes [][]byte) []string {
	t.Helper()
	var dirs []string
	for i, name := range names {
		d := filepath.Join(root, name)
		if err := os.MkdirAll(d, 0o755); err != nil {
			t.Fatal(err)
		}
		makeVideo(t, filepath.Join(d, VideoFile), 6.2)
		if err := os.WriteFile(filepath.Join(d, TapeFile), tapes[i], 0o644); err != nil {
			t.Fatal(err)
		}
		dirs = append(dirs, d)
	}
	return dirs
}

func TestBuildGroupWarnsWhenNoBranchIsMade(t *testing.T) {
	// 分岐が 1 つもできなければ 1 行言う（頁は作る）。
	dirs := writeForkDirs(t, t.TempDir(), []string{"a", "b"}, [][]byte{forkTape(t, 0), forkTape(t, 0)})
	var warn bytes.Buffer
	if _, err := BuildGroup(Options{Group: dirs, Commit: "abc1234"}, &warn); err != nil {
		t.Fatal(err)
	}
	if strings.Count(warn.String(), "\n") != 1 || !strings.Contains(warn.String(), "分岐が 1 つもできなかった") {
		t.Fatalf("言った言葉: %q", warn.String())
	}
}

func TestBuildGroupStopsOnDifferentGame(t *testing.T) {
	// game の違うテープは束ねない。
	other := forkTapeWith(t, func(m map[string]any) { m["game"] = "another" })
	dirs := writeForkDirs(t, t.TempDir(), []string{"a", "b"}, [][]byte{forkTape(t, 0), other})
	if _, err := BuildGroup(Options{Group: dirs, Commit: "abc1234"}, nil); err == nil || !strings.Contains(err.Error(), "another") {
		t.Fatalf("game の違うテープを束ねた: %v", err)
	}
}

func TestBuildGroupStopsOnDifferentYarn(t *testing.T) {
	// .yarn の違うテープは束ねない。
	other := forkTapeWith(t, func(m map[string]any) { m["yarn"] = "assets/talk/day.yarn" })
	dirs := writeForkDirs(t, t.TempDir(), []string{"a", "b"}, [][]byte{forkTape(t, 0), other})
	if _, err := BuildGroup(Options{Group: dirs, Commit: "abc1234"}, nil); err == nil || !strings.Contains(err.Error(), "day.yarn") {
		t.Fatalf(".yarn の違うテープを束ねた: %v", err)
	}
}

func TestBuildGroupStopsOnSameFolderName(t *testing.T) {
	// 別の場所でもフォルダ名が同じなら止める（隣の頁への道はフォルダ名で引く）。
	root := t.TempDir()
	a, b := filepath.Join(root, "x", "intro"), filepath.Join(root, "y", "intro")
	for _, d := range []string{a, b} {
		if err := os.MkdirAll(d, 0o755); err != nil {
			t.Fatal(err)
		}
		if err := os.WriteFile(filepath.Join(d, TapeFile), forkTape(t, 0), 0o644); err != nil {
			t.Fatal(err)
		}
	}
	if _, err := BuildGroup(Options{Group: []string{a, b}, Commit: "abc1234"}, nil); err == nil || !strings.Contains(err.Error(), "intro") {
		t.Fatalf("同じフォルダ名を通した: %v", err)
	}
}

// writeGame は root をゲームのルートにする（project.json と、fork.tape.json の yarn が指すシナリオ）。
func writeGame(t *testing.T, root string) {
	t.Helper()
	talk := filepath.Join(root, "assets", "talk")
	if err := os.MkdirAll(talk, 0o755); err != nil {
		t.Fatal(err)
	}
	if err := os.WriteFile(filepath.Join(root, "project.json"), []byte(`{"title": "灯台守の夜"}`), 0o644); err != nil {
		t.Fatal(err)
	}
	copyFile(t, "testdata/lighthouse/night.yarn", filepath.Join(talk, "night.yarn"))
}
