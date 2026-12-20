package main

import (
	"os"
	"path/filepath"
	"strings"
	"testing"
)

const scene3dEntry = `def main(): Unit \ IO = run Game.run() with WebLayer.withProject3d(".")`

func TestTwoDimensionalGameBakesNoShaders(t *testing.T) {
	plan, err := planShaderBake(t.TempDir(), `run Game.run() with WebLayer.withProject(".")`, false)
	if err != nil || plan.Bake {
		t.Fatalf("plan %+v err %v", plan, err)
	}
}

func TestSceneGameBakesFromTheRecord(t *testing.T) {
	game := t.TempDir()
	variants := filepath.Join(game, "web", "shader-variants.json")
	if err := os.MkdirAll(filepath.Dir(variants), 0o755); err != nil {
		t.Fatal(err)
	}
	if err := os.WriteFile(variants, []byte(`{"version": 1}`), 0o644); err != nil {
		t.Fatal(err)
	}
	plan, err := planShaderBake(game, scene3dEntry, false)
	if err != nil || !plan.Bake || plan.Missing || plan.Variants != variants {
		t.Fatalf("plan %+v err %v", plan, err)
	}
}

func TestSceneGameWithoutRecordStops(t *testing.T) {
	_, err := planShaderBake(t.TempDir(), scene3dEntry, false)
	if err == nil || !strings.Contains(err.Error(), "make run") {
		t.Fatalf("err %v", err)
	}
}

func TestDraftSceneGameWithoutRecordBakesTheDefaultSet(t *testing.T) {
	plan, err := planShaderBake(t.TempDir(), scene3dEntry, true)
	if err != nil || !plan.Bake || !plan.Missing {
		t.Fatalf("plan %+v err %v", plan, err)
	}
	if got := draftReasonsOf([]string{"赤"}, plan); len(got) != 2 || got[1] != shaderVariantsMissingReason {
		t.Fatalf("reasons %q", got)
	}
}

func TestRecordShadersBeforeWebCheck(t *testing.T) {
	o, err := parseExportWebArgs([]string{"game", "--record-shaders", "--check"})
	if err != nil || !o.RecordShaders || !o.Check {
		t.Fatalf("options %+v err %v", o, err)
	}
	p := exportWebPaths{Game: t.TempDir()}
	for _, dir := range []string{"test", "web"} {
		if err := os.Mkdir(filepath.Join(p.Game, dir), 0o755); err != nil {
			t.Fatal(err)
		}
	}
	if err := recordWebShaders(p, scene3dEntry, nil); err == nil {
		t.Fatal("missing test accepted")
	}
	if err := os.WriteFile(filepath.Join(p.Game, "test", "TestShaderVariants.flix"), nil, 0o644); err != nil {
		t.Fatal(err)
	}
	if err := recordWebShaders(p, "", nil); err == nil {
		t.Fatal("2D accepted")
	}
	run := func(_ exportWebPaths, path string) error {
		return os.WriteFile(path, []byte(`{"variants":[""]}`), 0o644)
	}
	if err := recordWebShaders(p, scene3dEntry, func(exportWebPaths, string) error { return nil }); err == nil {
		t.Fatal("missing output accepted")
	}
	if err := recordWebShaders(p, scene3dEntry, func(_ exportWebPaths, path string) error {
		return os.WriteFile(path, []byte(`{"variants":[]}`), 0o644)
	}); err == nil {
		t.Fatal("empty variants accepted")
	}
	if err := recordWebShaders(p, scene3dEntry, run); err != nil {
		t.Fatal(err)
	}
	if _, err := planShaderBake(p.Game, scene3dEntry, false); err != nil {
		t.Fatal(err)
	}
	if err := recordWebShaders(p, scene3dEntry, func(exportWebPaths, string) error { return os.ErrInvalid }); err != os.ErrInvalid {
		t.Fatal("test failure ignored")
	}
}
