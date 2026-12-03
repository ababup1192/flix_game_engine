package teximport

import (
	"bytes"
	"fmt"
	"image"
	"image/color"
	"image/png"

	_ "image/jpeg" // Poly Haven は jpg でも配る。ブラウザ版の読みを 1 種類にするため PNG に直す
)

func decodeImage(b []byte, what string) (image.Image, error) {
	img, _, err := image.Decode(bytes.NewReader(b))
	if err != nil {
		return nil, fmt.Errorf("%s の絵を読めない: %w", what, err)
	}
	return img, nil
}

func encodePNG(img image.Image) ([]byte, error) {
	var buf bytes.Buffer
	if err := png.Encode(&buf, img); err != nil {
		return nil, err
	}
	return buf.Bytes(), nil
}

// toNRGBA は 8 bit の RGBA に直す（16 bit の PNG も 8 bit にする。engine は 8 bit の絵を読む）。
func toNRGBA(img image.Image) *image.NRGBA {
	b := img.Bounds()
	out := image.NewNRGBA(image.Rect(0, 0, b.Dx(), b.Dy()))
	for y := 0; y < b.Dy(); y++ {
		for x := 0; x < b.Dx(); x++ {
			out.Set(x, y, img.At(b.Min.X+x, b.Min.Y+y))
		}
	}
	return out
}

// flipGreen は DirectX 向きの法線を OpenGL（glTF）向きにする（緑 = 255 − 緑）。
func flipGreen(n *image.NRGBA) {
	for i := 1; i < len(n.Pix); i += 4 {
		n.Pix[i] = 255 - n.Pix[i]
	}
}

// grayOf は 1 枚の絵を 1 チャンネルの値（8 bit）にする。粗さ・AO・金属は灰色の絵で配られるが、
// RGB の絵で来ても同じ式（輝度）で 1 つの値になる。
func grayOf(img image.Image) (w, h int, pix []uint8) {
	b := img.Bounds()
	w, h = b.Dx(), b.Dy()
	pix = make([]uint8, w*h)
	for y := 0; y < h; y++ {
		for x := 0; x < w; x++ {
			g := color.Gray16Model.Convert(img.At(b.Min.X+x, b.Min.Y+y)).(color.Gray16)
			pix[y*w+x] = uint8(g.Y >> 8)
		}
	}
	return
}

// ChannelInputs は ORM に詰める元の灰色の絵。無い物は nil（AO = 白・金属 = 黒）。
type ChannelInputs struct {
	AO, Rough, Metal image.Image
}

// PackORM は R = AO・G = 粗さ・B = 金属の 1 枚にする（engine の withOcclusionTexture の R と
// withMetallicRoughnessTexture の G・B の約束）。粗さの絵の大きさが基準で、ほかが違えば Err。
func PackORM(in ChannelInputs) (*image.NRGBA, error) {
	if in.Rough == nil {
		return nil, fmt.Errorf("粗さの絵が無い")
	}
	w, h, rough := grayOf(in.Rough)
	read := func(img image.Image, name string, fill uint8) ([]uint8, error) {
		if img == nil {
			p := make([]uint8, w*h)
			for i := range p {
				p[i] = fill
			}
			return p, nil
		}
		iw, ih, p := grayOf(img)
		if iw != w || ih != h {
			return nil, fmt.Errorf("%s の大きさ %dx%d が粗さの %dx%d と違う", name, iw, ih, w, h)
		}
		return p, nil
	}
	ao, err := read(in.AO, "AO", 255)
	if err != nil {
		return nil, err
	}
	metal, err := read(in.Metal, "金属", 0)
	if err != nil {
		return nil, err
	}
	out := image.NewNRGBA(image.Rect(0, 0, w, h))
	for i := 0; i < w*h; i++ {
		out.Pix[i*4+0] = ao[i]
		out.Pix[i*4+1] = rough[i]
		out.Pix[i*4+2] = metal[i]
		out.Pix[i*4+3] = 255
	}
	return out, nil
}

// fromMetallicRoughness は詰めた metallicRoughness（G = 粗さ・B = 金属）を ORM にする。
// R は ao（別の AO の絵）があればそれ、無ければ白。
func fromMetallicRoughness(mr *image.NRGBA, ao image.Image) (*image.NRGBA, error) {
	w, h := mr.Bounds().Dx(), mr.Bounds().Dy()
	var aoPix []uint8
	if ao != nil {
		aw, ah, p := grayOf(ao)
		if aw != w || ah != h {
			return nil, fmt.Errorf("AO の大きさ %dx%d が metallicRoughness の %dx%d と違う", aw, ah, w, h)
		}
		aoPix = p
	}
	out := image.NewNRGBA(image.Rect(0, 0, w, h))
	for i := 0; i < w*h; i++ {
		out.Pix[i*4+0] = 255
		if aoPix != nil {
			out.Pix[i*4+0] = aoPix[i]
		}
		out.Pix[i*4+1] = mr.Pix[i*4+1]
		out.Pix[i*4+2] = mr.Pix[i*4+2]
		out.Pix[i*4+3] = 255
	}
	return out, nil
}
