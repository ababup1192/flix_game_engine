package snd

import (
	"os"
	"path/filepath"
	"strings"
	"testing"
)

const projectBefore = `{
  "version": 1,
  "// glyphs": "括弧 ] を含む注釈",
  "sounds": [
    {"name": "se_blip", "path": "atelier/sfx/se_blip.wav", "looping": false},
    {"name": "bgm_field", "path": "assets/own.wav", "looping": true}
  ],
  "shots": ["title"]
}
`

func TestInsertSoundsAppendsOnlyNewLines(t *testing.T) {
	got, added, err := insertSounds(projectBefore, []soundEntry{
		{Name: "se_blip", Path: "atelier/sfx/se_blip.wav"},
		{Name: "se_ok", Path: "atelier/sfx/se_ok.wav"},
		{Name: "bgm_town", Path: "atelier/bgm/bgm_town.wav", Looping: true},
	})
	if err != nil {
		t.Fatal(err)
	}
	want := strings.Replace(projectBefore, "true}\n  ]", "true},\n    {\"name\": \"se_ok\", \"path\": \"atelier/sfx/se_ok.wav\", \"looping\": false},\n    {\"name\": \"bgm_town\", \"path\": \"atelier/bgm/bgm_town.wav\", \"looping\": true}\n  ]", 1)
	if got != want {
		t.Fatalf("got:\n%s\nwant:\n%s", got, want)
	}
	if strings.Join(added, ",") != "se_ok,bgm_town" {
		t.Fatalf("added %v", added)
	}
}

func TestInsertSoundsNoopWhenAllPresent(t *testing.T) {
	got, added, err := insertSounds(projectBefore, []soundEntry{{Name: "bgm_field", Path: "atelier/bgm/bgm_field.wav", Looping: true}})
	if err != nil || got != projectBefore || len(added) != 0 {
		t.Fatalf("変わってはいけない: %v %v", err, added)
	}
}

func TestInsertSoundsIntoEmptyArray(t *testing.T) {
	got, _, err := insertSounds("{\n  \"sounds\": [],\n  \"a\": 1\n}\n", []soundEntry{{Name: "se_a", Path: "atelier/sfx/se_a.wav"}})
	if err != nil {
		t.Fatal(err)
	}
	want := "{\n  \"sounds\": [\n    {\"name\": \"se_a\", \"path\": \"atelier/sfx/se_a.wav\", \"looping\": false}\n  ],\n  \"a\": 1\n}\n"
	if got != want {
		t.Fatalf("got:\n%s", got)
	}
}

func TestInsertSoundsFailsWithoutSoundsKey(t *testing.T) {
	if _, _, err := insertSounds(`{"version": 1}`, []soundEntry{{Name: "x"}}); err == nil {
		t.Fatal("sounds が無ければ止める")
	}
}

func TestSoundOfTakesNameFromTarget(t *testing.T) {
	e := soundOf(&spec{Target: "//atelier/bgm/bgm_field.wav", Kind: "bgm"})
	if e.Name != "bgm_field" || e.Path != "atelier/bgm/bgm_field.wav" || !e.Looping {
		t.Fatalf("%+v", e)
	}
}

func TestDiffSoundsReportsBothSides(t *testing.T) {
	dir := t.TempDir()
	os.MkdirAll(filepath.Join(dir, "src"), 0o755)
	os.WriteFile(filepath.Join(dir, "project.json"), []byte(projectBefore), 0o644)
	os.WriteFile(filepath.Join(dir, "src", "Sound.flix"), []byte("pub def seName(se: Se): String = match se {\n  case Se.Blip => \"se_blip\"\n  case Se.Ok   => \"se_ok\"\n}\n"), 0o644)
	d, ok, err := diffSounds(dir)
	if err != nil || !ok {
		t.Fatal(err, ok)
	}
	if strings.Join(d.OnlyFlix, ",") != "se_ok" || strings.Join(d.OnlySounds, ",") != "bgm_field" {
		t.Fatalf("%+v", d)
	}
	if !strings.Contains(d.text(), "se_ok") || !strings.Contains(d.text(), "bgm_field") {
		t.Fatal(d.text())
	}
}

func TestDiffSoundsSkipsWithoutSoundFlix(t *testing.T) {
	if _, ok, _ := diffSounds(t.TempDir()); ok {
		t.Fatal("Sound.flix が無ければ比べない")
	}
}

func TestInsertSoundsKeepsLabelOfExistingEntries(t *testing.T) {
	before := strings.Replace(projectBefore, `"looping": false}`, `"looping": false, "label": "ぴこ"}`, 1)
	got, _, err := insertSounds(before, []soundEntry{{Name: "se_ok", Path: "atelier/sfx/se_ok.wav"}})
	if err != nil {
		t.Fatal(err)
	}
	if !strings.Contains(got, `"label": "ぴこ"`) {
		t.Fatalf("label が落ちた:\n%s", got)
	}
}
