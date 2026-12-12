package main

import (
	"strings"
	"testing"
)

func TestLiveDemoEntryRewritesDevTools(t *testing.T) {
	src := "def main(): Unit \\ IO = App.launchWithDevTools(WebLayer.devTools(), app())\n"
	got, err := liveDemoEntryOf(src)
	if err != nil {
		t.Fatalf("liveDemoEntryOf failed: %v", err)
	}
	if !strings.Contains(got, webEntryLiveDemoCallee) {
		t.Fatalf("expected %s in %q", webEntryLiveDemoCallee, got)
	}
}

func TestParseExportWebArgsWithLiveEditorIsNotDraft(t *testing.T) {
	o, err := parseExportWebArgs([]string{"game", "--with-live-editor", "--game-url", "../../play/demo/index.html"})
	if err != nil {
		t.Fatalf("parseExportWebArgs failed: %v", err)
	}
	if !o.LiveDemo || o.Draft || o.Telemetry {
		t.Fatalf("unexpected flags: LiveDemo=%v Draft=%v Telemetry=%v", o.LiveDemo, o.Draft, o.Telemetry)
	}
	if o.GameURL != "../../play/demo/index.html" {
		t.Fatalf("unexpected GameURL: %q", o.GameURL)
	}
}
