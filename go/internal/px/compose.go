package px

import (
	"bytes"
	"encoding/json"
	"fmt"
	"image"
	"image/color"
	"image/draw"
	"io"
	"os"
	"path/filepath"
	"strings"

	"github.com/ababup1192/flix_game_engine/go/internal/pxlib"
)

const composeHelp = `fge px compose demo.scene.json [--gate art/main.colorgate.json] [--json]
  {"width":16,"height":12,"scale":2,"layers":[{"name":"sky","rects":[["#3876ab",0,0,16,12]]},{"name":"gem","x":3,"y":2,"w":6,"h":6,"outline":"#182036","rects":[["#ffc250",2,2,2,2]]}]}
  奥から手前へ。x,y は左上。w,h の既定は画面サイズ。rects は [色,左,上,幅,高さ] の配列（レイヤー内の座標）。
  既存の絵は {"name":"hero","file":"assets/a.sprite.json","sprite":"cat","frame":"idle","x":4,"y":1}。file は作業フォルダ起点。
  debug/px/compose/demo.png と demo.sprite.json を出力。倍率は PNG のみ。色の検査は --gate または art/*.colorgate.json があるとき。
`

type sceneSpec struct {
	Width, Height, Scale int
	Layers               []sceneLayer
}
type sceneLayer struct {
	Name, Outline       string
	X, Y, W, H          int
	Rects               []pixelRect
	File, Sprite, Frame string
}

type pixelRect struct {
	ink    color.RGBA
	bounds image.Rectangle
}

func sceneColor(s string) (color.RGBA, error) {
	c, ok := pxlib.RGBAOfValue(s)
	if !ok {
		return color.RGBA{}, fmt.Errorf("色 %q は #rrggbb で指定してください", s)
	}
	return color.RGBA{R: c[0], G: c[1], B: c[2], A: c[3]}, nil
}

func (r *pixelRect) UnmarshalJSON(data []byte) error {
	var s string
	var x, y, w, h int32
	fields := []any{&s, &x, &y, &w, &h}
	if err := json.Unmarshal(data, &fields); err != nil {
		return err
	}
	if len(fields) != 5 || w < 0 || h < 0 {
		return fmt.Errorf("rects は [色,左,上,幅,高さ] の配列です")
	}
	for _, f := range fields {
		if f == nil {
			return fmt.Errorf("rects に null は指定できません")
		}
	}
	r.bounds = image.Rect(int(x), int(y), int(x)+int(w), int(y)+int(h))
	var err error
	r.ink, err = sceneColor(s)
	return err
}

const scenePixels = 4096 * 4096

func validSceneSize(w, h int) bool {
	return w > 0 && h > 0 && w <= 8192 && h <= 8192 && w*h <= scenePixels
}

type sceneSource struct {
	sprites map[string]any
	colors  map[string]pxlib.RGBA
}

func (l sceneLayer) image(root string, sources map[string]sceneSource, budget *int) (*image.RGBA, error) {
	if l.File != "" {
		if !filepath.IsLocal(l.File) || !strings.HasSuffix(l.File, ".sprite.json") || l.Rects != nil || l.W != 0 || l.H != 0 {
			return nil, fmt.Errorf("file は作業フォルダ内の .sprite.json を指定し、rects・w・h は省きます")
		}
		src, ok := sources[l.File]
		if !ok {
			doc, err := pxlib.LoadOrdered(filepath.Join(root, l.File))
			if err != nil {
				return nil, err
			}
			plain := pxlib.Plain(doc).(map[string]any)
			src.colors, _ = pxlib.LegendColorsOf(root, plain)
			src.sprites, _ = plain["sprites"].(map[string]any)
			sources[l.File] = src
		}
		if l.Sprite == "" {
			l.Sprite = l.Name
		}
		if l.Frame == "" {
			l.Frame = "idle"
		}
		sp, _ := src.sprites[l.Sprite].(map[string]any)
		frames, _ := sp["frames"].(map[string]any)
		rows, ok := frames[l.Frame].([]any)
		if !ok || len(rows) == 0 {
			return nil, fmt.Errorf("%s の %s/%s に絵がありません", l.File, l.Sprite, l.Frame)
		}
		first, _ := rows[0].(string)
		w, h := len([]rune(first)), len(rows)
		if !validSceneSize(w, h) {
			return nil, fmt.Errorf("コマのサイズが不正です")
		}
		img := image.NewRGBA(image.Rect(0, 0, w, h))
		for y, row := range rows {
			text, _ := row.(string)
			chars := []rune(text)
			if len(chars) != w {
				return nil, fmt.Errorf("%d 行目の幅が一致しません", y+1)
			}
			for x, ch := range chars {
				if ch == '.' || ch == ' ' {
					continue
				}
				c, ok := src.colors[string(ch)]
				if !ok {
					return nil, fmt.Errorf("印 %q の色がありません", ch)
				}
				img.SetRGBA(x, y, color.RGBA{R: c[0], G: c[1], B: c[2], A: c[3]})
			}
		}
		return img, nil
	}
	if l.Sprite != "" || l.Frame != "" || len(l.Rects) == 0 || !validSceneSize(l.W, l.H) {
		return nil, fmt.Errorf("rects と正のサイズ、または file を指定してください")
	}
	img := image.NewRGBA(image.Rect(0, 0, l.W, l.H))
	for _, r := range l.Rects {
		clip := r.bounds.Intersect(img.Bounds())
		*budget -= clip.Dx() * clip.Dy()
		if *budget < 0 {
			return nil, fmt.Errorf("矩形の描画面積が上限を超えました")
		}
		draw.Draw(img, clip, image.NewUniform(r.ink), image.Point{}, draw.Src)
	}
	return img, nil
}

// 外周は隣のタイルに接する場合があるため縁取らない。追加した線で次の線が増えないよう元のシルエットを使う。
func outlineLayer(img *image.RGBA, ink color.RGBA) {
	src := *img
	src.Pix = bytes.Clone(img.Pix)
	b := img.Bounds().Inset(1)
	for y := b.Min.Y; y < b.Max.Y; y++ {
		for x := b.Min.X; x < b.Max.X; x++ {
			if src.RGBAAt(x, y).A == 0 && (src.RGBAAt(x-1, y).A != 0 || src.RGBAAt(x+1, y).A != 0 || src.RGBAAt(x, y-1).A != 0 || src.RGBAAt(x, y+1).A != 0) {
				img.SetRGBA(x, y, ink)
			}
		}
	}
}

func composeScene(root, name string, s sceneSpec) (*image.RGBA, []byte, error) {
	if s.Scale == 0 {
		s.Scale = 1
	}
	if s.Scale < 1 || s.Scale > 16 || !validSceneSize(s.Width, s.Height) || !validSceneSize(s.Width*s.Scale, s.Height*s.Scale) || len(s.Layers) == 0 {
		return nil, nil, fmt.Errorf("画面サイズ・倍率または layers が不正です（倍率1〜16、拡大後は各辺8192・合計16777216画素まで）")
	}
	dst := image.NewRGBA(image.Rect(0, 0, s.Width, s.Height))
	palette, legend := map[string]string{}, map[string]string{}
	marks := map[color.RGBA]rune{}
	sprites := map[string]any{}
	sources := map[string]sceneSource{}
	budget, total := scenePixels*8, 0
	for _, l := range s.Layers {
		if l.Name == "" || sprites[l.Name] != nil || strings.HasPrefix(l.Name, "//") {
			return nil, nil, fmt.Errorf("レイヤー名が不正または重複しています %q", l.Name)
		}
		if l.File == "" {
			if l.W == 0 {
				l.W = s.Width
			}
			if l.H == 0 {
				l.H = s.Height
			}
		}
		img, err := l.image(root, sources, &budget)
		if err != nil {
			return nil, nil, fmt.Errorf("%s: %w", l.Name, err)
		}
		b := img.Bounds()
		total += b.Dx() * b.Dy()
		if total > scenePixels {
			return nil, nil, fmt.Errorf("レイヤー合計が %d 画素を超えました", scenePixels)
		}
		if l.Outline != "" {
			ink, err := sceneColor(l.Outline)
			if err != nil {
				return nil, nil, err
			}
			outlineLayer(img, ink)
		}
		rows := make([]string, b.Dy())
		for y := range rows {
			var row strings.Builder
			for x := 0; x < b.Dx(); x++ {
				c := img.RGBAAt(x, y)
				if c.A == 0 {
					row.WriteByte('.')
					continue
				}
				ch, ok := marks[c]
				if !ok {
					if len(marks) >= len(pxlib.LegendPool) {
						return nil, nil, fmt.Errorf("色数が %d 色を超えました", len(pxlib.LegendPool))
					}
					ch = pxlib.LegendPool[len(marks)]
					marks[c] = ch
					key := fmt.Sprintf("rgb%02x%02x%02x", c.R, c.G, c.B)
					palette[key] = "#" + key[3:]
					legend[string(ch)] = key
				}
				row.WriteRune(ch)
			}
			rows[y] = row.String()
		}
		sprites[l.Name] = map[string]any{
			"kind": "icon", "anchor": map[string]int{"x": 0, "y": 0},
			"frames": map[string][]string{"idle": rows},
			"clips":  map[string]any{"idle": map[string]any{"frames": []string{"idle"}, "fps": 1}},
		}
		if l.X < s.Width && l.Y < s.Height && l.X > -b.Dx() && l.Y > -b.Dy() {
			draw.Draw(dst, b.Add(image.Pt(l.X, l.Y)), img, image.Point{}, draw.Over)
		}
	}
	data, err := json.Marshal(map[string]any{"version": 1, "entityId": name + ".sprites", "palette": palette, "legend": legend, "sprites": sprites})
	return scaleXY(dst, s.Scale, s.Scale), data, err
}

func cmdCompose(out, errOut *strings.Builder, engineRoot, root, path, gatePath string, asJSON bool) int {
	fail := func(err error) int { fmt.Fprintf(errOut, "px compose: %v\n", err); return 1 }
	if !filepath.IsLocal(path) || !strings.HasSuffix(path, ".scene.json") {
		errOut.WriteString(composeHelp)
		return 2
	}
	name := strings.TrimSuffix(filepath.Base(path), ".scene.json")
	if name == "" || name == "." || name == ".." {
		return fail(fmt.Errorf("名前が必要です"))
	}
	file, err := os.Open(filepath.Join(root, path))
	if err != nil {
		return fail(err)
	}
	defer file.Close()
	var s sceneSpec
	dec := json.NewDecoder(file)
	dec.DisallowUnknownFields()
	if err := dec.Decode(&s); err != nil {
		return fail(err)
	}
	if dec.Decode(new(any)) != io.EOF {
		return fail(fmt.Errorf("JSON の末尾に余分なデータがあります"))
	}
	var gate *colorGate
	if gatePath == "" {
		gatePath, err = projectGate(root)
		if err != nil {
			return fail(err)
		}
	}
	if gatePath != "" {
		gate, err = loadColorGate(root, gatePath)
		if err != nil {
			return fail(err)
		}
	}
	img, data, err := composeScene(root, name, s)
	if err != nil {
		return fail(err)
	}
	base := filepath.Join("debug", "px", "compose", name)
	sprite, png := base+".sprite.json", base+".png"
	if target, err := os.Stat(filepath.Join(root, sprite)); err == nil {
		for _, l := range s.Layers {
			if l.File == "" {
				continue
			}
			if input, err := os.Stat(filepath.Join(root, l.File)); err == nil && os.SameFile(target, input) {
				return fail(fmt.Errorf("入力と出力が同じです %s", sprite))
			}
		}
	}
	doc, err := pxlib.DecodeOrdered(data)
	if err != nil {
		return fail(err)
	}
	report, err := checkDocuments(engineRoot, root, gate, []string{sprite}, func(string) (*pxlib.Obj, error) { return doc.(*pxlib.Obj), nil })
	if err != nil {
		return fail(err)
	}
	if !report.OK {
		for _, f := range report.Gate {
			fmt.Fprintln(errOut, f.Msg)
		}
		for _, v := range report.Lint {
			if v.Level == levelGate {
				fmt.Fprintln(errOut, v.String())
			}
		}
		return 1
	}
	if err := saveScene(root, png, sprite, img, data); err != nil {
		return fail(err)
	}
	if asJSON {
		result, _ := json.Marshal(map[string]any{"png": png, "sprite": sprite, "gate": gatePath, "lint": len(report.Lint)})
		fmt.Fprintln(out, string(result))
	} else {
		if gate == nil {
			gatePath = "未設定（形のみ検査）"
		}
		fmt.Fprintf(out, "%s\n%s\n色の検査 %s・lint %d 件\n", png, sprite, gatePath, len(report.Lint))
	}
	return 0
}

// 片方のエンコードや書き込みで失敗しても、前回の絵とスプライトを残す。
func saveScene(root, png, sprite string, img *image.RGBA, data []byte) error {
	dir := filepath.Join(root, filepath.Dir(png))
	if err := os.MkdirAll(dir, 0755); err != nil {
		return err
	}
	tmp, err := os.MkdirTemp(dir, ".compose-")
	if err != nil {
		return err
	}
	defer os.RemoveAll(tmp)
	pic, doc := filepath.Join(tmp, "new.png"), filepath.Join(tmp, "new.json")
	if err := pxlib.WritePNG(pic, img); err != nil {
		return err
	}
	if err := os.WriteFile(doc, data, 0644); err != nil {
		return err
	}
	png = filepath.Join(root, png)
	sprite = filepath.Join(root, sprite)
	for _, path := range []string{png, sprite} {
		info, err := os.Lstat(path)
		if os.IsNotExist(err) {
			continue
		}
		if err != nil {
			return err
		}
		if !info.Mode().IsRegular() {
			return fmt.Errorf("通常ファイル以外には出力できません %s", path)
		}
	}
	if err := os.Rename(pic, png); err != nil {
		return err
	}
	return os.Rename(doc, sprite)
}
