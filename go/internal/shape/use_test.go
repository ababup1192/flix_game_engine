package shape

import (
	"os"
	"path/filepath"
	"strings"
	"testing"
)

func writeShapes(t *testing.T, files map[string]string) string {
	t.Helper()
	dir := t.TempDir()
	for name, body := range files {
		p := filepath.Join(dir, name)
		if err := os.MkdirAll(filepath.Dir(p), 0o755); err != nil {
			t.Fatal(err)
		}
		if err := os.WriteFile(p, []byte(body), 0o644); err != nil {
			t.Fatal(err)
		}
	}
	return dir
}

const propsFile = `{"version":1,
 "materials":{"knob":{"color":"#ff0000"}},
 "defs":{"knob":{"type":"sphere","radius":0.1,"material":"knob"},
         "pair":{"type":"group","children":[{"type":"use","def":"knob"},{"type":"use","def":"knob","at":[0.3,0,0]}]}},
 "parts":[{"type":"box","size":[1,1,1]}]}`

func checkIn(t *testing.T, dir, name string) Checked {
	t.Helper()
	ck, err := CheckFile(filepath.Join(dir, name))
	if err != nil {
		t.Fatal(err)
	}
	return ck
}

func TestUseFromAnotherFileCopiesTheDefUnderItsPath(t *testing.T) {
	dir := writeShapes(t, map[string]string{
		"props/knobs.shape.json": propsFile,
		"a.shape.json":           `{"version":1,"parts":[{"type":"use","def":"props/knobs.shape.json#knob"}]}`,
	})
	ck := checkIn(t, dir, "a.shape.json")
	defs, _ := ck.Doc["defs"].(map[string]any)
	if _, ok := defs["props/knobs.shape.json#knob"]; !ok || len(ck.Errors) != 0 {
		t.Fatalf("defs %v 誤り %q", defs, issues(ck.Errors))
	}
}

func TestUsedDefCallsItsOwnFilesDefsByFullName(t *testing.T) {
	dir := writeShapes(t, map[string]string{
		"props/knobs.shape.json": propsFile,
		"a.shape.json":           `{"version":1,"parts":[{"type":"use","def":"props/knobs.shape.json#pair"}]}`,
	})
	ck := checkIn(t, dir, "a.shape.json")
	pair := ck.Doc["defs"].(map[string]any)["props/knobs.shape.json#pair"].(map[string]any)
	inner := pair["children"].([]any)[0].(map[string]any)
	if inner["def"] != "props/knobs.shape.json#knob" {
		t.Fatalf("中の use: %v", inner)
	}
}

func TestUseWithoutNameTakesTheWholeFileAsGroup(t *testing.T) {
	dir := writeShapes(t, map[string]string{
		"props/knobs.shape.json": propsFile,
		"a.shape.json":           `{"version":1,"parts":[{"type":"use","def":"props/knobs.shape.json"}]}`,
	})
	ck := checkIn(t, dir, "a.shape.json")
	whole := ck.Doc["defs"].(map[string]any)["props/knobs.shape.json"].(map[string]any)
	if whole["type"] != "group" || len(whole["children"].([]any)) != 1 {
		t.Fatalf("ファイル全体: %v", whole)
	}
}

func TestUsedFileMaterialsAreAdded(t *testing.T) {
	dir := writeShapes(t, map[string]string{
		"props/knobs.shape.json": propsFile,
		"a.shape.json":           `{"version":1,"parts":[{"type":"use","def":"props/knobs.shape.json#knob"}]}`,
	})
	ck := checkIn(t, dir, "a.shape.json")
	if _, ok := ck.Doc["materials"].(map[string]any)["knob"]; !ok {
		t.Fatalf("materials: %v", ck.Doc["materials"])
	}
}

func TestUseOfMissingNameSuggestsAndDropsThePart(t *testing.T) {
	dir := writeShapes(t, map[string]string{
		"props/knobs.shape.json": propsFile,
		"a.shape.json":           `{"version":1,"parts":[{"type":"use","def":"props/knobs.shape.json#knb"},{"type":"box","size":[1,1,1]}]}`,
	})
	ck := checkIn(t, dir, "a.shape.json")
	if got := issues(ck.Errors); !strings.Contains(got, "parts[0].def: 'props/knobs.shape.json' の defs に 'knb' が無い") || !strings.Contains(got, "knob") {
		t.Fatalf("誤り: %q", got)
	}
	if n := len(ck.Doc["parts"].([]any)); n != 1 {
		t.Fatalf("残った部品 %d", n)
	}
}

func TestUseOfMissingFileIsAnError(t *testing.T) {
	dir := writeShapes(t, map[string]string{"a.shape.json": `{"version":1,"parts":[{"type":"use","def":"nope.shape.json#x"}]}`})
	ck := checkIn(t, dir, "a.shape.json")
	if got := issues(ck.Errors); !strings.Contains(got, "parts[0].def: 'nope.shape.json' が読めない") {
		t.Fatalf("誤り: %q", got)
	}
}

func TestUseLoopIsAnError(t *testing.T) {
	dir := writeShapes(t, map[string]string{
		"a.shape.json": `{"version":1,"parts":[{"type":"use","def":"b.shape.json"}]}`,
		"b.shape.json": `{"version":1,"parts":[{"type":"use","def":"a.shape.json"}]}`,
	})
	ck := checkIn(t, dir, "a.shape.json")
	if got := issues(ck.Errors); !strings.Contains(got, "自分を呼び返している") {
		t.Fatalf("誤り: %q", got)
	}
}

func TestEditingUsedFileChangesTheHash(t *testing.T) {
	dir := writeShapes(t, map[string]string{
		"props/knobs.shape.json": propsFile,
		"a.shape.json":           `{"version":1,"parts":[{"type":"use","def":"props/knobs.shape.json#knob"}]}`,
	})
	before := DocHash(checkIn(t, dir, "a.shape.json").Doc)
	edited := strings.Replace(propsFile, `"radius":0.1`, `"radius":0.2`, 1)
	if err := os.WriteFile(filepath.Join(dir, "props/knobs.shape.json"), []byte(edited), 0o644); err != nil {
		t.Fatal(err)
	}
	if DocHash(checkIn(t, dir, "a.shape.json").Doc) == before {
		t.Fatal("呼ばれたファイルを直してもハッシュが変わらない")
	}
}
