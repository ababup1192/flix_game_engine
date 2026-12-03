package shape

import (
	"bytes"
	"os"
	"path/filepath"
	"strings"
	"testing"
)

const crateDoc = `{"version":1,"parts":[{"type":"box","name":"Crate","size":[1,1,1]}]}`

// game は <tmp>/assets/shapes/crate.shape.json を置いたゲームの根を返す。
func game(t *testing.T, doc string) (root, input string) {
	t.Helper()
	root = t.TempDir()
	input = filepath.Join(root, "assets", "shapes", "crate.shape.json")
	writeFile(t, input, doc)
	return root, input
}

func writeFile(t *testing.T, p, body string) {
	t.Helper()
	if err := os.MkdirAll(filepath.Dir(p), 0o755); err != nil {
		t.Fatal(err)
	}
	if err := os.WriteFile(p, []byte(body), 0o644); err != nil {
		t.Fatal(err)
	}
}

// builtGLB は Blender なしで、組んだ後と同じスタンプの付いた glb を置く。
func builtGLB(t *testing.T, root, input string, stamp Stamp) {
	t.Helper()
	p := filepath.Join(root, "assets", "models", BaseName(input)+".glb")
	if err := os.MkdirAll(filepath.Dir(p), 0o755); err != nil {
		t.Fatal(err)
	}
	b, err := writeGLB(map[string]any{"asset": map[string]any{"version": "2.0"}}, nil)
	if err != nil {
		t.Fatal(err)
	}
	if err := os.WriteFile(p, b, 0o644); err != nil {
		t.Fatal(err)
	}
	if err := SetAssetExtras(p, ExtrasKey, stamp); err != nil {
		t.Fatal(err)
	}
}

func currentStamp(t *testing.T, input string) Stamp {
	t.Helper()
	ck, err := CheckFile(input)
	if err != nil {
		t.Fatal(err)
	}
	return Stamp{JSON: DocHash(ck.Doc), Script: ScriptHash(), Blender: "5.2.3"}
}

func TestFreshGLBIsNotStale(t *testing.T) {
	root, input := game(t, crateDoc)
	builtGLB(t, root, input, currentStamp(t, input))
	if fr := CheckFreshness(input); fr.Stale() {
		t.Fatal(fr.Reason)
	}
}

func TestEditedJSONMakesGLBStale(t *testing.T) {
	root, input := game(t, crateDoc)
	builtGLB(t, root, input, currentStamp(t, input))
	writeFile(t, input, strings.Replace(crateDoc, "[1,1,1]", "[2,1,1]", 1))
	if fr := CheckFreshness(input); !strings.Contains(fr.Reason, "JSON を直した") {
		t.Fatalf("reason: %q", fr.Reason)
	}
}

func TestReorderedKeysAreNotStale(t *testing.T) {
	root, input := game(t, crateDoc)
	builtGLB(t, root, input, currentStamp(t, input))
	writeFile(t, input, `{"parts":[{"size":[1,1,1],"name":"Crate","type":"box"}],"version":1}`)
	if fr := CheckFreshness(input); fr.Stale() {
		t.Fatal(fr.Reason)
	}
}

func TestOtherScriptHashMakesGLBStale(t *testing.T) {
	root, input := game(t, crateDoc)
	s := currentStamp(t, input)
	s.Script = "old"
	builtGLB(t, root, input, s)
	if fr := CheckFreshness(input); !strings.Contains(fr.Reason, "スクリプト") {
		t.Fatalf("reason: %q", fr.Reason)
	}
}

func TestOtherBlenderVersionIsNotStale(t *testing.T) {
	root, input := game(t, crateDoc)
	s := currentStamp(t, input)
	s.Blender = "5.2.9"
	builtGLB(t, root, input, s)
	if fr := CheckFreshness(input); fr.Stale() {
		t.Fatal(fr.Reason)
	}
}

func TestGLBBuiltWithSkippedPartsIsStale(t *testing.T) {
	root, input := game(t, crateDoc)
	s := currentStamp(t, input)
	s.Errors = []string{"parts[0].recess[0]: 面からはみ出す"}
	builtGLB(t, root, input, s)
	if fr := CheckFreshness(input); !strings.Contains(fr.Reason, "飛ばした部品") {
		t.Fatalf("reason: %q", fr.Reason)
	}
}

func TestMissingGLBIsStale(t *testing.T) {
	_, input := game(t, crateDoc)
	if fr := CheckFreshness(input); fr.HasGLB || !fr.Stale() {
		t.Fatalf("%+v", fr)
	}
}

func TestReportStampIsUsedWhenGLBLostExtras(t *testing.T) {
	root, input := game(t, crateDoc)
	builtGLB(t, root, input, currentStamp(t, input))
	glb := filepath.Join(root, "assets", "models", "crate.glb")
	if err := SetAssetExtras(glb, ExtrasKey, nil); err != nil {
		t.Fatal(err)
	}
	s := currentStamp(t, input)
	writeFile(t, filepath.Join(root, "build", "shapes", "crate.report.json"),
		`{"errors":[],"fgeShape":{"json":"`+s.JSON+`","script":"`+s.Script+`","blender":"5.2.3"}}`)
	if fr := CheckFreshness(input); fr.Stale() {
		t.Fatal(fr.Reason)
	}
}

func TestGateStopsWhenOnlyGLBIsStaged(t *testing.T) {
	root, input := game(t, crateDoc)
	builtGLB(t, root, input, currentStamp(t, input))
	writeFile(t, input, strings.Replace(crateDoc, "[1,1,1]", "[3,1,1]", 1))
	var out bytes.Buffer
	if code := StaleGate(&out, root, []string{"assets/models/crate.glb"}); code != 1 || !strings.Contains(out.String(), "assets/shapes/crate.shape.json") {
		t.Fatalf("code=%d out=%s", code, out.String())
	}
}

func TestGateIgnoresShapesOutsideAssets(t *testing.T) {
	root := t.TempDir()
	writeFile(t, filepath.Join(root, "docs", "shapes", "a.shape.json"), crateDoc)
	var out bytes.Buffer
	if code := StaleGate(&out, root, []string{"docs/shapes/a.shape.json"}); code != 0 {
		t.Fatalf("code=%d out=%s", code, out.String())
	}
}

func TestRunKeepsGoingWithoutBlenderWhenGLBExists(t *testing.T) {
	root, input := game(t, crateDoc)
	s := currentStamp(t, input)
	s.JSON = "old"
	builtGLB(t, root, input, s)
	var out bytes.Buffer
	if n, stales, err := RebuildStale(root, noBlenderOptions(t), true, &out); err != nil || n != 0 || stales != 1 {
		t.Fatalf("n=%d stales=%d err=%v", n, stales, err)
	}
}

func TestRunStopsWithoutBlenderWhenGLBIsMissing(t *testing.T) {
	root, _ := game(t, crateDoc)
	if _, _, err := RebuildStale(root, noBlenderOptions(t), true, &bytes.Buffer{}); err == nil || !strings.Contains(err.Error(), "devbox add blender@5.2.3") {
		t.Fatalf("err: %v", err)
	}
}

func TestShapeCommandStopsWithoutBlenderEvenWhenGLBExists(t *testing.T) {
	root, input := game(t, crateDoc)
	s := currentStamp(t, input)
	s.JSON = "old"
	builtGLB(t, root, input, s)
	if _, _, err := RebuildStale(root, noBlenderOptions(t), false, &bytes.Buffer{}); err == nil {
		t.Fatal("Blender なしで古い形を組まずに通った")
	}
}

func TestFreshGameNeedsNoBlender(t *testing.T) {
	root, input := game(t, crateDoc)
	builtGLB(t, root, input, currentStamp(t, input))
	if n, stales, err := RebuildStale(root, noBlenderOptions(t), false, &bytes.Buffer{}); err != nil || n != 0 || stales != 0 {
		t.Fatalf("n=%d stales=%d err=%v", n, stales, err)
	}
}
