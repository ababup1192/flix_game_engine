package shape

import (
	"bytes"
	"os"
	"path/filepath"
	"strings"
	"testing"
)

const lampDoc = `{"version": 1, "parts": [
  {"type": "group", "name": "LampA", "children": [
    {"type": "cylinder", "radius": 0.05, "height": 2},
    {"type": "sphere", "radius": 0.2, "at": [0, 2, 0]}]},
  {"type": "group", "name": "LampB", "children": [
    {"type": "sphere", "radius": 0.2, "at": [0, 2, 0]},
    {"type": "cylinder", "radius": 0.05, "height": 2},
    {"type": "marker", "name": "lamp"}]},
  {"type": "tower", "radius": 1, "height": 4}]}`

func TestCombosGroupsTypesWithoutOrder(t *testing.T) {
	got := CountCombos(Combos(check(t, lampDoc).Doc))
	if len(got) != 1 || got[0].Combo != "cylinder + sphere" || got[0].Count != 2 {
		t.Fatalf("got %+v", got)
	}
}

func TestCombosCountsRepeatedTypes(t *testing.T) {
	doc := `{"version": 1, "parts": [{"type": "box", "size": [1, 1, 1]}, {"type": "box", "size": [1, 1, 1]}, {"type": "torus", "radius": 1, "thickness": 0.1}]}`
	got := Combos(check(t, doc).Doc)
	if len(got) != 1 || got[0].Combo != "box×2 + torus" || got[0].Where != "parts" {
		t.Fatalf("got %+v", got)
	}
}

func TestCombosSkipsSingleFinePart(t *testing.T) {
	doc := `{"version": 1, "parts": [{"type": "box", "size": [1, 1, 1]}, {"type": "tower", "radius": 1, "height": 4}]}`
	if got := Combos(check(t, doc).Doc); len(got) != 0 {
		t.Fatalf("got %+v", got)
	}
}

func TestCombosReadsDefs(t *testing.T) {
	doc := `{"version": 1, "defs": {"post": {"type": "group", "children": [
      {"type": "cylinder", "radius": 0.05, "height": 1}, {"type": "sphere", "radius": 0.1}]}}, "parts": []}`
	got := Combos(check(t, doc).Doc)
	if len(got) != 1 || got[0].Where != "defs.post.children" {
		t.Fatalf("got %+v", got)
	}
}

func TestStatsCountsAcrossDocs(t *testing.T) {
	dir := t.TempDir()
	for _, n := range []string{"a", "b"} {
		if err := os.WriteFile(filepath.Join(dir, n+".shape.json"), []byte(lampDoc), 0o644); err != nil {
			t.Fatal(err)
		}
	}
	var out bytes.Buffer
	bad, err := Stats(Options{Inputs: []string{dir}, Cwd: dir}, &out)
	if err != nil || bad != 0 {
		t.Fatalf("bad=%d err=%v", bad, err)
	}
	if !strings.Contains(out.String(), "  4 回  cylinder + sphere") {
		t.Fatalf("out:\n%s", out.String())
	}
}
