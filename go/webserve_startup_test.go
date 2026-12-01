package main

import (
	"encoding/json"
	"strings"
	"testing"
)

const startupLineSample = `{"k":"startup","sid":"abcd1234","why":"frames","backend":"webgpu","frames":300,
 "origin":{"openAt":0,"readyAt":300,"tapAt":900,"firstFrameAt":1200,"nowAt":6000},
 "totals":{"cpu":500,"compile":120.5,"query":0,"draw1":0,"upload":10,"await":300,"submit":40},"over100":2,"cpuMax":880.1,"cpuMaxFrame":1,
 "cats":{"createShaderModule":{"n":10,"ms":50,"max":9,"preTapN":0,"preTapMs":0},"getCompilationInfo#wait":{"n":10,"ms":300,"max":80,"preTapN":0,"preTapMs":0}},
 "top":[{"name":"getCompilationInfo#wait","ms":80,"f":1,"at":1300,"len":2400}],"longTasks":[[1200,900]],
 "cols":["f","at","cpu","compile","query","draw1","upload","await","submit","n"],
 "rows":[[0,1000,0,10,0,0,0,0,0,3],[1,1300,880.1,100,0,0,10,300,40,20],[2,1316,5,0,0,0,0,0,0,0]]}`

func TestStartupReportShowsTotalsAndAwaitEstimate(t *testing.T) {
	var rec map[string]any
	if err := json.Unmarshal([]byte(startupLineSample), &rec); err != nil {
		t.Fatal(err)
	}
	got := startupReport(rec)
	for _, want := range []string{"backend=webgpu", "compile=120.5", "最大cpu=880.1@f1", "cpu − await = 585.1 ms", "getCompilationInfo#wait", "len=2400"} {
		if !strings.Contains(got, want) {
			t.Errorf("要約に %q が無い:\n%s", want, got)
		}
	}
}

func TestStartupReportShowsAtTapAndPreTapLongTasks(t *testing.T) {
	var rec map[string]any
	line := `{"k":"startup","sid":"abcd1234","why":"frames","backend":"webgpu","frames":300,
 "origin":{"openAt":0,"readyAt":300,"mainAt":310,"gateAt":1700,"tapAt":2000,"firstFrameAt":2010,"firstPresentAt":2300,"nowAt":6000},
 "atTap":{"gateReached":true,"bootGlb":{"total":3,"parsed":3,"parsing":0,"queued":0,"fellBack":0},"deferredGlb":{"total":5,"arrived":2},"preTapBusyMs":1400},
 "totals":{"cpu":500},"longTasksPreTap":[[320,420]],"longTasks":[[2010,300]]}`
	if err := json.Unmarshal([]byte(line), &rec); err != nil {
		t.Fatal(err)
	}
	got := startupReport(rec)
	for _, want := range []string{"gate=1700", "firstPresent=2300", "最初の present の前で待っていた=true", "起動の glb 全3", "後回しの glb 全5・届いた2", "押す前の忙しさ=1400 ms", "長いタスク・押す前", "長いタスク・押した後"} {
		if !strings.Contains(got, want) {
			t.Errorf("要約に %q が無い:\n%s", want, got)
		}
	}
}

func TestTelemetryOneLineStartup(t *testing.T) {
	var rec map[string]any
	if err := json.Unmarshal([]byte(startupLineSample), &rec); err != nil {
		t.Fatal(err)
	}
	if got := telemetryOneLine(rec); !strings.Contains(got, "startup(frames) webgpu") {
		t.Errorf("startup の 1 行: %s", got)
	}
}
