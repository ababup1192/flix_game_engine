package main

import (
	"encoding/json"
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
