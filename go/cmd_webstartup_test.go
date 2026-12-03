package main

import (
	"encoding/json"
	"fmt"
	"strings"
	"testing"
)

func TestParseWebStartupArgs(t *testing.T) {
	o, err := parseWebStartupArgs([]string{"out", "--tap", "1.5", "--cpu", "4", "--backend", "webgl2", "--runs", "2", "--dev", "tapfirst"})
	if err != nil {
		t.Fatal(err)
	}
	if o.Dir != "out" || o.Tap != "1.5" || o.Backend != "webgl2" || o.Runs != 2 || o.Dev != "tapfirst" {
		t.Errorf("読み違い: %+v", o)
	}
	for _, bad := range [][]string{{"out", "--tap", "later"}, {"out", "--backend", "gl"}, {"out", "--runs", "0"}, {}} {
		if _, err := parseWebStartupArgs(bad); err == nil {
			t.Errorf("誤りになるはずの引数が通った: %v", bad)
		}
	}
}

func TestWebStartupOfSplitsLongTasksAtTap(t *testing.T) {
	var raw webStartupRaw
	text := `{"boot":{"readyAt":300,"mainAt":310,"gateAt":1700,"tapAt":2000,"tapEventAt":1990,"firstFrameAt":2020,"firstPresentAt":2400,"atTap":{"gateReached":true}},
	 "lt":[[320,420],[800,60],[2010,300],[6000,90]],"cons":{"err":0,"warn":1,"glbMain":1},"tapNext":2030,"backend":"webgpu","fellBack":1}`
	if err := json.Unmarshal([]byte(text), &raw); err != nil {
		t.Fatal(err)
	}
	r := webStartupOf(raw, "ready")
	if r.TapToPresentMs != 410 || r.TapToNextMs != 40 {
		t.Errorf("押してからの数: present=%v next=%v", r.TapToPresentMs, r.TapToNextMs)
	}
	if r.PreTapLongCount != 2 || r.PreTapBusyMs != 480 || r.PreTapLongMax != 420 {
		t.Errorf("押す前の longtask: %+v", r)
	}
	if r.PostTap3sBusyMs != 300 {
		t.Errorf("押した後 3 秒の longtask は押した後 3 秒の分だけ: %v", r.PostTap3sBusyMs)
	}
	if r.GateMinusTapMs == nil || *r.GateMinusTapMs != -290 || r.GateWaitMs != 290 {
		t.Errorf("最初の present の前の待ち: %v wait=%v", r.GateMinusTapMs, r.GateWaitMs)
	}
	if r.GlbMainFallbacks != 1 || r.GlbFellBack != 1 {
		t.Errorf("上限越え: %+v", r)
	}
}

func webStartupRunOf(t *testing.T, text string) webStartupRun {
	t.Helper()
	var r webStartupRun
	if err := json.Unmarshal([]byte(text), &r); err != nil {
		t.Fatal(err)
	}
	return r
}

// 期待の文は、python 版の門（bin/web-startup-check.sh にあった判定）に同じ入力を通して出た全文。
func TestWebStartupCheckReport(t *testing.T) {
	mk := func(gate, backend, phase string, tp int, glb int, perr, errs string) string {
		return fmt.Sprintf(`{"backend":%q,"tapToPresentMs":%d,"gateMinusTapMs":%s,"glbMainFallbacks":%d,"phaseBeforeTap":%q,"pageError":%q,"consoleErrorTexts":%s}`,
			backend, tp, gate, glb, phase, perr, errs)
	}
	good := func() (string, string, string) {
		return mk("-290", "webgpu", "ready", 410, 0, "", `["WebFs fail-open: a","scene3d: b"]`),
			mk("100", "webgpu", "ready", 380, 0, "", `[]`),
			mk("120", "webgpu", "ready", 500, 0, "", `[]`)
	}
	w, r, tf := good()
	text, ok := webStartupCheckReport("t", "webgpu", webStartupRunOf(t, w), webStartupRunOf(t, r), webStartupRunOf(t, tf))
	if !ok || text != "[web-startup] t webgpu: 押す前 410 ms・すぐ押す 380 ms・tapfirst 500 ms（押して→最初の絵・CPU 1 倍・誤り 0）\n" {
		t.Errorf("通る場合: %v %q", ok, text)
	}

	w = mk("50", "webgl2", "loading", 0, 3, "boom", `["other thing"]`)
	tf = mk("-5", "webgpu", "ready", 500, 0, strings.Repeat("あ", 250), `["x","y"]`)
	text, ok = webStartupCheckReport("t", "webgpu", webStartupRunOf(t, w), webStartupRunOf(t, r), webStartupRunOf(t, tf))
	want := "[web-startup] t webgpu: NG\n" +
		"  waiting: 頁に誤りが出た: boom\n" +
		"  waiting: console.error 1 件: other thing\n" +
		"  waiting: 押した後に最初の絵が出ていない\n" +
		"  waiting: webgpu で描いたと名乗っていない（webgl2）\n" +
		"  tapfirst: 頁に誤りが出た: " + strings.Repeat("あ", 200) + "\n" +
		"  tapfirst: console.error 2 件: x\n" +
		"  waiting: 起動の glb の上限越え（メインで解く）が 3 件\n" +
		"  waiting: 押す直前の起動画面の字が ready でない（loading）\n" +
		"  waiting: 押す前に最初の present の前へ着いていない\n" +
		"  tapfirst: 押す前に最初の present の前へ着いた（今の順の頁ではない）\n"
	if ok || text != want {
		t.Errorf("止める場合: %v\n%s", ok, text)
	}

	w, r, tf = good()
	w = strings.Replace(w, `"gateMinusTapMs":-290`, `"gateMinusTapMs":null`, 1)
	text, ok = webStartupCheckReport("t", "webgpu", webStartupRunOf(t, w), webStartupRunOf(t, r), webStartupRunOf(t, tf))
	if ok || text != "[web-startup] t webgpu: NG\n  waiting: 押す前に最初の present の前へ着いていない\n" {
		t.Errorf("gateMinusTapMs が null: %v %q", ok, text)
	}
}
