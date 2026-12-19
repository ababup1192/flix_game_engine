package pxreview

import (
	"encoding/json"
	"fmt"
	"image"
	"image/color"
	"image/draw"
	"maps"
	"os"
	"path/filepath"
	"reflect"
	"slices"
	"strings"
)

type change struct {
	Sprite        string `json:"sprite"`
	Frame         string `json:"frame"`
	Status        string `json:"status"`
	Pixels        int    `json:"pixels"`
	Rect          rect   `json:"rect"`
	before, after *image.NRGBA
}

type metadataChange struct {
	Sprite string `json:"sprite"`
	Field  string `json:"field"`
	Clip   string `json:"clip,omitempty"`
	Before any    `json:"before"`
	After  any    `json:"after"`
}

type diffReport struct {
	ChangedFrames   int              `json:"changedFrames"`
	ChangedPixels   int              `json:"changedPixels"`
	MetadataChanges []metadataChange `json:"metadataChanges"`
	Changes         []change         `json:"changes"`
	PNG             string           `json:"png,omitempty"`
	Rows            []int            `json:"rows,omitempty"`
}

func spriteDiff(out *strings.Builder, dir *os.Root, args []string, asJSON bool) error {
	if len(args) < 3 || len(args) > 4 {
		return fmt.Errorf("px sprite-diff BEFORE AFTER [SPRITE]")
	}
	before, err := load(dir, args[1])
	if err != nil {
		return err
	}
	after, err := load(dir, args[2])
	if err != nil {
		return err
	}
	keys := union(before, after)
	if len(args) == 4 {
		if before[args[3]] == nil && after[args[3]] == nil {
			return fmt.Errorf("sprite %q がありません", args[3])
		}
		keys = args[3:]
	}
	rep := diffReport{Changes: []change{}, MetadataChanges: []metadataChange{}}
	for _, name := range keys {
		a, b := before[name], after[name]
		if a == nil {
			a = &sprite{}
		}
		if b == nil {
			b = &sprite{}
		}
		if !reflect.DeepEqual(a.anchor, b.anchor) {
			rep.MetadataChanges = append(rep.MetadataChanges, metadataChange{Sprite: name, Field: "anchor", Before: a.anchor, After: b.anchor})
		}
		for _, clip := range union(a.clips, b.clips) {
			old, next := a.clips[clip], b.clips[clip]
			if !reflect.DeepEqual(old, next) {
				rep.MetadataChanges = append(rep.MetadataChanges, metadataChange{Sprite: name, Field: "clips", Clip: clip, Before: old, After: next})
			}
		}
		for _, key := range union(a.frames, b.frames) {
			c := compare(name, key, a.frames[key], b.frames[key])
			if c.Status != "" {
				rep.Changes = append(rep.Changes, c)
				rep.ChangedPixels += c.Pixels
			}
		}
	}
	rep.ChangedFrames = len(rep.Changes)
	var summary strings.Builder
	fmt.Fprintf(&summary, "差分 %d 画素、%d フレーム\n", rep.ChangedPixels, rep.ChangedFrames)
	if !asJSON && len(rep.MetadataChanges) > 0 {
		fmt.Fprintf(&summary, "メタデータの変更 %d 件\n", len(rep.MetadataChanges))
		for _, m := range rep.MetadataChanges[:min(len(rep.MetadataChanges), maxSamples)] {
			field := m.Field
			if m.Clip != "" {
				field += "." + m.Clip
			}
			old, err := json.Marshal(m.Before)
			if err != nil {
				return err
			}
			next, err := json.Marshal(m.After)
			if err != nil {
				return err
			}
			fmt.Fprintf(&summary, "%s %s %.160s → %.160s\n", m.Sprite, field, old, next)
		}
	}
	if rep.ChangedFrames > 0 {
		path, err := outputDir(dir, "sprite-diff", args[1:]...)
		if err != nil {
			return err
		}
		rep.PNG = filepath.Join(path, "diff.png")
		img, rows := diffImage(rep.Changes)
		rep.Rows = rows
		if err = writePNG(dir, rep.PNG, img); err != nil {
			return err
		}
		for _, i := range rows {
			c := rep.Changes[i]
			fmt.Fprintf(&summary, "%s/%s %s %dpx (x=%d y=%d w=%d h=%d)\n", c.Sprite, c.Frame, c.Status, c.Pixels, c.Rect.X, c.Rect.Y, c.Rect.W, c.Rect.H)
		}
		fmt.Fprintf(&summary, "%s （旧・新・差分）\n", rep.PNG)
	}
	return printResult(out, asJSON, rep, summary.String())
}

func union[T any](a, b map[string]T) []string {
	keys := slices.Collect(maps.Keys(a))
	for key := range b {
		if _, ok := a[key]; !ok {
			keys = append(keys, key)
		}
	}
	slices.Sort(keys)
	return keys
}

func compare(name, key string, a, b *image.NRGBA) change {
	c := change{Sprite: name, Frame: key, before: a, after: b}
	switch {
	case a == nil:
		c.Status = "added"
		c.before = &image.NRGBA{}
	case b == nil:
		c.Status = "removed"
		c.after = &image.NRGBA{}
	case a.Rect != b.Rect:
		c.Status = "resized"
	}
	var bounds image.Rectangle
	c.eachDifference(func(x, y int) {
		c.Pixels++
		bounds = bounds.Union(image.Rect(x, y, x+1, y+1))
	})
	c.Rect = rect{bounds.Min.X, bounds.Min.Y, bounds.Dx(), bounds.Dy()}
	if c.Pixels != 0 && c.Status == "" {
		c.Status = "changed"
	}
	return c
}

func (c change) eachDifference(visit func(int, int)) {
	a, b := c.before, c.after
	// 縦長と横長を比べるとき、どちらにもない領域は走査しない。
	for y := range max(a.Rect.Dy(), b.Rect.Dy()) {
		width := 0
		if y < a.Rect.Dy() {
			width = a.Rect.Dx()
		}
		if y < b.Rect.Dy() {
			width = max(width, b.Rect.Dx())
		}
		for x := range width {
			if a.NRGBAAt(x, y) != b.NRGBAAt(x, y) {
				visit(x, y)
			}
		}
	}
}

func diffImage(changes []change) (*image.NRGBA, []int) {
	if img, rows := detailImage(changes); img != nil {
		return img, rows
	}
	var w, h int
	for _, c := range changes {
		r := c.before.Rect.Union(c.after.Rect)
		w = max(w, r.Dx())
		h = max(h, r.Dy())
	}
	scale := 1
	for w*h*3 > maxPixels {
		scale *= 2
		w = (w + 1) / 2
		h = (h + 1) / 2
	}
	n := min(maxSamples, len(changes), maxPixels/(w*h*3))
	img := image.NewNRGBA(image.Rect(0, 0, w*3, n*h))
	var rows []int
	for i := range n {
		index := i * (len(changes) - 1) / max(1, n-1)
		rows = append(rows, index)
		c := changes[index]
		for col, src := range []*image.NRGBA{c.before, c.after} {
			at := image.Pt(col*w, i*h)
			if scale == 1 {
				draw.Draw(img, src.Rect.Add(at), src, image.Point{}, draw.Src)
				continue
			}
			for y := 0; y < src.Rect.Dy(); y += scale {
				for x := 0; x < src.Rect.Dx(); x += scale {
					img.SetNRGBA(at.X+x/scale, at.Y+y/scale, src.NRGBAAt(x, y))
				}
			}
		}
		c.eachDifference(func(x, y int) { img.SetNRGBA(2*w+x/scale, i*h+y/scale, color.NRGBA{255, 40, 70, 255}) })
	}
	return img, rows
}

// 小さな修正を大きいコマの中で探し直さずに済むよう、周囲の画素を残して拡大する。
func detailImage(changes []change) (*image.NRGBA, []int) {
	const pad = 12
	w, h := 0, 0
	for _, c := range changes {
		if c.Status != "changed" || c.Rect.W > 32 || c.Rect.H > 32 || max(c.before.Rect.Dx(), c.before.Rect.Dy()) < 64 {
			return nil, nil
		}
		w = max(w, c.Rect.W+2*pad)
		h = max(h, c.Rect.H+2*pad)
	}
	n := min(4, len(changes))
	dst := image.NewNRGBA(image.Rect(0, 0, 3*w, h*n))
	rows := make([]int, n)
	for i := range rows {
		rows[i] = i * (len(changes) - 1) / max(n-1, 1)
		c := changes[rows[i]]
		start := image.Pt(c.Rect.X-(w-c.Rect.W)/2, c.Rect.Y-(h-c.Rect.H)/2)
		for j, src := range []*image.NRGBA{c.before, c.after, c.after} {
			draw.Draw(dst, image.Rect(j*w, h*i, (j+1)*w, h*(i+1)), src, start, draw.Src)
		}
		for y := 0; y < h; y++ {
			for x := 0; x < w; x++ {
				col := dst.NRGBAAt(2*w+x, i*h+y)
				dst.SetNRGBA(2*w+x, i*h+y, color.NRGBA{col.R / 3, col.G / 3, col.B / 3, col.A})
			}
		}
		c.eachDifference(func(x, y int) { dst.SetNRGBA(2*w+x-start.X, i*h+y-start.Y, color.NRGBA{255, 40, 70, 255}) })
	}
	return enlarge(dst, 6), rows
}
