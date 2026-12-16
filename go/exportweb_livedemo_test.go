package main

import (
	"encoding/json"
	"os"
	"path/filepath"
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

func TestWriteLiveDemoAssetsEmitsDocUrlNameAndDesignSize(t *testing.T) {
	gameDir := t.TempDir()
	outDir := t.TempDir()
	_ = os.MkdirAll(filepath.Join(gameDir, "assets", "a"), 0o755)
	_ = os.MkdirAll(filepath.Join(gameDir, "assets", "b"), 0o755)
	_ = os.WriteFile(filepath.Join(gameDir, "project.json"), []byte(`{
		"title": "Demo Game",
		"designWidth": 816,
		"designHeight": 624,
		"editor": { "live":{"events":{"gameplay:hit":{"icon":"!","label":"Hit","private":"hidden"}},"objects":{"hero":{"label":"Hero","doc":"a"}},"gameKeys":["P"]}, "resources": [
			{"id":"a","pattern":"assets/a/stage.json","title":"ステージA","schema":"assets/stage.schema.json","role":"tuning"},
			{"id":"b","pattern":"assets/b/stage.json","title":"ステージB","schema":"assets/stage.schema.json","role":"tuning"}
		]}
	}`), 0o644)
	_ = os.WriteFile(filepath.Join(gameDir, "assets", "a", "stage.json"), []byte(`{"id":"a"}`), 0o644)
	_ = os.WriteFile(filepath.Join(gameDir, "assets", "b", "stage.json"), []byte(`{"id":"b"}`), 0o644)
	_ = os.WriteFile(filepath.Join(gameDir, "assets", "stage.schema.json"), []byte(`{"sections":{}}`), 0o644)

	var cfg exportConfig
	cfg.ID = "demo"
	cfg.Paths.Game = gameDir
	cfg.Paths.Out = outDir
	cfg.Project.Title = "Demo Game"
	cfg.Project.DesignWidth = 816
	cfg.Project.DesignHeight = 624
	if err := writeLiveDemoAssets(exportWebOptions{LiveDemo: true}, cfg); err != nil {
		t.Fatalf("writeLiveDemoAssets failed: %v", err)
	}
	raw, err := os.ReadFile(filepath.Join(outDir, "demo-manifest.json"))
	if err != nil {
		t.Fatalf("read manifest: %v", err)
	}
	var m liveDemoManifest
	if err := json.Unmarshal(raw, &m); err != nil {
		t.Fatalf("unmarshal manifest: %v", err)
	}
	if m.Meta.DesignWidth != 816 || m.Meta.DesignHeight != 624 {
		t.Fatalf("unexpected design size: %+v", m.Meta)
	}
	if m.Meta.Live.Events["gameplay:hit"].Icon != "!" || m.Meta.Live.Objects["hero"].Doc != "a" || strings.Join(m.Meta.Live.GameKeys, ",") != "P" || strings.Contains(string(raw), "hidden") {
		t.Fatal("editor.live export", string(raw))
	}
	if len(m.Docs) != 2 {
		t.Fatalf("expected 2 docs, got %d", len(m.Docs))
	}
	if m.Docs[0].Name != "ステージA" || m.Docs[0].DocURL != "./docs/assets/a/stage.json" || m.Docs[1].DocURL != "./docs/assets/b/stage.json" {
		t.Fatalf("unexpected doc entries: %+v", m.Docs)
	}
}

func TestLiveDemoTemplateDefaults(t *testing.T) {
	paths, err := filepath.Glob("../templates/*/project.json")
	if err != nil || len(paths) == 0 {
		t.Fatal("templates", err)
	}
	for _, path := range paths {
		game := filepath.Dir(path)
		t.Run(filepath.Base(game), func(t *testing.T) {
			var cfg exportConfig
			cfg.Paths.Game = game
			cfg.Paths.Out = t.TempDir()
			if err := writeLiveDemoAssets(exportWebOptions{LiveDemo: true}, cfg); err != nil {
				t.Fatal(err)
			}
			raw, err := os.ReadFile(filepath.Join(cfg.Paths.Out, "demo-manifest.json"))
			if err != nil {
				t.Fatal(err)
			}
			var m liveDemoManifest
			if err := json.Unmarshal(raw, &m); err != nil {
				t.Fatal(err)
			}
			for _, id := range []string{"move:start", "move:stop"} {
				if m.Meta.Live.Events[id].Icon == "" {
					t.Error("missing event", id)
				}
			}
			if m.Meta.Live.Objects["text"].Label == "" {
				t.Error("missing text target")
			}
			for _, doc := range m.Docs {
				if doc.ID == "keys" && doc.SchemaURL != "" {
					return
				}
			}
			t.Error("missing key bindings or schema")
		})
	}
}
