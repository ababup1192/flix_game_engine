package launcher

import (
	"image"
	"image/color"
	"image/png"
	"os"
	"path/filepath"
	"strings"
	"testing"
)

func writeShot(t *testing.T, root, name string, w, h int, c color.RGBA) {
	t.Helper()
	im := image.NewRGBA(image.Rect(0, 0, w, h))
	for y := 0; y < h; y++ {
		for x := 0; x < w; x++ {
			im.SetRGBA(x, y, c)
		}
	}
	os.MkdirAll(filepath.Join(root, "debug"), 0o755)
	f, _ := os.Create(filepath.Join(root, "debug", name+".png"))
	defer f.Close()
	png.Encode(f, im)
}

func TestWriteSheetSkipsSingleShot(t *testing.T) {
	root := t.TempDir()
	writeShot(t, root, "a", 100, 50, color.RGBA{255, 0, 0, 255})
	if p, _, _ := WriteSheet(root, []string{"a"}); p != "" {
		t.Error("1 場面で書いた")
	}
}

func TestWriteSheetTilesInOrderAndKeepsShotPixels(t *testing.T) {
	root := t.TempDir()
	writeShot(t, root, "a", 1280, 720, color.RGBA{255, 0, 0, 255})
	writeShot(t, root, "b", 1280, 720, color.RGBA{0, 255, 0, 255})
	before, _ := os.ReadFile(filepath.Join(root, "debug", "a.png"))
	p, names, err := WriteSheet(root, []string{"a", "missing", "b"})
	if err != nil || p == "" || strings.Join(names, ",") != "a,b" {
		t.Fatalf("%q %v %v", p, names, err)
	}
	after, _ := os.ReadFile(filepath.Join(root, "debug", "a.png"))
	if string(before) != string(after) {
		t.Error("個々の PNG が変わった")
	}
	f, _ := os.Open(p)
	defer f.Close()
	im, _ := png.Decode(f)
	if im.Bounds().Dx() != 2*sheetCellW+3*sheetGap {
		t.Errorf("幅 %d", im.Bounds().Dx())
	}
	r, _, _, _ := im.At(sheetGap+300, sheetGap+300).RGBA()
	_, g, _, _ := im.At(2*sheetGap+sheetCellW+300, sheetGap+300).RGBA()
	if r>>8 != 255 || g>>8 != 255 {
		t.Error("並び順が違う")
	}
}
