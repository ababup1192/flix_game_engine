package catalog

import (
	"bytes"
	"image"
	"image/color"
	"image/draw"
	"image/gif"
	"image/png"
	"testing"
)

// frame は暗い階調の背景に、小さい赤い四角を x に置いたコマ。
func frame(x int) *image.NRGBA {
	f := image.NewNRGBA(image.Rect(0, 0, 160, 100))
	for y := range 100 {
		for i := range 160 {
			f.SetNRGBA(i, y, color.NRGBA{uint8(i / 3), uint8(y / 3), uint8((i + y) / 5), 255})
		}
	}
	draw.Draw(f, image.Rect(x, 40, x+6, 46), image.NewUniform(color.NRGBA{240, 40, 30, 255}), image.Point{}, draw.Src)
	return f
}

// played は GIF を、見る側と同じように前のコマへ重ねて描いた列。
func played(t *testing.T, b []byte) []*image.NRGBA {
	t.Helper()
	g, err := gif.DecodeAll(bytes.NewReader(b))
	if err != nil {
		t.Fatal(err)
	}
	screen := image.NewNRGBA(image.Rect(0, 0, g.Config.Width, g.Config.Height))
	var out []*image.NRGBA
	for _, p := range g.Image {
		draw.Draw(screen, p.Rect, p, p.Rect.Min, draw.Over)
		c := image.NewNRGBA(screen.Rect)
		copy(c.Pix, screen.Pix)
		out = append(out, c)
	}
	return out
}

func TestGIFKeepsEveryFrameAndTheSmallBrightColour(t *testing.T) {
	want := []*image.NRGBA{frame(10), frame(10), frame(60), frame(110)}
	var b bytes.Buffer
	if err := writeGIF(&b, want, 8); err != nil {
		t.Fatal(err)
	}
	got := played(t, b.Bytes())
	if len(got) != len(want) {
		t.Fatalf("コマの数 %d、欲しいのは %d", len(got), len(want))
	}
	for i := range want {
		for k := range want[i].Pix {
			if d := int(want[i].Pix[k]) - int(got[i].Pix[k]); d > 12 || d < -12 {
				t.Fatalf("コマ %d の画素 %d が %d ずれた", i, k/4, d)
			}
		}
	}
}

func TestGIFRefusesFramesOfDifferentSizes(t *testing.T) {
	if err := writeGIF(&bytes.Buffer{}, []*image.NRGBA{frame(1), image.NewNRGBA(image.Rect(0, 0, 3, 3))}, 8); err == nil {
		t.Fatal("大きさの違うコマを通した")
	}
}

func pngOf(t *testing.T, img image.Image) string {
	t.Helper()
	var b bytes.Buffer
	if err := png.Encode(&b, img); err != nil {
		t.Fatal(err)
	}
	return b.String()
}

func gifOf(t *testing.T, frames ...*image.NRGBA) string {
	t.Helper()
	var b bytes.Buffer
	if err := writeGIF(&b, frames, 5); err != nil {
		t.Fatal(err)
	}
	return b.String()
}
