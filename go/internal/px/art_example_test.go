package px

import (
	"encoding/json"
	"os"
	"path/filepath"
	"strings"
	"testing"
)

// Generate from a copy so the distributed skill directory remains read-only.
func TestTideExample(t *testing.T) {
	src := filepath.Join(engineRoot, "agents-pack", "skills", "pixel-art", "tide")
	dir := t.TempDir()
	if err := os.CopyFS(filepath.Join(dir, "debug", "tide"), os.DirFS(src)); err != nil {
		t.Fatal(err)
	}
	for _, args := range [][]string{
		{"gen", "debug/tide/tide.px.star"},
		{"check", "--gate", "debug/tide/tide.colorgate.json", "debug/tide/tide.sprite.json"},
	} {
		var out, errs strings.Builder
		if code := Run(&out, &errs, engineRoot, dir, args, false); code != 0 {
			t.Fatalf("%v: %d\n%s%s", args, code, out.String(), errs.String())
		}
	}
	data, err := os.ReadFile(filepath.Join(dir, "debug", "tide", "tide.sprite.json"))
	if err != nil {
		t.Fatal(err)
	}
	var doc struct {
		Sprites map[string]struct {
			Frames map[string][]string
			Clips  map[string]struct{ Frames []string }
		}
	}
	if err = json.Unmarshal(data, &doc); err != nil {
		t.Fatal(err)
	}
	for _, name := range []string{"night", "waves", "gleam", "pier", "keeper", "fish", "petal"} {
		sp := doc.Sprites[name]
		clip := sp.Clips["idle"].Frames
		if len(clip) == 0 || (name != "night" && name != "pier" && len(clip) < 2) {
			t.Errorf("missing clip for %s", name)
		}
		for _, f := range clip {
			if len(sp.Frames[f]) == 0 {
				t.Errorf("%s: missing %s", name, f)
			}
		}
	}
}

func TestHanayoiSharedEye(t *testing.T) {
	dir := t.TempDir()
	src := filepath.Join(engineRoot, "examples", "hanayoi")
	if e := os.CopyFS(dir, os.DirFS(src)); e != nil {
		t.Fatal(e)
	}
	const script = "festival.px.star"
	file := filepath.Join(dir, script)
	raw, err := os.ReadFile(file)
	if err != nil {
		t.Fatal(err)
	}
	// 瞬きの前後だけで、通常のテスト時に全40コマを生成せずに済む。
	short := strings.Replace(string(raw), "for i in range(40)", "for i in [0,10,20,40]", 1)
	if err := os.WriteFile(file, []byte(short), 0644); err != nil {
		t.Fatal(err)
	}
	result, e := runStar(dir, script, starOptions{})
	if e != nil {
		t.Fatal(e)
	}
	if len(result.Files) != 1 {
		t.Fatal("expected one sprite doc")
	}
	var doc struct {
		Sprites map[string]struct{ Frames map[string][]string }
	}
	if e = json.Unmarshal(result.Files[0].Data, &doc); e != nil {
		t.Fatal(e)
	}
	f := doc.Sprites["festival"].Frames
	if len(f["f0"]) != 198 || len(f["f0"][89]) != 352 || f["f0"][89][228] != '9' || f["f10"][89][228] == '9' || f["f20"][89][228] != '9' || strings.Join(f["f0"], "") != strings.Join(f["f40"], "") {
		t.Fatal("unexpected highlight or loop boundary")
	}
}
