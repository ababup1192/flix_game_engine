package catalog

import (
	"image"
	"path/filepath"
	"slices"
	"strings"
)

const (
	// screenSized は、画面のこの割合より広い部品。画面全体の絵のままで、その物が大きく写る。
	screenSized = 0.5
	// thumbSize は一覧の小さい絵の幅と高さ（page.html の nav の img と同じ）。
	thumbSize = 46
	// minThumbDifference は、小さい絵 2 枚の違う画素の割合の下限。これより少ないと、並べても見分けられない。
	minThumbDifference = 0.005
)

// wholePictures は、画面のどこにあるかを測れているのに、1 枚目が画面全体の絵の項目。
//
// WhyNot: 測れていない項目は止めない。ルールは画面全体で見せる物で、3D の敵と見分けが付かない。
func (b *Book) wholePictures(src *Source) (bad []Problem) {
	largest := map[string]float64{}
	for _, s := range b.Screens {
		for _, p := range s.Parts {
			for _, r := range p.Rects {
				largest[p.ID] = max(largest[p.ID], areaOf(r))
			}
		}
	}
	for _, s := range b.Sections {
		for i := range s.Items {
			it := &s.Items[i]
			area, measured := largest[it.ID]
			if !measured || area >= screenSized || len(it.Pictures) == 0 || !it.Pictures[0].whole {
				continue
			}
			file, line := b.placeOf(it, src)
			bad = append(bad, Problem{file, line, it.ID + "（" + it.Name + "）の 1 枚目が画面全体で、その物が小さい（1 枚目を GameCatalog.onScreen() か、主人公と重なる物なら drawing のアイコンにして、今の絵は withPictures で 2 枚目に回す）"})
		}
	}
	return bad
}

// noteSimilarThumbs は、一覧の小さい絵がほとんど同じ項目の組を知らせる。1 バイトも違わない絵は checkPictures が止める。
func (b *Book) noteSimilarThumbs() {
	for _, s := range b.Sections {
		type thumb struct {
			id  string
			img *image.NRGBA
		}
		var seen []thumb
		var pairs []string
		for _, it := range s.Items {
			if len(it.Pictures) == 0 {
				continue
			}
			p := it.Pictures[0]
			name := p.Image
			if p.Still != "" {
				name = p.Still
			}
			img, err := decodeFile(filepath.Join(b.root, filepath.FromSlash(name)))
			if name == "" || err != nil {
				continue // 無い絵と読めない絵は checkPictures が止める
			}
			t := thumb{it.ID, shrink(toNRGBA(img), thumbSize)}
			if i := slices.IndexFunc(seen, func(o thumb) bool { return differentShare(o.img, t.img) < minThumbDifference }); i >= 0 {
				pairs = append(pairs, seen[i].id+" と "+t.id)
			}
			seen = append(seen, t)
		}
		if len(pairs) > 0 {
			b.note("%s の一覧の小さい絵がほとんど同じで、見分けられない: %s（1 枚目を、その物や事が大きく写る絵にする）", s.Title, strings.Join(pairs, "・"))
		}
	}
}

// shrink は、縦横の比を保って size に収まるように縮めた絵。画素は元の範囲の平均。
func shrink(img *image.NRGBA, size int) *image.NRGBA {
	w, h := img.Rect.Dx(), img.Rect.Dy()
	long := max(w, h)
	if long <= size {
		return img
	}
	outW, outH := max(1, w*size/long), max(1, h*size/long)
	out := image.NewNRGBA(image.Rect(0, 0, outW, outH))
	for y := range outH {
		for x := range outW {
			var sum [4]int
			n := 0
			for v := y * h / outH; v < (y+1)*h/outH; v++ {
				for u := x * w / outW; u < (x+1)*w/outW; u++ {
					at := img.PixOffset(u, v)
					for c := range sum {
						sum[c] += int(img.Pix[at+c])
					}
					n++
				}
			}
			at := out.PixOffset(x, y)
			for c := range sum {
				out.Pix[at+c] = uint8(sum[c] / n)
			}
		}
	}
	return out
}

// differentShare は、違う画素の割合。大きさの違う絵は、並べれば見分けられるので 1。
func differentShare(a, b *image.NRGBA) float64 {
	if a.Rect != b.Rect {
		return 1
	}
	n := 0
	for i := 0; i+3 < len(a.Pix); i += 4 {
		if differs(a.Pix[i:i+3], b.Pix[i:i+3]) {
			n++
		}
	}
	return float64(n) / float64(max(1, len(a.Pix)/4))
}
