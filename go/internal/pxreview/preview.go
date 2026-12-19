package pxreview

import (
	"fmt"
	"image"
	"image/color"
	"image/draw"
	"image/gif"
	"math"
	"os"
	"path/filepath"
	"slices"
	"strings"
)

type previewReport struct {
	Sprite   string   `json:"sprite"`
	Frames   []string `json:"frames"`
	Original string   `json:"original"`
	Zoom     string   `json:"zoom"`
	Scale    int      `json:"scale"`
	GIF      string   `json:"gif,omitempty"`
}

func preview(out *strings.Builder, dir *os.Root, args []string, asJSON bool) error {
	if len(args) < 3 || len(args)%2 == 0 {
		return fmt.Errorf("px preview FILE SPRITE [--clip NAME] [--frames f0,f8,f9]")
	}
	var clip, requested string
	for i := 3; i < len(args); i += 2 {
		switch {
		case args[i] == "--clip" && clip == "" && args[i+1] != "":
			clip = args[i+1]
		case args[i] == "--frames" && requested == "" && args[i+1] != "":
			requested = args[i+1]
		default:
			return fmt.Errorf("オプションを確認してください %q", args[i])
		}
	}
	sprites, err := load(dir, args[1])
	if err != nil {
		return err
	}
	sp := sprites[args[2]]
	if sp == nil {
		return fmt.Errorf("sprite %q がありません", args[2])
	}
	names := sp.names
	var animation *gif.GIF
	if clip != "" {
		names, animation, err = sp.animation(clip)
		if err != nil {
			return err
		}
	}
	if requested != "" {
		selection := strings.Split(requested, ",")
		if len(selection) > maxSamples {
			return fmt.Errorf("--frames は%dコマまで指定できます", maxSamples)
		}
		for _, key := range selection {
			if !slices.Contains(names, key) {
				return fmt.Errorf("選択範囲にフレーム %q がありません", key)
			}
		}
		names = selection
	}
	w, h := sp.cell(names)
	count := min(maxSamples, len(names), (maxPixels/4)/(w*h))
	if count == 0 || requested != "" && len(names) > count {
		return fmt.Errorf("拡大画像が大きすぎます。--frames のコマ数か原寸を小さくしてください")
	}
	selected := samples(names, count)
	cols := columns(w, h, count)
	rows := (count + cols - 1) / cols
	if cols*rows*w*h > maxPixels/4 {
		cols, rows = count, 1
	}
	strip, _ := sp.pack(selected, w, h, cols, rows)
	path, err := outputDir(dir, "preview", args[1:]...)
	if err != nil {
		return err
	}
	rep := previewReport{Sprite: args[2], Frames: selected, Original: filepath.Join(path, "original.png"), Zoom: filepath.Join(path, "zoom.png"), Scale: 4}
	if strip.Rect.Dx()*strip.Rect.Dy()*16 > maxPixels {
		rep.Scale = 2
	}
	if err = writePNG(dir, rep.Original, strip); err != nil {
		return err
	}
	if err = writePNG(dir, rep.Zoom, enlarge(strip, rep.Scale)); err != nil {
		return err
	}
	summary := fmt.Sprintf("%s %s\n%s\n%s (%dx)\n", rep.Sprite, strings.Join(selected, ","), rep.Original, rep.Zoom, rep.Scale)
	if animation != nil {
		rep.GIF = filepath.Join(path, "clip.gif")
		if err = writeFile(dir, rep.GIF, func(f *os.File) error { return gif.EncodeAll(f, animation) }); err != nil {
			return err
		}
		summary += rep.GIF + "\n"
	}
	return printResult(out, asJSON, rep, summary)
}

func samples(items []string, count int) []string {
	if count >= len(items) {
		return items
	}
	selected := make([]string, count)
	for i := range selected {
		selected[i] = items[i*(len(items)-1)/max(1, count-1)]
	}
	return selected
}

func (sp *sprite) cell(names []string) (w, h int) {
	for _, id := range names {
		r := sp.frames[id].Rect
		w = max(w, r.Dx())
		h = max(h, r.Dy())
	}
	return
}

func columns(w, h, n int) int {
	return min(n, max(1, int(math.Ceil(math.Sqrt(float64(n*h)/float64(w))))))
}

func (sp *sprite) pack(names []string, w, h, cols, rows int) (*image.NRGBA, map[string]rect) {
	img := image.NewNRGBA(image.Rect(0, 0, cols*w, rows*h))
	frames := map[string]rect{}
	for i, key := range names {
		frame := sp.frames[key]
		at := image.Pt(i%cols*w, i/cols*h)
		draw.Draw(img, frame.Rect.Add(at), frame, image.Point{}, draw.Src)
		frames[key] = rect{at.X, at.Y, frame.Rect.Dx(), frame.Rect.Dy()}
	}
	return img, frames
}

func enlarge(src *image.NRGBA, k int) *image.NRGBA {
	dst := image.NewNRGBA(image.Rect(0, 0, src.Rect.Dx()*k, src.Rect.Dy()*k))
	for y := range dst.Rect.Dy() {
		for x := range dst.Rect.Dx() {
			dst.SetNRGBA(x, y, src.NRGBAAt(x/k, y/k))
		}
	}
	return dst
}

func (sp *sprite) animation(name string) ([]string, *gif.GIF, error) {
	clip, _ := sp.clips[name].(map[string]any)
	frames, _ := clip["frames"].([]any)
	if len(frames) == 0 || len(frames) > 4096 {
		return nil, nil, fmt.Errorf("clip %q がないか、コマ数が1〜4096の範囲外です", name)
	}
	var names []string
	for _, v := range frames {
		key, _ := v.(string)
		if sp.frames[key] == nil {
			return nil, nil, fmt.Errorf("clip %q のフレーム %q がありません", name, key)
		}
		names = append(names, key)
	}
	fps := 8.0
	if value, ok := clip["fps"]; ok {
		fps, _ = value.(float64)
	}
	if fps <= 0 || fps > 100 || 100/fps > 65535 {
		return nil, nil, fmt.Errorf("clip %q の fps がGIFの範囲外です", name)
	}
	motion := &gif.GIF{}
	switch clip["loop"] {
	case "Once", "once":
		motion.LoopCount = -1
	case "PingPong", "pingpong", "pingPong":
		for i := len(names) - 2; i > 0; i-- {
			names = append(names, names[i])
		}
	case nil, "Forward", "forward", "":
	default:
		return nil, nil, fmt.Errorf("clip %q の loop が不正です", name)
	}
	w, h := sp.cell(names)
	if w*h > maxPixels/len(names) {
		return nil, nil, fmt.Errorf("GIF は合計%d画素までです", maxPixels)
	}
	for i, key := range names {
		img, err := indexed(sp.frames[key], w, h)
		if err != nil {
			return nil, nil, err
		}
		motion.Image = append(motion.Image, img)
		// 1コマずつ丸めると、長いクリップの再生時間がずれる。
		delay := math.Round(float64(i+1)*100/fps) - math.Round(float64(i)*100/fps)
		motion.Delay = append(motion.Delay, int(delay))
		motion.Disposal = append(motion.Disposal, gif.DisposalBackground)
	}
	return names, motion, nil
}

func indexed(src *image.NRGBA, w, h int) (*image.Paletted, error) {
	img := image.NewPaletted(image.Rect(0, 0, w, h), nil)
	indices := map[color.NRGBA]uint8{}
	if w > src.Rect.Dx() || h > src.Rect.Dy() || !src.Opaque() {
		img.Palette = append(img.Palette, color.NRGBA{})
		indices[color.NRGBA{}] = 0
	}
	for y := range src.Rect.Dy() {
		for x := range src.Rect.Dx() {
			c := src.NRGBAAt(x, y)
			index, ok := indices[c]
			if !ok {
				if len(indices) == 256 {
					return nil, fmt.Errorf("GIF の1コマは透明を含め256色までです")
				}
				index = uint8(len(indices))
				img.Palette = append(img.Palette, c)
				indices[c] = index
			}
			img.SetColorIndex(x, y, index)
		}
	}
	return img, nil
}
