package shape

import (
	"bytes"
	"encoding/json"
	"os"
	"os/exec"
	"path/filepath"
	"testing"
)

func TestMarkerLightFillsDefaults(t *testing.T) {
	ck := check(t, `{"version":1,"parts":[{"type":"marker","name":"lamp_porch","light":{}}]}`)
	light := part(t, ck, 0)["light"].(map[string]any)
	if light["kind"] != "point" || light["color"] != "#ffcc88" || light["range"] != 6.0 || light["baked"] != false {
		t.Fatalf("light: %v", light)
	}
}

func TestMarkerLightRangeMustBePositive(t *testing.T) {
	ck := check(t, `{"version":1,"parts":[{"type":"marker","name":"lamp_porch","light":{"range":0}}]}`)
	if len(ck.Errors) != 1 || ck.Errors[0].Path != "parts[0].light.range" {
		t.Fatalf("errors: %q", issues(ck.Errors))
	}
}

func TestBakeFillsDefaultsWhenWritten(t *testing.T) {
	ck := check(t, `{"version":1,"bake":{},"parts":[]}`)
	bake := ck.Doc["bake"].(map[string]any)
	if bake["ao"] != true || bake["cell"] != 0.5 || bake["samples"] != 32.0 {
		t.Fatalf("bake: %v", bake)
	}
}

func TestDocWithoutBakeKeepsItsHash(t *testing.T) {
	ck := check(t, `{"version":1,"parts":[]}`)
	if _, has := ck.Doc["bake"]; has {
		t.Fatalf("bake が埋まった: %v", ck.Doc)
	}
}

func TestMaterialEmissionColorMustBeHex(t *testing.T) {
	ck := check(t, `{"version":1,"materials":{"sign":{"emission":3,"emission_color":"orange"}},"parts":[]}`)
	if len(ck.Errors) != 1 || ck.Errors[0].Path != "materials.sign.emission_color" {
		t.Fatalf("errors: %q", issues(ck.Errors))
	}
}

// FGE_SHAPE_BLENDER_TEST=1 の時だけ流す（CI に Blender は無い）。
func TestBuildWritesLightsJSONBesideGLB(t *testing.T) {
	if os.Getenv("FGE_SHAPE_BLENDER_TEST") != "1" {
		t.Skip("FGE_SHAPE_BLENDER_TEST=1 と Blender（FGE_BLENDER か PATH）で流す")
	}
	dir := t.TempDir()
	f := filepath.Join(dir, "porch.shape.json")
	doc := `{"version":1,"bake":{"samples":8},"parts":[
	  {"type":"box","name":"Floor","size":[3,0.2,3],"at":[0,-0.1,0]},
	  {"type":"box","name":"Post","size":[0.2,2,0.2],"at":[0,1,0]},
	  {"type":"marker","name":"lamp_porch","at":[0,2.2,0.5],"light":{"color":"#ff8800","range":4,"baked":true}}]}`
	if err := os.WriteFile(f, []byte(doc), 0o644); err != nil {
		t.Fatal(err)
	}
	o := Options{Inputs: []string{f}, NoRender: true, Getenv: os.Getenv, LookPath: exec.LookPath, Cwd: dir}
	if n, err := Run(o, &bytes.Buffer{}); err != nil || n != 0 {
		t.Fatalf("n=%d err=%v", n, err)
	}
	raw, err := os.ReadFile(filepath.Join(dir, "out", "porch.lights.json"))
	if err != nil {
		t.Fatal(err)
	}
	var lights map[string]map[string]any
	if err := json.Unmarshal(raw, &lights); err != nil {
		t.Fatal(err)
	}
	if l := lights["MK_lamp_porch"]; l["color"] != "#ff8800" || l["range"] != 4.0 || l["baked"] != true {
		t.Fatalf("lights.json: %s", raw)
	}
}
