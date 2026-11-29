package main

import (
	"encoding/json"
	"strings"
	"testing"
)

func TestParseWebInputsReadsHoldWaitAndLoop(t *testing.T) {
	seq, err := parseWebInputs("2 | Space:0.5 1.6")
	if err != nil {
		t.Fatal(err)
	}
	want := webInputSeq{Loop: 1, Steps: []webInputStep{{Seconds: 2}, {Key: " ", Code: "Space", Seconds: 0.5}, {Seconds: 1.6}}}
	got, _ := json.Marshal(seq)
	exp, _ := json.Marshal(want)
	if string(got) != string(exp) || seq.Loop != 1 {
		t.Fatalf("got %s loop %d", got, seq.Loop)
	}
}

func TestParseWebInputsMapsLetterToKeyCode(t *testing.T) {
	seq, err := parseWebInputs("z:0.1")
	if err != nil {
		t.Fatal(err)
	}
	if seq.Steps[0].Code != "KeyZ" {
		t.Fatalf("got %+v", seq.Steps[0])
	}
}

func TestParseWebInputsRejectsUnknownKey(t *testing.T) {
	if _, err := parseWebInputs("Shift:0.5"); err == nil {
		t.Fatal("want error")
	}
}

func TestParseWebInputsRejectsEmptyLoop(t *testing.T) {
	if _, err := parseWebInputs("1 |"); err == nil {
		t.Fatal("want error")
	}
}

func TestWebInputScriptIsEmptyWithoutSteps(t *testing.T) {
	seq, _ := parseWebInputs("")
	if seq.script() != "" {
		t.Fatal("want no script")
	}
}

func TestResolveWebFrameBudgetAbsentIsNil(t *testing.T) {
	fb, err := resolveWebFrameBudget(json.RawMessage(`{"startupBudget":{"seconds":16,"why":""}}`))
	if err != nil || fb != nil {
		t.Fatalf("got %+v %v", fb, err)
	}
}

func TestResolveWebFrameBudgetReadsFields(t *testing.T) {
	fb, err := resolveWebFrameBudget(json.RawMessage(`{"frameBudget":{"ratio":3.5,"cpu":4,"scenes":["bug"],"inputs":"Space:0.5 1.6","why":""}}`))
	if err != nil {
		t.Fatal(err)
	}
	if fb.Ratio != 3.5 || fb.scenes()[0] != "bug" {
		t.Fatalf("got %+v", fb)
	}
}

func TestResolveWebFrameBudgetAboveDefaultNeedsWhy(t *testing.T) {
	_, err := resolveWebFrameBudget(json.RawMessage(`{"frameBudget":{"ratio":6,"why":""}}`))
	if err == nil || !strings.Contains(err.Error(), "why") {
		t.Fatalf("got %v", err)
	}
}

func TestResolveWebFrameBudgetAboveDefaultPassesWithWhy(t *testing.T) {
	if _, err := resolveWebFrameBudget(json.RawMessage(`{"frameBudget":{"ratio":6,"why":"ボス戦の粒子"}}`)); err != nil {
		t.Fatal(err)
	}
}

func TestResolveWebFrameBudgetRejectsMisspelledField(t *testing.T) {
	if _, err := resolveWebFrameBudget(json.RawMessage(`{"frameBudget":{"ratios":3,"why":""}}`)); err == nil {
		t.Fatal("want error")
	}
}

func TestResolveWebFrameBudgetRejectsBadInputs(t *testing.T) {
	if _, err := resolveWebFrameBudget(json.RawMessage(`{"frameBudget":{"ratio":3,"inputs":"Space:x","why":""}}`)); err == nil {
		t.Fatal("want error")
	}
}

// fakeFrameMeasurer は呼ばれた順を order に残し、基準は refs から・場面は games から順に返す（p95 と中央値は同じ値）。
func fakeFrameMeasurer(order *[]string, refs, games []float64) webFrameMeasurer {
	return func(scene string, _ webPerfOptions, _ webInputSeq) (webFrameSample, error) {
		*order = append(*order, scene)
		if scene == refScene {
			v := refs[0]
			refs = refs[1:]
			return webFrameSample{P95: v, Median: v}, nil
		}
		v := games[0]
		games = games[1:]
		return webFrameSample{P95: v, Median: v}, nil
	}
}

func TestMeasureWebFrameBudgetAlternatesThreePairsPerScene(t *testing.T) {
	var order []string
	fb := webFrameBudget{Ratio: 4, Scenes: []string{"a", "b"}}
	if _, err := measureWebFrameBudget(fb, fakeFrameMeasurer(&order, []float64{10, 10, 10, 10, 10, 10, 10}, []float64{30, 30, 30, 30, 30, 30})); err != nil {
		t.Fatal(err)
	}
	r := refScene
	want := []string{r, "a", r, "a", r, "a", r, "b", r, "b", r, "b", r}
	if strings.Join(order, ",") != strings.Join(want, ",") {
		t.Fatalf("got %q", order)
	}
}

func TestMeasureWebFrameBudgetTakesMedianOfPairRatios(t *testing.T) {
	var order []string
	// 回ごとの比: 60 ÷ 10 = 6・20 ÷ 10 = 2・30 ÷ 10 = 3 → 中央値 3
	rows, err := measureWebFrameBudget(webFrameBudget{Ratio: 4}, fakeFrameMeasurer(&order, []float64{10, 10, 10, 10}, []float64{60, 20, 30}))
	if err != nil {
		t.Fatal(err)
	}
	if rows[0].Ratio != 3 {
		t.Fatalf("got %+v", rows[0])
	}
}

func TestMeasureWebFrameBudgetDividesByMeanOfNeighbourReferences(t *testing.T) {
	var order []string
	rows, err := measureWebFrameBudget(webFrameBudget{Ratio: 4}, fakeFrameMeasurer(&order, []float64{10, 30, 30, 30}, []float64{60, 90, 90}))
	if err != nil {
		t.Fatal(err)
	}
	if rows[0].Ratios[0] != 3 {
		t.Fatalf("got %+v", rows[0])
	}
}

func TestWebFrameGateRedStopsSceneOverRatio(t *testing.T) {
	red := webFrameGateRed(webFrameBudget{Ratio: 4}, []webFrameRow{{Scene: "bug", Ratio: 4.5}, {Scene: "sky", Ratio: 3}})
	if len(red) != 1 || !strings.Contains(red[0], "?bug") {
		t.Fatalf("got %q", red)
	}
}

func TestRunWebFrameGateWithoutBrowserOnlyNotes(t *testing.T) {
	red, note, err := runWebFrameGate(t.TempDir(), webFrameBudget{Ratio: 4}, false)
	if err != nil || len(red) != 0 || note == "" {
		t.Fatalf("got %q %q %v", red, note, err)
	}
}

func TestWebCheckWithoutFrameBudgetSaysNothingAboutFrames(t *testing.T) {
	out, _ := checkFixture(t, nil)
	r, err := runWebCheck(out, false, webMeasureConditions{})
	if err != nil {
		t.Fatal(err)
	}
	for _, line := range append(r.Gate.Red, r.Gate.Notes...) {
		if strings.Contains(line, "1 コマ") {
			t.Fatalf("got %q", line)
		}
	}
}

func TestWebCheckWithFrameBudgetWithoutBrowserOnlyNotes(t *testing.T) {
	out, _ := checkFixture(t, func(b *webBundle) { b.FrameBudget = &webFrameBudget{Ratio: 4} })
	r, err := runWebCheck(out, false, webMeasureConditions{})
	if err != nil {
		t.Fatal(err)
	}
	if !strings.Contains(strings.Join(r.Gate.Notes, "\n"), "frameBudget") {
		t.Fatalf("got %q", r.Gate.Notes)
	}
}

func TestResolveWebFrameBudgetWithoutWebIsNil(t *testing.T) {
	fb, err := resolveWebFrameBudget(nil)
	if err != nil || fb != nil {
		t.Fatalf("got %+v %v", fb, err)
	}
}
