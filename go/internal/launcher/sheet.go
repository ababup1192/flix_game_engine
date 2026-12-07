package launcher

import (
	"fmt"
	"image"
	"image/color"
	"image/draw"
	"image/png"
	"os"
	"path/filepath"
	"strings"
)

// SheetName は並べた 1 枚の名前（debug/sheet.png）。この名前の場面は並べない。
const SheetName = "sheet"

const (
	sheetCellW = 640
	sheetGap   = 8
	sheetCols  = 3
)

var sheetBg = color.RGBA{R: 40, G: 40, B: 44, A: 255}

// digit3x5 は番号のラベルに使う 3x5 の数字（行ごとに下位 3 ビット）。
//
// WhyNot: 場面名の字を絵に描き込まない — go に字体が無く、依存を足してまで名前を描くより、番号のラベルと案内の行の並び順で足りるから。
var digit3x5 = [10][5]uint8{
	{7, 5, 5, 5, 7}, {2, 6, 2, 2, 7}, {7, 1, 7, 4, 7}, {7, 1, 7, 1, 7}, {5, 5, 7, 1, 1},
	{7, 4, 7, 1, 7}, {7, 4, 7, 5, 7}, {7, 1, 1, 1, 1}, {7, 5, 7, 5, 7}, {7, 5, 7, 1, 7},
}

// WriteSheet は debug/<場面>.png のうち読めた物を左から右・上から下へ並べて debug/sheet.png に書く。
// 書いた道と、並べた場面の名前（番号は左上のラベルと同じ）を返す。2 枚に満たない時は何も書かず空を返す。
//
// WhyNot: 個々の PNG は読むだけで書き直さない — 絵の比べ（基準の絵）は個々の PNG の画素を見るので、並べる側から触らない。
func WriteSheet(root string, shots []string) (string, []string, error) {
	var imgs []image.Image
	var names []string
	for _, s := range shots {
		if s == SheetName {
			continue
		}
		f, err := os.Open(filepath.Join(root, "debug", s+".png"))
		if err != nil {
			continue
		}
		im, err := png.Decode(f)
		f.Close()
		if err != nil {
			continue
		}
		imgs = append(imgs, im)
		names = append(names, s)
	}
	if len(imgs) < 2 {
		return "", nil, nil
	}
	cols := min(len(imgs), sheetCols)
	if len(imgs) == 4 {
		cols = 2
	}
	rows := (len(imgs) + cols - 1) / cols
	cellH := 0
	for _, im := range imgs {
		b := im.Bounds()
		cellH = max(cellH, b.Dy()*sheetCellW/max(b.Dx(), 1))
	}
	W := cols*sheetCellW + (cols+1)*sheetGap
	H := rows*cellH + (rows+1)*sheetGap
	dst := image.NewRGBA(image.Rect(0, 0, W, H))
	draw.Draw(dst, dst.Bounds(), image.NewUniform(sheetBg), image.Point{}, draw.Src)
	for i, im := range imgs {
		x0 := sheetGap + (i%cols)*(sheetCellW+sheetGap)
		y0 := sheetGap + (i/cols)*(cellH+sheetGap)
		scaleInto(dst, im, x0, y0)
		drawNumber(dst, x0+4, y0+4, i+1)
	}
	out := filepath.Join(root, "debug", SheetName+".png")
	f, err := os.Create(out)
	if err != nil {
		return "", nil, err
	}
	defer f.Close()
	if err := png.Encode(f, dst); err != nil {
		return "", nil, err
	}
	return out, names, nil
}

// scaleInto は src を幅 sheetCellW に面積平均で縮めて dst の (x0,y0) へ置く。
func scaleInto(dst *image.RGBA, src image.Image, x0, y0 int) {
	b := src.Bounds()
	sw, sh := b.Dx(), b.Dy()
	dw := sheetCellW
	dh := max(sh*dw/max(sw, 1), 1)
	for y := 0; y < dh; y++ {
		sy0, sy1 := y*sh/dh, max((y+1)*sh/dh, y*sh/dh+1)
		for x := 0; x < dw; x++ {
			sx0, sx1 := x*sw/dw, max((x+1)*sw/dw, x*sw/dw+1)
			var r, g, bl, n uint32
			for sy := sy0; sy < sy1; sy++ {
				for sx := sx0; sx < sx1; sx++ {
					pr, pg, pb, _ := src.At(b.Min.X+sx, b.Min.Y+sy).RGBA()
					r += pr >> 8
					g += pg >> 8
					bl += pb >> 8
					n++
				}
			}
			dst.SetRGBA(x0+x, y0+y, color.RGBA{uint8(r / n), uint8(g / n), uint8(bl / n), 255})
		}
	}
}

// drawNumber は番号 n を 4 倍の大きさで黒地に白で描く。
func drawNumber(dst *image.RGBA, x0, y0, n int) {
	const k = 4
	s := fmt.Sprint(n)
	black := image.NewUniform(color.RGBA{0, 0, 0, 255})
	white := image.NewUniform(color.RGBA{255, 255, 255, 255})
	draw.Draw(dst, image.Rect(x0, y0, x0+len(s)*4*k+k, y0+5*k+2*k), black, image.Point{}, draw.Src)
	for ci, c := range s {
		g := digit3x5[c-'0']
		for r := 0; r < 5; r++ {
			for b := 0; b < 3; b++ {
				if g[r]>>(2-b)&1 == 1 {
					px, py := x0+k/2+ci*4*k+b*k, y0+k+r*k
					draw.Draw(dst, image.Rect(px, py, px+k, py+k), white, image.Point{}, draw.Src)
				}
			}
		}
	}
}

// SheetNote は書いた 1 枚を知らせる最後の 1 行。
func SheetNote(path string, names []string) string {
	parts := make([]string, len(names))
	for i, n := range names {
		parts[i] = fmt.Sprintf("%d=%s", i+1, n)
	}
	if wd, err := os.Getwd(); err == nil {
		if r, err := filepath.Rel(wd, path); err == nil {
			path = r
		}
	}
	return fmt.Sprintf("並べた 1 枚: %s（左から右・上から下: %s。左上の番号が場面）", filepath.ToSlash(path), strings.Join(parts, " "))
}
