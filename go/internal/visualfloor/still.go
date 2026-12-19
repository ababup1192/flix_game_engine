package visualfloor

import (
	"fmt"
	"image"
	"strings"
)

// Still samples a fixed grid so changing output resolution cannot add shades.
// Text is a proxy based on repeated fine strokes, not OCR.
func Still(img image.Image) (string, error) {
	const w, h = 480, 300
	const tile = 12
	b := img.Bounds()
	if b.Empty() {
		return "", fmt.Errorf("空の画面")
	}
	var palette [4096]int
	var p [w * h]uint16
	var lum [w * h]int
	for y := 0; y < h; y++ {
		for x := 0; x < w; x++ {
			r, g, bl, _ := img.At(b.Min.X+x*b.Dx()/w, b.Min.Y+y*b.Dy()/h).RGBA()
			i := y*w + x
			p[i] = uint16((r>>12)<<8 | (g>>12)<<4 | bl>>12)
			palette[p[i]]++
			lum[i] = int((3*r + 6*g + bl) / 2560)
		}
	}
	shades := 0
	for _, n := range palette {
		if n >= w*h/2000 {
			shades++
		}
	}
	art, letters := 0, 0
	const total = w / tile * (h / tile)
	for y := 0; y < h; y += tile {
		run := 0
		for x := 0; x < w; x += tile {
			counts := map[uint16]int{}
			horizontal, vertical, thinX, thinY := 0, 0, 0, 0
			for dy := 0; dy < tile; dy++ {
				for dx := 0; dx < tile; dx++ {
					i := (y+dy)*w + x + dx
					counts[p[i]]++
					if dx > 0 && p[i] != p[i-1] {
						horizontal++
					}
					if dy > 0 && p[i] != p[i-w] {
						vertical++
					}
					if dx >= 2 && dx < tile-2 && stroke(lum[i-2], lum[i], lum[i+2]) {
						thinX++
					}
					if dy >= 2 && dy < tile-2 && stroke(lum[i-w*2], lum[i], lum[i+w*2]) {
						thinY++
					}
				}
			}
			colors := 0
			for _, n := range counts {
				if n >= 3 {
					colors++
				}
			}
			if thinX >= 5 && thinY >= 5 && colors <= 4 {
				run++
				if run == 2 {
					letters += 2
				} else if run > 2 {
					letters++
				}
			} else {
				run = 0
				// Discard flat regions, edges of large rectangles and uncorrelated noise.
				if colors >= 5 && horizontal >= 14 && vertical >= 14 && horizontal+vertical < 200 {
					art++
				}
			}
		}
	}
	summary := fmt.Sprintf("実効色 %d・細部 %d/%d・文字状の領域（推定）%d/%d", shades, art, total, letters, total)
	var reasons []string
	if shades < 24 {
		reasons = append(reasons, "主役と背景に陰影や環境色を加える")
	}
	if art < 80 {
		reasons = append(reasons, "主役や背景に輪郭、質感、部品の細部を描き込む")
	}
	if letters > 100 || (letters > 35 && letters > art) {
		reasons = append(reasons, "プレイ画面の説明をアイコンやゲージに置き換える")
	}
	if len(reasons) > 0 {
		return summary, fmt.Errorf("%s", strings.Join(reasons, "・"))
	}
	return summary, nil
}

func stroke(a, b, c int) bool { return (b-a > 70 && b-c > 70) || (a-b > 70 && c-b > 70) }
