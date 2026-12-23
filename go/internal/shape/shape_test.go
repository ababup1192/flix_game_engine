package shape

import (
	"bytes"
	"encoding/json"
	"errors"
	"os"
	"os/exec"
	"path/filepath"
	"strings"
	"testing"
)

func check(t *testing.T, doc string) Checked {
	t.Helper()
	s, err := LoadSchema(schemaJSON)
	if err != nil {
		t.Fatal(err)
	}
	var v any
	if err := json.Unmarshal([]byte(doc), &v); err != nil {
		t.Fatal(err)
	}
	return s.Check(v)
}

func issues(is []Issue) string {
	var ss []string
	for _, i := range is {
		ss = append(ss, i.String())
	}
	return strings.Join(ss, "\n")
}

func part(t *testing.T, ck Checked, i int) map[string]any {
	t.Helper()
	parts, _ := ck.Doc["parts"].([]any)
	if i >= len(parts) {
		t.Fatalf("parts[%d] が無い（%d 個）", i, len(parts))
	}
	return parts[i].(map[string]any)
}

func TestEmbeddedSchemaIsTheDocsSchema(t *testing.T) {
	docs, err := os.ReadFile("../../../docs/shape.schema.json")
	if err != nil {
		t.Fatal(err)
	}
	if !bytes.Equal(docs, schemaJSON) {
		t.Fatal("go/internal/shape/shape.schema.json が docs/shape.schema.json とずれている: cp docs/shape.schema.json go/internal/shape/")
	}
}

func TestWrongTypeIsReportedWithPlace(t *testing.T) {
	ck := check(t, `{"version":1,"parts":[{"type":"box","size":[1,1,1]},{"type":"sphere","radius":"big"}]}`)
	if got := issues(ck.Errors); got != `parts[1].radius: 数 にする: "big"` {
		t.Fatalf("誤り: %q", got)
	}
}

func TestPartWithErrorIsDroppedAndOthersKept(t *testing.T) {
	ck := check(t, `{"version":1,"parts":[{"type":"box","size":[1,1,1]},{"type":"sphere","radius":"big"},{"type":"quad","size":[1,2]}]}`)
	parts := ck.Doc["parts"].([]any)
	if len(parts) != 2 || parts[1].(map[string]any)["type"] != "quad" {
		t.Fatalf("残った部品: %v", parts)
	}
}

func TestMissingRequiredFieldNamesTheField(t *testing.T) {
	ck := check(t, `{"version":1,"parts":[{"type":"box"}]}`)
	if got := issues(ck.Errors); got != "parts[0].size: 要る" {
		t.Fatalf("誤り: %q", got)
	}
}

func TestUnknownTypeSuggestsNearName(t *testing.T) {
	ck := check(t, `{"version":1,"parts":[{"type":"spere","radius":1}]}`)
	if got := issues(ck.Errors); !strings.Contains(got, "parts[0]: type 'spere' は無い") || !strings.Contains(got, "sphere") {
		t.Fatalf("誤り: %q", got)
	}
}

func TestBelowMinimumIsAnError(t *testing.T) {
	ck := check(t, `{"version":1,"parts":[{"type":"group","children":[{"type":"cylinder","radius":1,"height":1,"segments":2}]}]}`)
	if got := issues(ck.Errors); got != "parts[0].children[0].segments: 2 は 3 以上にする" {
		t.Fatalf("誤り: %q", got)
	}
}

func TestUnknownFieldIsAWarningWithSuggestion(t *testing.T) {
	ck := check(t, `{"version":1,"parts":[{"type":"box","size":[1,1,1],"bevl":0.1}]}`)
	if len(ck.Errors) != 0 || !strings.Contains(issues(ck.Warnings), "parts[0].bevl: 知らない欄を読み飛ばした（もしかして: bevel") {
		t.Fatalf("誤り %q / 注意 %q", issues(ck.Errors), issues(ck.Warnings))
	}
}

func TestNoteIsAllowedAnywhere(t *testing.T) {
	ck := check(t, `{"version":1,"note":"x","parts":[{"type":"box","size":[1,1,1],"note":"y"}]}`)
	if len(ck.Warnings)+len(ck.Errors) != 0 {
		t.Fatalf("%q %q", issues(ck.Errors), issues(ck.Warnings))
	}
}

func TestDefaultsAreFilledOnParts(t *testing.T) {
	ck := check(t, `{"version":1,"parts":[{"type":"cylinder","radius":1,"height":2}]}`)
	if got := part(t, ck, 0)["segments"]; got != 16.0 {
		t.Fatalf("segments: %v", got)
	}
}

func TestDefaultsAreFilledInsideNestedDefaults(t *testing.T) {
	ck := check(t, `{"version":1,"parts":[{"type":"tower","radius":2,"height":6}]}`)
	roof := part(t, ck, 0)["roof"].(map[string]any)
	if roof["style"] != "cone" || roof["overhang"] != 0.35 {
		t.Fatalf("roof: %v", roof)
	}
}

func TestDefaultsAreFilledInsidePathBranch(t *testing.T) {
	ck := check(t, `{"version":1,"parts":[{"type":"sweep","path":{"catenary":{"from":[0,0,0],"to":[1,0,0]}}}]}`)
	cat := part(t, ck, 0)["path"].(map[string]any)["catenary"].(map[string]any)
	if cat["points"] != 16.0 || cat["sag"] != 0.0 {
		t.Fatalf("catenary: %v", cat)
	}
}

func TestRepeatWithAlongAndCountTakesAlongBranch(t *testing.T) {
	ck := check(t, `{"version":1,"parts":[{"type":"box","size":[1,1,1],"repeat":{"along":[[0,0,0],[1,0,0]],"count":3}}]}`)
	rep := part(t, ck, 0)["repeat"].(map[string]any)
	if _, hasStep := rep["step"]; hasStep || rep["follow"] != false {
		t.Fatalf("repeat: %v", rep)
	}
}

func TestDocHashIgnoresKeyOrderAndWrittenDefaults(t *testing.T) {
	a := check(t, `{"version":1,"parts":[{"type":"box","size":[1,1,1]}]}`)
	b := check(t, `{"parts":[{"bevel":0,"size":[1,1,1],"type":"box","bevel_segments":2}],"version":1}`)
	if DocHash(a.Doc) != DocHash(b.Doc) {
		t.Fatal("同じ形のハッシュが違う")
	}
}

func TestDocHashChangesWithValue(t *testing.T) {
	a := check(t, `{"version":1,"parts":[{"type":"box","size":[1,1,1]}]}`)
	b := check(t, `{"version":1,"parts":[{"type":"box","size":[1,1,2]}]}`)
	if DocHash(a.Doc) == DocHash(b.Doc) {
		t.Fatal("違う形のハッシュが同じ")
	}
}

func noBlenderOptions(t *testing.T) Options {
	places := blenderPlaces
	blenderPlaces = func() []string { return nil }
	t.Cleanup(func() { blenderPlaces = places })
	return Options{
		Getenv:   func(string) string { return "" },
		LookPath: func(string) (string, error) { return "", exec.ErrNotFound },
		Cwd:      t.TempDir(),
	}
}

func TestFindBlenderFailsWithoutAnySource(t *testing.T) {
	if _, err := FindBlender(noBlenderOptions(t)); !errors.Is(err, ErrNoBlender) {
		t.Fatalf("err: %v", err)
	}
}

func TestRunWithoutBlenderSaysHowToInstall(t *testing.T) {
	o := noBlenderOptions(t)
	f := filepath.Join(o.Cwd, "a.shape.json")
	if err := os.WriteFile(f, []byte(`{"version":1,"parts":[]}`), 0o644); err != nil {
		t.Fatal(err)
	}
	o.Inputs = []string{f}
	_, err := Run(o, &bytes.Buffer{})
	if err == nil || !strings.Contains(err.Error(), "devbox add blender@5.2.3") {
		t.Fatalf("err: %v", err)
	}
}

func TestCheckOnlyRunsWithoutBlender(t *testing.T) {
	o := noBlenderOptions(t)
	f := filepath.Join(o.Cwd, "a.shape.json")
	if err := os.WriteFile(f, []byte(`{"version":1,"parts":[{"type":"box"}]}`), 0o644); err != nil {
		t.Fatal(err)
	}
	o.Inputs, o.CheckOnly = []string{f}, true
	var out bytes.Buffer
	n, err := Run(o, &out)
	if err != nil || n != 1 || !strings.Contains(out.String(), "parts[0].size: 要る") {
		t.Fatalf("n=%d err=%v out=%q", n, err, out.String())
	}
}

func TestFindBlenderUsesDevboxAbove(t *testing.T) {
	o := noBlenderOptions(t)
	bin := filepath.Join(o.Cwd, ".devbox", "nix", "profile", "default", "bin")
	if err := os.MkdirAll(bin, 0o755); err != nil {
		t.Fatal(err)
	}
	if err := os.WriteFile(filepath.Join(bin, "blender"), nil, 0o755); err != nil {
		t.Fatal(err)
	}
	o.Cwd = filepath.Join(o.Cwd, "sub")
	if got, err := FindBlender(o); err != nil || got != filepath.Join(bin, "blender") {
		t.Fatalf("got %q err %v", got, err)
	}
}

func TestOtherBlenderVersionStops(t *testing.T) {
	if err := CheckVersion("4.5.1", func(string) string { return "" }); err == nil {
		t.Fatal("4.5.1 で止まらない")
	}
}

func TestAnyVersionSwitchLetsOtherVersionThrough(t *testing.T) {
	env := func(k string) string {
		if k == "FGE_BLENDER_ANY" {
			return "1"
		}
		return ""
	}
	if err := CheckVersion("4.5.1", env); err != nil {
		t.Fatal(err)
	}
}

func TestDirsInsideGameUseAssetsModelsAndBuildShapes(t *testing.T) {
	glb, rep := Dirs("/g/assets/shapes/house.shape.json", Options{})
	if glb != "/g/assets/models" || rep != "/g/build/shapes" {
		t.Fatalf("%s %s", glb, rep)
	}
}

// FGE_SHAPE_BLENDER_TEST=1 の時だけ流す（CI に Blender は無い）。
func TestBuildWritesStampIntoGLBAndReport(t *testing.T) {
	if os.Getenv("FGE_SHAPE_BLENDER_TEST") != "1" {
		t.Skip("FGE_SHAPE_BLENDER_TEST=1 と Blender（FGE_BLENDER か PATH）で流す")
	}
	dir := t.TempDir()
	f := filepath.Join(dir, "crate.shape.json")
	if err := os.WriteFile(f, []byte(`{"version":1,"parts":[{"type":"box","name":"Crate","size":[1,1,1],"collider":"box"}]}`), 0o644); err != nil {
		t.Fatal(err)
	}
	o := Options{Inputs: []string{f}, NoRender: true, Getenv: os.Getenv, LookPath: exec.LookPath, Cwd: dir}
	if n, err := Run(o, &bytes.Buffer{}); err != nil || n != 0 {
		t.Fatalf("n=%d err=%v", n, err)
	}
	got, err := AssetExtras(filepath.Join(dir, "out", "crate.glb"), ExtrasKey)
	if err != nil {
		t.Fatal(err)
	}
	m, _ := got.(map[string]any)
	if m["script"] != ScriptHash() {
		t.Fatalf("asset.extras.fgeShape: %v", got)
	}
}

func TestGearLeavesRadiusForScriptToDeriveFromPitch(t *testing.T) {
	ck := check(t, `{"version":1,"parts":[{"type":"gear","teeth":16}]}`)
	g := part(t, ck, 0)
	if _, has := g["radius"]; has || g["pitch"] != 0.0127 || g["bore"] != 0.0 {
		t.Fatalf("gear: %v", g)
	}
}

func TestBeltPathFillsAxisAndPoints(t *testing.T) {
	ck := check(t, `{"version":1,"parts":[{"type":"sweep","path":{"belt":{"circles":[[0,0,0,1],[3,0,0,0.5]]}}}]}`)
	belt := part(t, ck, 0)["path"].(map[string]any)["belt"].(map[string]any)
	if belt["axis"] != "y" || belt["points_per_turn"] != 48.0 || len(ck.Errors) != 0 {
		t.Fatalf("belt: %v 誤り %q", belt, issues(ck.Errors))
	}
}

func TestBeltCircleNeedsFourNumbers(t *testing.T) {
	ck := check(t, `{"version":1,"parts":[{"type":"sweep","path":{"belt":{"circles":[[0,0,0],[3,0,0,0.5]]}}}]}`)
	if !strings.Contains(issues(ck.Errors), "circles[0]: 4 個以上並べる") {
		t.Fatalf("誤り: %q", issues(ck.Errors))
	}
}

func TestRecessFillsFrontFaceAndSingleCount(t *testing.T) {
	ck := check(t, `{"version":1,"parts":[{"type":"box","size":[1,1,1],"recess":[{"outline":{"circle":0.1},"depth":0.05}]}]}`)
	r := part(t, ck, 0)["recess"].([]any)[0].(map[string]any)
	if r["face"] != "+z" || len(r["count"].([]any)) != 2 {
		t.Fatalf("recess: %v", r)
	}
}

func TestRecessWithoutDepthIsAnError(t *testing.T) {
	ck := check(t, `{"version":1,"parts":[{"type":"box","size":[1,1,1],"recess":[{"outline":{"circle":0.1}}]}]}`)
	if got := issues(ck.Errors); got != "parts[0].recess[0].depth: 要る" {
		t.Fatalf("誤り: %q", got)
	}
}

func TestVaryFieldsMustBeRanges(t *testing.T) {
	ck := check(t, `{"version":1,"parts":[{"type":"tree","repeat":{"count":3},"vary":{"fields":{"height":4}}}]}`)
	if got := issues(ck.Errors); !strings.Contains(got, "parts[0].vary.fields.height: 列 にする") {
		t.Fatalf("誤り: %q", got)
	}
}

func TestVaryValuesListsAreKept(t *testing.T) {
	ck := check(t, `{"version":1,"parts":[{"type":"gear","teeth":28,"repeat":{"count":3},"vary":{"values":{"teeth":[28,25,22]}}}]}`)
	v := part(t, ck, 0)["vary"].(map[string]any)["values"].(map[string]any)
	if len(v["teeth"].([]any)) != 3 || len(ck.Errors) != 0 {
		t.Fatalf("values %v 誤り %q", v, issues(ck.Errors))
	}
}

func TestGridTakesThirdCountForLayers(t *testing.T) {
	ck := check(t, `{"version":1,"parts":[{"type":"box","size":[1,1,1],"repeat":{"grid":{"count":[2,2,3],"spacing":[1,1,2]}}}]}`)
	if len(ck.Errors) != 0 {
		t.Fatalf("誤り: %q", issues(ck.Errors))
	}
}

func TestRiverIsDownhillByDefault(t *testing.T) {
	ck := check(t, `{"version":1,"parts":[{"type":"heightfield","size":[10,10],"features":[{"kind":"river","path":[[0,0],[5,5]]}]}]}`)
	river := part(t, ck, 0)["features"].([]any)[0].(map[string]any)
	if river["downhill"] != true {
		t.Fatalf("river: %v", river)
	}
}

func TestAvoidAreaAcceptsPathWithWidth(t *testing.T) {
	ck := check(t, `{"version":1,"parts":[{"type":"box","size":[1,1,1],"repeat":{"scatter":{"count":3,"avoid":[{"path":[[0,0],[5,5]],"width":4}]}}}]}`)
	if len(ck.Errors) != 0 {
		t.Fatalf("誤り: %q", issues(ck.Errors))
	}
}

func TestDocsExamplesPassCheckWithoutWarnings(t *testing.T) {
	files, err := filepath.Glob("../../../docs/shapes/*.shape.json")
	if err != nil || len(files) == 0 {
		t.Fatalf("docs/shapes の見本が無い: %v", err)
	}
	for _, f := range files {
		ck, err := CheckFile(f)
		if err != nil {
			t.Fatalf("%s: %v", f, err)
		}
		if n := len(ck.Errors) + len(ck.Warnings); n != 0 {
			t.Errorf("%s: 誤り %q 注意 %q", f, issues(ck.Errors), issues(ck.Warnings))
		}
	}
}

func TestMarkerWithoutNameIsAnError(t *testing.T) {
	ck := check(t, `{"version":1,"parts":[{"type":"marker","at":[0,0,0]}]}`)
	if got := issues(ck.Errors); got != "parts[0].name: 要る" {
		t.Fatalf("誤り: %q", got)
	}
}

func TestMarkerWithNameAndMirrorPassesCheck(t *testing.T) {
	ck := check(t, `{"version":1,"parts":[{"type":"marker","name":"door","at":[0,0,6],"mirror":"x"}]}`)
	if n := len(ck.Errors) + len(ck.Warnings); n != 0 {
		t.Fatalf("誤り %q 注意 %q", issues(ck.Errors), issues(ck.Warnings))
	}
}
