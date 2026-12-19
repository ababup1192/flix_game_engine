package visualfloor

import (
	"fmt"
	"image"
	"math/bits"
)

// Motion compares synchronized captures of the same scene. Count localized
// changes in the action take after removing motion common to both takes.
func Motion(idle, action []image.Image) (int, error) {
	if len(idle) != len(action) || len(action) < 2 || action[0] == nil {
		return 0, fmt.Errorf("操作と無操作を同じ長さ・開始位置で撮影してください")
	}
	b := action[0].Bounds()
	if b.Empty() {
		return 0, fmt.Errorf("操作映像のサイズが不正です")
	}
	w, h := b.Dx(), b.Dy()
	total := w * h
	// Reuse the previous samples. A static change (e.g. a menu opening)
	// must not count again just because the idle scene keeps moving.
	type sample struct{ a, i [3]int16 }
	prev := make([]sample, total)
	count, recent, best := 0, 0, 0
	for t, frame := range action {
		if frame == nil || idle[t] == nil || frame.Bounds() != b || idle[t].Bounds() != b {
			return count, fmt.Errorf("操作映像の%dコマ目のサイズが一致しません", t+1)
		}
		changed := 0
		var tiles [16 * 9]int
		peak := 0
		for y := 0; y < h; y++ {
			for x := 0; x < w; x++ {
				n := y*w + x
				cur := sample{motionRGB(frame, x+b.Min.X, y+b.Min.Y), motionRGB(idle[t], x+b.Min.X, y+b.Min.Y)}
				last := prev[n]
				prev[n] = cur
				if t == 0 {
					continue
				}
				var delta, residual int16
				for c, v := range cur.a {
					d := v - last.a[c]
					delta += motionAbs(d)
					residual += motionAbs(d - (cur.i[c] - last.i[c]))
				}
				if delta < 72 || residual < 72 {
					continue
				}
				changed++
				k := (y*9/h)*16 + x*16/w
				tiles[k]++
				peak = max(peak, tiles[k])
			}
		}
		// Discard isolated codec speckles and global flashes. At 320x180,
		// require 18 changed pixels, at least 6 in one 20x20 tile.
		recent = (recent << 1) & 255
		if changed >= max(4, total/3200) && peak >= max(2, total/9600) && changed*2 < total {
			count++
			recent++
		}
		// Three changes within eight frame intervals form a short animation.
		best = max(best, bits.OnesCount8(uint8(recent)))
	}
	if best < 3 {
		return count, fmt.Errorf("操作に伴う動きが不足しています（8コマ中最大%d回）。入力後に対象が数コマかけて変化するようにしてください", best)
	}
	return count, nil
}

func motionRGB(im image.Image, x, y int) [3]int16 {
	r, g, b, _ := im.At(x, y).RGBA()
	return [3]int16{int16(r >> 8), int16(g >> 8), int16(b >> 8)}
}
func motionAbs(x int16) int16 {
	if x < 0 {
		return -x
	}
	return x
}
