package visualfloor

import (
	"image"
	"image/color"
	"strings"
	"testing"
)

func TestStill(t *testing.T) {
	type pixel func(int, int) color.RGBA
	detailed := func(x, y int) color.RGBA {
		return color.RGBA{uint8(16 * (x / 3 % 8)), uint8(16 * (y / 3 % 8)), 72, 255}
	}
	for _, tc := range []struct {
		name   string
		draw   pixel
		reason string
	}{
		{"shaded", detailed, ""},
		{"flat with isolated specks", func(x, y int) color.RGBA {
			if x < 2 && y < 80 {
				return detailed(x*3, y*3)
			}
			return color.RGBA{0, 12, 0, 255}
		}, "陰影"},
		{"stripes", func(x, y int) color.RGBA { return detailed(x, x/8) }, "細部"},
		{"fine strokes over large area", func(x, y int) color.RGBA {
			if y >= 90 {
				return detailed(x, y)
			}
			if x%4 == 0 || y%4 == 0 {
				return color.RGBA{255, 255, 255, 255}
			}
			return color.RGBA{0, 0, 0, 255}
		}, "説明"},
	} {
		t.Run(tc.name, func(t *testing.T) {
			im := image.NewRGBA(image.Rect(3, 7, 483, 307))
			for y := 0; y < 300; y++ {
				for x := 0; x < 480; x++ {
					im.SetRGBA(x+3, y+7, tc.draw(x, y))
				}
			}
			metrics, err := Still(im)
			if (tc.reason == "") != (err == nil) || err != nil && !strings.Contains(err.Error(), tc.reason) {
				t.Fatal(metrics, err)
			}
		})
	}
}
