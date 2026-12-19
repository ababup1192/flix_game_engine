package px

import (
	"bytes"
	"encoding/json"
	"image/color"
	"os"
	"path/filepath"
	"strings"
	"testing"
)

func sceneWrite(t *testing.T, root, path, body string) {
	t.Helper()
	file := filepath.Join(root, path)
	if err := os.MkdirAll(filepath.Dir(file), 0755); err != nil {
		t.Fatal(err)
	}
	if err := os.WriteFile(file, []byte(body), 0644); err != nil {
		t.Fatal(err)
	}
}

func TestComposeRoundTrip(t *testing.T) {
	root := t.TempDir()
	var s sceneSpec
	if err := json.Unmarshal([]byte(`{"width":6,"height":5,"scale":2,"layers":[
 {"name":"sky","rects":[["445566",-1,-1,9,9]]},
 {"name":"dot","x":-1,"w":5,"h":5,"outline":"#000000","rects":[["#ffc030",2,2,1,1]]}]}`), &s); err != nil {
		t.Fatal(err)
	}
	img, data, err := composeScene(root, "test", s)
	if err != nil {
		t.Fatal(err)
	}
	sceneWrite(t, root, "src.sprite.json", string(data))
	s.Layers = []sceneLayer{{Name: "sky", File: "src.sprite.json"}, {Name: "dot", X: -1, File: "src.sprite.json"}}
	reloaded, _, err := composeScene(root, "again", s)
	if err != nil {
		t.Fatal(err)
	}
	sky, ink, gold := color.RGBA{68, 85, 102, 255}, color.RGBA{0, 0, 0, 255}, color.RGBA{255, 192, 48, 255}
	if !bytes.Equal(img.Pix, reloaded.Pix) || img.Bounds().Dx() != 12 || img.Bounds().Dy() != 10 || img.RGBAAt(0, 4) != ink || img.RGBAAt(3, 5) != gold || img.RGBAAt(0, 2) != sky || img.RGBAAt(6, 4) != sky {
		t.Fatal("重なり・輪郭・クリップ・倍率または再合成の差")
	}
}

func TestComposeSourcePalettes(t *testing.T) {
	root := t.TempDir()
	s := sceneSpec{Width: 2, Height: 1}
	for i, k := range []string{"ff0000", "00ff00"} {
		sceneWrite(t, root, k+".sprite.json", `{"palette":{"ink":"#`+k+`"},"legend":{"α":"ink"},"sprites":{"tile":{"frames":{"lit":["α"]}}}}`)
		s.Layers = append(s.Layers, sceneLayer{Name: k, File: k + ".sprite.json", Sprite: "tile", Frame: "lit", X: i})
	}
	img, _, err := composeScene(root, "test", s)
	if err != nil {
		t.Fatal(err)
	}
	if img.RGBAAt(0, 0).R != 255 || img.RGBAAt(1, 0).G != 255 {
		t.Fatal("入力ごとに同じ印の色を解決できていない")
	}
}

func TestComposeGatePreservesOutputs(t *testing.T) {
	root := t.TempDir()
	scene := strings.Split(composeHelp, "\n")[1]
	sceneWrite(t, root, "demo.scene.json", scene)
	var out, e strings.Builder
	run := func() int { return Run(&out, &e, engineRoot, root, []string{"compose", "demo.scene.json"}, true) }
	if run() != 0 || !json.Valid([]byte(out.String())) {
		t.Fatal(out.String(), e.String())
	}
	read := func(ext string) []byte {
		data, err := os.ReadFile(filepath.Join(root, "debug", "px", "compose", "demo."+ext))
		if err != nil {
			t.Fatal(err)
		}
		return data
	}
	png, doc := read("png"), read("sprite.json")
	sceneWrite(t, root, "art/main.colorgate.json", gateExample)
	sceneWrite(t, root, "art/approved.palette.json", `{"sky":"#3876ab"}`)
	sceneWrite(t, root, "demo.scene.json", strings.Replace(scene, "ffc250", "cc0011", 1))
	if run() != 1 || !strings.Contains(e.String(), "指定色以外") || !bytes.Equal(read("png"), png) || !bytes.Equal(read("sprite.json"), doc) {
		t.Fatal(e.String())
	}
}

func TestComposeRejectsBadInput(t *testing.T) {
	root := t.TempDir()
	for _, bad := range []string{
		`{"width":1,"height":1,"layers":[{"name":"x","rects":[["ffffff",0,0,1]]}]}`,
		`{"width":2,"height":2,"layers":[{"name":"x","rects":[["ffffff",0,0,1,1]]},{"name":"x","rects":[["ffffff",1,1,1,1]]}]}`,
		`{"width":8192,"height":8192,"scale":16,"layers":[{"name":"x"}]}`,
		`{"width":1,"height":1,"layers":[{"name":"x","file":"../x.sprite.json"}]}`,
	} {
		sceneWrite(t, root, "bad.scene.json", bad)
		var out, e strings.Builder
		if Run(&out, &e, engineRoot, root, []string{"compose", "bad.scene.json"}, false) == 0 {
			t.Fatalf("受理された入力 %s", bad)
		}
	}
}

func TestComposeInputCollision(t *testing.T) {
	root := t.TempDir()
	sceneWrite(t, root, "demo.scene.json", strings.Split(composeHelp, "\n")[1])
	var out, e strings.Builder
	run := func() int { return Run(&out, &e, engineRoot, root, []string{"compose", "demo.scene.json"}, false) }
	if run() != 0 {
		t.Fatal(e.String())
	}
	original := filepath.Join(root, "debug/px/compose/demo.sprite.json")
	if err := os.Link(original, filepath.Join(root, "alias.sprite.json")); err != nil {
		t.Skip(err)
	}
	sceneWrite(t, root, "demo.scene.json", `{"width":10,"height":10,"layers":[{"name":"gem","file":"alias.sprite.json"}]}`)
	if run() != 1 || !strings.Contains(e.String(), "入力と出力") {
		t.Fatal(e.String())
	}
}

func TestComposeGateDiscovery(t *testing.T) {
	root := filepath.Join(t.TempDir(), "[art]")
	sceneWrite(t, root, "art/a.colorgate.json", "{}")
	if path, err := projectGate(root); err != nil || path != filepath.Join("art", "a.colorgate.json") {
		t.Fatal(path, err)
	}
	sceneWrite(t, root, "art/b.colorgate.json", "{}")
	if _, err := projectGate(root); err == nil {
		t.Fatal("複数の設定から自動選択された")
	}
}

func TestComposeGridDetail(t *testing.T) {
	var scene sceneSpec
	if err := json.Unmarshal([]byte(`{"width":5,"height":3,"layers":[
 {"name":"base","rects":[["#aabbcc",0,0,5,3]]},
 {"name":"eye","x":1,"y":1,"rows":[".α ","αβα"],"colors":{"α":"#002244","β":"#ffffff"}}]}`), &scene); err != nil {
		t.Fatal(err)
	}
	img, data, err := composeScene(t.TempDir(), "portrait", scene)
	if err != nil {
		t.Fatal(err)
	}
	if img.RGBAAt(1, 1).R != 170 || img.RGBAAt(2, 1).B != 68 || img.RGBAAt(3, 1).R != 170 || img.RGBAAt(2, 2).R != 255 {
		t.Fatal("文字グリッドの位置、色、透明部分が一致しない")
	}
	root := t.TempDir()
	sceneWrite(t, root, "portrait.sprite.json", string(data))
	scene.Layers = []sceneLayer{{Name: "base", File: "portrait.sprite.json"}, {Name: "eye", X: 1, Y: 1, File: "portrait.sprite.json"}}
	again, _, err := composeScene(root, "again", scene)
	if err != nil || !bytes.Equal(again.Pix, img.Pix) {
		t.Fatalf("再読込した絵が一致しない %v", err)
	}
}

func TestComposeGridErrors(t *testing.T) {
	for _, tc := range []struct {
		layer sceneLayer
		want  string
	}{
		{sceneLayer{Rows: []string{"..", "."}}, "2 行目"},
		{sceneLayer{Rows: []string{"..", ".x"}}, "x=1, y=1"},
		{sceneLayer{Rows: []string{"."}, Colors: map[string]string{".": "000000"}}, "透明以外"},
		{sceneLayer{Rows: []string{"."}, File: "a.sprite.json"}, "指定できません"},
	} {
		tc.layer.Name = "nose"
		_, _, err := composeScene(t.TempDir(), "test", sceneSpec{Width: 4, Height: 4, Layers: []sceneLayer{tc.layer}})
		if err == nil || !strings.Contains(err.Error(), tc.want) {
			t.Errorf("期待 %q, 実際 %v", tc.want, err)
		}
	}
}
