package pxreview

import (
	"bytes"
	"encoding/json"
	"image"
	"image/color"
	"image/gif"
	"image/png"
	"os"
	"path/filepath"
	"reflect"
	"strings"
	"testing"
)

const hero = `{
 "legend":{"λ":"#ff0000","b":"@water"},
 "paletteFile":"colors.json",
 "sprites":{"hero":{
  "frames":{"f0":["λ."],"f8":[".b"],"f9":[".."]},
  "anchor":{"x":1,"y":0},
  "clips":{"idle":{"frames":["f0","f0","f8","f9"],"fps":10,"loop":"PingPong"}}
 }}
}`

func put(t *testing.T, root, name, body string) {
	t.Helper()
	if err := os.WriteFile(filepath.Join(root, name), []byte(body), 0644); err != nil {
		t.Fatal(err)
	}
}

func fixture(t *testing.T) string {
	t.Helper()
	root := t.TempDir()
	put(t, root, "hero.sprite.json", hero)
	put(t, root, "colors.json", `{"water":"#0000ff"}`)
	return root
}

func read(t *testing.T, root, name string) []byte {
	t.Helper()
	data, err := os.ReadFile(filepath.Join(root, name))
	if err != nil {
		t.Fatal(err)
	}
	return data
}

func runJSON[T any](t *testing.T, root string, args ...string) T {
	t.Helper()
	var out strings.Builder
	if err := Run(&out, root, args, true); err != nil {
		t.Fatal(err)
	}
	var report T
	if err := json.Unmarshal([]byte(out.String()), &report); err != nil {
		t.Fatal(err)
	}
	return report
}

func readPNG(t *testing.T, root, name string) image.Image {
	t.Helper()
	img, err := png.Decode(bytes.NewReader(read(t, root, name)))
	if err != nil {
		t.Fatal(err)
	}
	return img
}

func TestPreviewSelectsPNGFramesWithoutShorteningClip(t *testing.T) {
	root := fixture(t)
	p := runJSON[previewReport](t, root, "preview", "hero.sprite.json", "hero", "--clip", "idle", "--frames", "f8,f0")
	original := readPNG(t, root, p.Original)
	zoom := readPNG(t, root, p.Zoom)
	anim, err := gif.DecodeAll(bytes.NewReader(read(t, root, p.GIF)))
	if err != nil {
		t.Fatal(err)
	}
	blue := color.NRGBA{B: 255, A: 255}
	// 4コマに復路の2コマを足す。先頭の重複は消さない。
	if !reflect.DeepEqual(p.Frames, []string{"f8", "f0"}) || original.Bounds().Size() != image.Pt(2, 2) ||
		zoom.Bounds().Size() != image.Pt(8, 8) || color.NRGBAModel.Convert(zoom.At(7, 3)) != blue ||
		!reflect.DeepEqual(anim.Delay, []int{10, 10, 10, 10, 10, 10}) ||
		color.NRGBAModel.Convert(anim.Image[4].At(1, 0)) != blue || color.NRGBAModel.Convert(anim.Image[3].At(1, 0)) != (color.NRGBA{}) {
		t.Fatalf("preview=%+v dimensions=%v %v delay=%v", p, original.Bounds(), zoom.Bounds(), anim.Delay)
	}
}

func TestDiffCountsResolvedColorsAndMissingFrames(t *testing.T) {
	root := fixture(t)
	put(t, root, "new.sprite.json", `{
 "palette":{"water":"#00ff00"},"legend":{"x":"#ff0000","b":"water"},
 "sprites":{"hero":{"frames":{"f0":["x."],"f8":[".b"],"new":["xx"]}}}
 }`)
	r := runJSON[diffReport](t, root, "sprite-diff", "hero.sprite.json", "new.sprite.json", "hero")
	// 文字を変えた赤は同じ色。青→緑の1画素と、新規フレームの赤2画素だけが変わる。
	want := []change{
		{Sprite: "hero", Frame: "f8", Status: "changed", Pixels: 1, Rect: rect{1, 0, 1, 1}},
		{Sprite: "hero", Frame: "f9", Status: "removed"},
		{Sprite: "hero", Frame: "new", Status: "added", Pixels: 2, Rect: rect{0, 0, 2, 1}},
	}
	if r.ChangedPixels != 3 || r.ChangedFrames != 3 || !reflect.DeepEqual(r.Changes, want) || !reflect.DeepEqual(r.Rows, []int{0, 1, 2}) ||
		readPNG(t, root, r.PNG).Bounds().Size() != image.Pt(6, 3) {
		t.Fatalf("diff=%+v", r)
	}
}

func TestDiffIgnoresLegendRename(t *testing.T) {
	root := fixture(t)
	put(t, root, "other.sprite.json", strings.ReplaceAll(hero, "λ", "r"))
	r := runJSON[diffReport](t, root, "sprite-diff", "hero.sprite.json", "other.sprite.json")
	if r.ChangedPixels != 0 || r.ChangedFrames != 0 || len(r.MetadataChanges) != 0 || r.PNG != "" {
		t.Fatalf("diff=%+v", r)
	}
}

func TestAtlasPreservesCoordinatesAndClips(t *testing.T) {
	root := fixture(t)
	r := runJSON[atlasReport](t, root, "atlas", "hero.sprite.json")
	f := r.Sprites[0]
	var m metadata
	if err := json.Unmarshal(read(t, root, f.JSON), &m); err != nil {
		t.Fatal(err)
	}
	b := m.Frames["f8"]
	img := readPNG(t, root, f.PNG)
	if m.Anchor.(map[string]any)["x"] != 1.0 || m.Clips["idle"].(map[string]any)["fps"] != 10.0 || b.W != 2 || b.H != 1 ||
		color.NRGBAModel.Convert(img.At(b.X+1, b.Y)) != (color.NRGBA{B: 255, A: 255}) || filepath.Join(filepath.Dir(f.JSON), m.Image) != f.PNG {
		t.Fatalf("atlas=%+v", m)
	}
}

func TestReviewRejectsInvalidSelectionOrInput(t *testing.T) {
	root := fixture(t)
	put(t, root, "outside.sprite.json", strings.ReplaceAll(hero, "colors.json", "../colors.json"))
	put(t, root, "big.sprite.json", strings.ReplaceAll(hero, "λ.", strings.Repeat(".", 2049)))
	put(t, root, "unknown.sprite.json", strings.ReplaceAll(hero, "λ.", "?."))
	for _, args := range [][]string{
		{"preview", "hero.sprite.json", "hero", "--clip", "missing"},
		{"preview", "hero.sprite.json", "hero", "--frames", "f1"},
		{"preview", "hero.sprite.json", "hero", "--frames"},
		{"preview", "hero.sprite.json", "hero", "--frames", strings.Repeat("f0,", 12) + "f0"},
		{"atlas", "outside.sprite.json"}, {"atlas", "big.sprite.json"}, {"atlas", "unknown.sprite.json"},
		{"sprite-diff", "hero.sprite.json", "hero.sprite.json", "missing"},
	} {
		if err := Run(&strings.Builder{}, root, args, false); err == nil {
			t.Errorf("expected error for %q", args)
		}
	}
}

func TestOutputCannotFollowDirectoryLink(t *testing.T) {
	root := fixture(t)
	if err := os.Symlink(t.TempDir(), filepath.Join(root, "debug")); err != nil {
		t.Fatal(err)
	}
	if err := Run(&strings.Builder{}, root, []string{"atlas", "hero.sprite.json"}, false); err == nil {
		t.Fatal("wrote through symlink")
	}
}

func TestDiffSeparatesMetadataFromPixels(t *testing.T) {
	root := fixture(t)
	put(t, root, "before.sprite.json", `{"sprites":{"hero":{
 "anchor":{"x":0,"y":1},"frames":{"a":["."],"b":["."]},
 "clips":{"blink":{"frames":["a","a","b"]},"walk":{"frames":["a"],"fps":5}}
 }}}`)
	put(t, root, "after.sprite.json", `{"sprites":{"hero":{
 "anchor":{"x":1,"y":1},"frames":{"a":["."],"b":["."]},
 "clips":{"walk":{"fps":10,"frames":["a"]},"blink":{"frames":["a","b","a"]}}
 }}}`)
	r := runJSON[diffReport](t, root, "sprite-diff", "before.sprite.json", "after.sprite.json")
	want := []metadataChange{
		{Sprite: "hero", Field: "anchor", Before: map[string]any{"x": 0.0, "y": 1.0}, After: map[string]any{"x": 1.0, "y": 1.0}},
		{Sprite: "hero", Field: "clips", Clip: "blink", Before: map[string]any{"frames": []any{"a", "a", "b"}}, After: map[string]any{"frames": []any{"a", "b", "a"}}},
		{Sprite: "hero", Field: "clips", Clip: "walk", Before: map[string]any{"frames": []any{"a"}, "fps": 5.0}, After: map[string]any{"frames": []any{"a"}, "fps": 10.0}},
	}
	if r.ChangedPixels != 0 || r.ChangedFrames != 0 || r.PNG != "" || !reflect.DeepEqual(r.MetadataChanges, want) {
		t.Fatalf("diff=%+v", r)
	}
}

func TestDiffShowsRemovedClipInText(t *testing.T) {
	root := fixture(t)
	put(t, root, "before.sprite.json", `{"sprites":{"hero":{"frames":{"a":["."]},"clips":{"idle":{"frames":["a"]}}}}}`)
	put(t, root, "after.sprite.json", `{"sprites":{"hero":{"frames":{"a":["."]}}}}`)
	var out strings.Builder
	if err := Run(&out, root, []string{"sprite-diff", "before.sprite.json", "after.sprite.json"}, false); err != nil {
		t.Fatal(err)
	}
	if !strings.Contains(out.String(), `hero clips.idle {"frames":["a"]} → null`) {
		t.Fatalf("diff=%s", out.String())
	}
}

func TestSmallChangeInLargeImageIsVisibleAtEdge(t *testing.T) {
	a, b := image.NewNRGBA(image.Rect(0, 0, 352, 198)), image.NewNRGBA(image.Rect(0, 0, 352, 198))
	b.Set(0, 0, color.White)
	img, rows := diffImage([]change{compare("face", "f0", a, b)})
	if img.Rect.Dx() >= 352*3 || len(rows) != 1 || img.NRGBAAt((50+12)*6, 12*6).R != 255 {
		t.Fatal(img.Rect, rows)
	}
}
