package catalog

import (
	"errors"
	"image"
	"image/color"
	"image/gif"
	"io"
	"slices"
)

// writeGIF はコマの列を、繰り返す GIF にする。delay は 1 コマの長さ（1/100 秒）。
// WhyNot: コマごとに色を選び直さない — 動いていない背景の色が、コマが替わるたびにちらつく。
func writeGIF(w io.Writer, frames []*image.NRGBA, delay int) error {
	if len(frames) == 0 {
		return errors.New("コマが無い")
	}
	pick := newPicker(frames)
	out := &gif.GIF{Config: image.Config{ColorModel: pick.colors, Width: frames[0].Rect.Dx(), Height: frames[0].Rect.Dy()}}
	var last []uint8
	for _, f := range frames {
		if f.Rect.Dx() != out.Config.Width || f.Rect.Dy() != out.Config.Height {
			return errors.New("コマの大きさが揃っていない")
		}
		now := pick.indexes(f)
		out.Image = append(out.Image, changed(last, now, out.Config.Width, out.Config.Height, pick.colors))
		out.Delay = append(out.Delay, delay)
		out.Disposal = append(out.Disposal, gif.DisposalNone)
		last = now
	}
	return gif.EncodeAll(w, out)
}

const transparentIndex = 255

// changed は前のコマから変わった画素を囲む範囲だけの絵。範囲の中の変わらない画素は透明にする（よく縮む）。
func changed(last, now []uint8, width, height int, colors color.Palette) *image.Paletted {
	box := image.Rect(0, 0, width, height)
	if last != nil {
		box = image.Rectangle{}
		for y := range height {
			for x := range width {
				if last[y*width+x] != now[y*width+x] {
					box = box.Union(image.Rect(x, y, x+1, y+1))
				}
			}
		}
		if box.Empty() {
			box = image.Rect(0, 0, 1, 1)
		}
	}
	p := image.NewPaletted(box, colors)
	for y := box.Min.Y; y < box.Max.Y; y++ {
		for x := box.Min.X; x < box.Max.X; x++ {
			c := now[y*width+x]
			if last != nil && last[y*width+x] == c {
				c = transparentIndex
			}
			p.SetColorIndex(x, y, c)
		}
	}
	return p
}

// picker は、コマの列の色を 255 色に減らした表と、色から番号を引く表（R・G・B を 5 ビットずつにした値で引く）。
type picker struct {
	colors color.Palette
	table  [1 << 15]uint8
}

type bucket struct {
	key   int
	rgb   [3]int
	count int
	sum   [3]int
}

func keyOf(r, g, b uint8) int { return int(r>>3)<<10 | int(g>>3)<<5 | int(b>>3) }

func newPicker(frames []*image.NRGBA) *picker {
	all := make([]bucket, 1<<15)
	for _, f := range frames {
		for i := 0; i+3 < len(f.Pix); i += 4 {
			r, g, b := f.Pix[i], f.Pix[i+1], f.Pix[i+2]
			k := &all[keyOf(r, g, b)]
			k.count++
			k.sum[0] += int(r)
			k.sum[1] += int(g)
			k.sum[2] += int(b)
		}
	}
	used := make([]bucket, 0, len(all))
	for key, k := range all {
		if k.count > 0 {
			k.key = key
			for c := range 3 {
				k.rgb[c] = k.sum[c] / k.count
			}
			used = append(used, k)
		}
	}
	p := &picker{}
	for i, box := range splitColors(used, transparentIndex) {
		var sum [3]int
		n := 0
		for _, k := range box {
			p.table[k.key] = uint8(i)
			n += k.count
			for c := range 3 {
				sum[c] += k.sum[c]
			}
		}
		p.colors = append(p.colors, color.NRGBA{uint8(sum[0] / n), uint8(sum[1] / n), uint8(sum[2] / n), 255})
	}
	for len(p.colors) < transparentIndex {
		p.colors = append(p.colors, color.NRGBA{A: 255})
	}
	p.colors = append(p.colors, color.NRGBA{})
	return p
}

// splitColors は色の集まりを、幅の広い所から順に 2 つに割り、limit 個までの箱にする。
// WhyNot: 画素の数だけで割らない — 画面の小さい所にしか無い色（炎・文字・HP の赤）が、広い背景の色に混ざって消える。
func splitColors(all []bucket, limit int) [][]bucket {
	type box struct {
		items []bucket
		axis  int
		score float64
	}
	measure := func(items []bucket) box {
		lo, hi := [3]int{255, 255, 255}, [3]int{}
		for _, k := range items {
			for c := range 3 {
				lo[c], hi[c] = min(lo[c], k.rgb[c]), max(hi[c], k.rgb[c])
			}
		}
		b := box{items: items}
		for c := range 3 {
			if d := hi[c] - lo[c]; float64(d) > b.score {
				b.axis, b.score = c, float64(d)
			}
		}
		// 色数の多い箱を少しだけ優先する。
		b.score *= 1 + float64(len(items))/1024
		return b
	}
	if len(all) == 0 {
		return nil
	}
	boxes := []box{measure(all)}
	for len(boxes) < limit {
		at := 0
		for i := range boxes {
			if boxes[i].score > boxes[at].score {
				at = i
			}
		}
		b := boxes[at]
		if len(b.items) < 2 || b.score == 0 {
			break
		}
		slices.SortStableFunc(b.items, func(x, y bucket) int { return x.rgb[b.axis] - y.rgb[b.axis] })
		mid := (b.items[0].rgb[b.axis] + b.items[len(b.items)-1].rgb[b.axis]) / 2
		cut := slices.IndexFunc(b.items, func(k bucket) bool { return k.rgb[b.axis] > mid })
		boxes[at] = measure(b.items[:cut])
		boxes = append(boxes, measure(b.items[cut:]))
	}
	out := make([][]bucket, len(boxes))
	for i, b := range boxes {
		out[i] = b.items
	}
	return out
}

func (p *picker) indexes(f *image.NRGBA) []uint8 {
	out := make([]uint8, 0, len(f.Pix)/4)
	for i := 0; i+3 < len(f.Pix); i += 4 {
		out = append(out, p.table[keyOf(f.Pix[i], f.Pix[i+1], f.Pix[i+2])])
	}
	return out
}
