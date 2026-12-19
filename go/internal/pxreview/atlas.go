package pxreview

import (
	"encoding/json"
	"fmt"
	"image"
	"maps"
	"os"
	"path/filepath"
	"slices"
	"strings"
)

type rect struct {
	X int `json:"x"`
	Y int `json:"y"`
	W int `json:"w"`
	H int `json:"h"`
}

type atlasFile struct {
	Sprite string `json:"sprite"`
	PNG    string `json:"png"`
	JSON   string `json:"json"`
}

type atlasReport struct {
	Sprites []atlasFile `json:"sprites"`
}

type metadata struct {
	Sprite string          `json:"sprite"`
	Image  string          `json:"image"`
	Anchor any             `json:"anchor"`
	Clips  map[string]any  `json:"clips"`
	Frames map[string]rect `json:"frames"`
}

func atlas(out *strings.Builder, dir *os.Root, args []string, asJSON bool) error {
	if len(args) != 2 {
		return fmt.Errorf("px atlas FILE")
	}
	sprites, err := load(dir, args[1])
	if err != nil {
		return err
	}
	if len(sprites) == 0 {
		return fmt.Errorf("sprites が空です")
	}
	var report atlasReport
	var summary strings.Builder
	remaining := maxPixels * 2
	for _, name := range slices.Sorted(maps.Keys(sprites)) {
		sp := sprites[name]
		w, h := sp.cell(sp.names)
		cols := columns(w, h, len(sp.names))
		rows := (len(sp.names) + cols - 1) / cols
		width, height := cols*w, rows*h
		if width > 8192 || height > 8192 || width*height > min(maxPixels, remaining) {
			return fmt.Errorf("%s の atlas が大きすぎます。スプライトを分割してください", name)
		}
		remaining -= width * height
		path, err := outputDir(dir, "atlas", args[1], name)
		if err != nil {
			return err
		}
		file := atlasFile{name, filepath.Join(path, "atlas.png"), filepath.Join(path, "atlas.json")}
		img, frames := sp.pack(sp.names, w, h, cols, rows)
		meta := metadata{name, "atlas.png", sp.anchor, sp.clips, frames}
		// 256色を超える素材は減色せずに保持する。
		var sheet image.Image = img
		if palette, err := indexed(img, img.Rect.Dx(), img.Rect.Dy()); err == nil {
			sheet = palette
		}
		if err = writePNG(dir, file.PNG, sheet); err != nil {
			return err
		}
		if err = writeFile(dir, file.JSON, func(f *os.File) error {
			encoder := json.NewEncoder(f)
			encoder.SetIndent("", "  ")
			return encoder.Encode(meta)
		}); err != nil {
			return err
		}
		report.Sprites = append(report.Sprites, file)
		fmt.Fprintf(&summary, "%s %s %s\n", name, file.PNG, file.JSON)
	}
	return printResult(out, asJSON, report, summary.String())
}
