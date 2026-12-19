package px

import (
	"bytes"
	"crypto/sha256"
	"fmt"
	"image"
	"image/png"
	"os"
	"path/filepath"
	"strings"
	"testing"
)

func TestComposeRollback(t *testing.T) {
	for _, exists := range []bool{false, true} {
		root := t.TempDir()
		pic, doc := filepath.Join(root, "new.png"), filepath.Join(root, "missing.json")
		dest, old := filepath.Join(root, "old.png"), filepath.Join(root, "old.json")
		if exists {
			sceneWrite(t, root, "old.png", "original")
		}
		sceneWrite(t, root, "old.json", "json")
		sceneWrite(t, root, "new.png", "replacement")
		if keep, err := replaceScene(pic, doc, dest, old); err == nil || keep {
			t.Fatal(keep, err)
		}
		if got, err := os.ReadFile(dest); exists && (err != nil || string(got) != "original") || !exists && !os.IsNotExist(err) {
			t.Fatal(string(got), err)
		}
		if got, err := os.ReadFile(old); err != nil || string(got) != "json" {
			t.Fatal(string(got), err)
		}
	}
}

func TestComposePortablePixels(t *testing.T) {
	root := filepath.Join(t.TempDir(), "絵 の作業場")
	path := filepath.Join("素材", "月 影.scene.json")
	const scene = `{"width":28,"height":24,"merge":true,"materials":{"a":["#e7fff9","#51bea9","#155483","#1a193a"]},"layers":[{"name":"布","outline":"#100922","regions":[{"material":"a","points":[[3,2],[22,4],[24,18],[12,21],[2,16]]},{"material":"a","tilt":[-0.3,0.4],"points":[[6,9],[13,6],[19,11],[15,15]],"cast":[1,2]}]},{"name":"留め具","x":10,"y":8,"rows":[".aa.","aaaa",".aa."],"colors":{"a":"#ffe37e"}}]}`
	for _, src := range []string{strings.ReplaceAll(scene, "ffe37e", "ffe37f"), scene} {
		sceneWrite(t, root, path, src)
		var out, e strings.Builder
		if Run(&out, &e, engineRoot, root, []string{"compose", path}, true) != 0 {
			t.Fatal(e.String())
		}
	}
	dir := filepath.Join(root, "debug", "px", "compose")
	data, err := os.ReadFile(filepath.Join(dir, "月 影.png"))
	if err != nil {
		t.Fatal(err)
	}
	im, err := png.Decode(bytes.NewReader(data))
	if err != nil {
		t.Fatal(err)
	}
	if im.Bounds() != image.Rect(0, 0, 28, 24) {
		t.Fatal(im.Bounds())
	}
	pixels := []byte{}
	for y := 0; y < 24; y++ {
		for x := 0; x < 28; x++ {
			r, g, b, a := im.At(x, y).RGBA()
			pixels = append(pixels, byte(r>>8), byte(g>>8), byte(b>>8), byte(a>>8))
		}
	}
	if got := fmt.Sprintf("%x", sha256.Sum256(pixels)); got != "826c45f3f4b0c027a0d0341eff0c767b3aa20887369ec5e6f2146ce4fae9dd95" {
		t.Fatal(got)
	}
	s := sceneSpec{Width: 28, Height: 24, Layers: []sceneLayer{{Name: "result", File: filepath.Join("debug", "px", "compose", "月 影.sprite.json")}}}
	back, _, err := composeScene(root, "check", s)
	if err != nil {
		t.Fatal(err)
	}
	if !bytes.Equal(back.Pix, pixels) {
		t.Fatal("sprite.json の画素が PNG と一致しません")
	}
}
