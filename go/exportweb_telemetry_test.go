package main

import (
	"os"
	"path/filepath"
	"strings"
	"testing"
)

func TestTelemetryEntryReplacesDevToolsCallOnce(t *testing.T) {
	for _, callee := range webEntryCallees {
		entry := "// " + callee + " を使う\nApp.launchWithDevTools(" + callee + ", app)\n"
		got, err := telemetryEntryOf(entry)
		if err != nil {
			t.Fatalf("%s: %v", callee, err)
		}
		if !strings.Contains(got, "App.launchWithDevTools(WebLayer.devToolsTelemetry(), app)") || !strings.HasPrefix(got, "// "+callee) {
			t.Errorf("%s: コードだけを替え、コメントは残すはず: %q", callee, got)
		}
	}
}

func TestTelemetryEntryStopsWhenNotExactlyOne(t *testing.T) {
	for name, entry := range map[string]string{
		"0 回":        "App.launchWithDevTools(myTools(), app)\n",
		"2 回":        "a(WebLayer.devTools())\nb(App.DevTools.none())\n",
		"同じ呼び先が 2 回": "a(App.DevTools.none()) b(App.DevTools.none())\n",
		"コメントだけ":     "// WebLayer.devTools() を使う\n",
	} {
		if _, err := telemetryEntryOf(entry); err == nil || !strings.Contains(err.Error(), "ちょうど 1 つ") {
			t.Errorf("%s: 止めて直し方を出すはず: %v", name, err)
		}
	}
}

func TestUseTelemetryEntryRewritesOnlyWorkCopy(t *testing.T) {
	game, work := t.TempDir(), t.TempDir()
	src := "App.launchWithDevTools(WebLayer.devTools(), app)\n"
	os.MkdirAll(filepath.Join(game, "web"), 0o755)
	os.MkdirAll(filepath.Join(work, "src"), 0o755)
	os.WriteFile(filepath.Join(game, "web", "WebMain.flix"), []byte(src), 0o644)
	os.WriteFile(filepath.Join(work, "src", "WebMain.flix"), []byte(src), 0o644)
	if err := useTelemetryEntry(exportWebPaths{Game: game, Project: work}); err != nil {
		t.Fatal(err)
	}
	after, _ := os.ReadFile(filepath.Join(game, "web", "WebMain.flix"))
	if string(after) != src {
		t.Error("ゲームのフォルダの WebMain は触らないはず")
	}
	copy, _ := os.ReadFile(filepath.Join(work, "src", "WebMain.flix"))
	if !strings.Contains(string(copy), "devToolsTelemetry()") {
		t.Errorf("作業フォルダの写しだけ替えるはず: %s", copy)
	}
}

func TestParseExportWebArgsTelemetryImpliesDraft(t *testing.T) {
	o, err := parseExportWebArgs([]string{"game", "--telemetry"})
	if err != nil || !o.Telemetry || !o.Draft {
		t.Errorf("--telemetry は --draft を含むはず: %+v %v", o, err)
	}
}

func TestStampWebIndexWithTelemetryAddsScriptAndEarlyCatcher(t *testing.T) {
	got, err := stampWebIndexWith(stampTestHTML, "abc123", nil, "function fgePageSwitches() {}\n", "", true)
	if err != nil {
		t.Fatal(err)
	}
	if !strings.Contains(got, `["wasm-gc-runtime.js", "fge-web.js", "fge-telemetry.js"]`) {
		t.Errorf("起動役が fge-telemetry.js も読むはず: %s", got)
	}
	if strings.Index(got, "fgeTelemetryEarly") > strings.Index(got, "fgeBootVersion = ") || strings.Index(got, "function fgePageSwitches") > strings.Index(got, "fgeTelemetryEarly") {
		t.Error("誤りの受け皿は旗の読み手の後・版の確かめの前に置くはず")
	}
	plain, err := stampWebIndex(stampTestHTML, "abc123", nil, "function fgePageSwitches() {}\n", "")
	if err != nil {
		t.Fatal(err)
	}
	if strings.Contains(plain, "telemetry") {
		t.Error("出す版の頁に telemetry の字は入らないはず")
	}
}

func TestWebPreloadsAddTelemetryOnlyForTelemetryBundle(t *testing.T) {
	for _, p := range webPreloads(webBundle{}) {
		if p.Path == webTelemetrySource {
			t.Error("出す版の preload に fge-telemetry.js は入らないはず")
		}
	}
	found := false
	for _, p := range webPreloads(webBundle{Telemetry: true}) {
		found = found || p.Path == webTelemetrySource
	}
	if !found {
		t.Error("telemetry の束は fge-telemetry.js を preload するはず")
	}
}

func TestDraftReasonsWithTelemetry(t *testing.T) {
	got := draftReasonsWith(nil, shaderBakePlan{}, true)
	if len(got) != 1 || got[0] != telemetryDraftReason {
		t.Errorf("telemetry の理由が 1 つ付くはず: %v", got)
	}
	if got := draftReasonsWith([]string{"赤"}, shaderBakePlan{}, false); len(got) != 1 {
		t.Errorf("telemetry でなければ付かないはず: %v", got)
	}
}

func TestWebDraftAdviceSeparatesTelemetry(t *testing.T) {
	if got := webDraftAdvice(&webBundle{Telemetry: true}); !strings.Contains(got, "--telemetry を付けずに") {
		t.Errorf("telemetry の束は出す版の書き方を案内するはず: %s", got)
	}
	if got := webDraftAdvice(&webBundle{}); !strings.Contains(got, "--draft を付けずに") {
		t.Errorf("ふつうの draft は今の文のはず: %s", got)
	}
}
