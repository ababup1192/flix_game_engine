package pxreview

import (
	"crypto/sha256"
	"encoding/json"
	"fmt"
	"image"
	"image/png"
	"os"
	"path/filepath"
	"strings"

	"github.com/ababup1192/flix_game_engine/go/internal/pxlib"
)

const (
	maxSide    = 2048
	maxPixels  = 8 << 20
	maxSamples = 12
)

func Run(out *strings.Builder, root string, args []string, asJSON bool) error {
	if len(args) == 0 {
		return fmt.Errorf("preview / sprite-diff / atlas を指定してください")
	}
	dir, err := os.OpenRoot(root)
	if err != nil {
		return err
	}
	defer dir.Close()
	switch args[0] {
	case "preview":
		return preview(out, dir, args, asJSON)
	case "sprite-diff":
		return spriteDiff(out, dir, args, asJSON)
	case "atlas":
		return atlas(out, dir, args, asJSON)
	default:
		return fmt.Errorf("未対応のコマンド %q", args[0])
	}
}

// スプライト名をファイル名にすると、同名の別ファイルや大文字小文字の違いで上書きしてしまう。
func outputDir(dir *os.Root, command string, keys ...string) (string, error) {
	sum := sha256.Sum256([]byte(strings.Join(keys, "\x00")))
	name := ""
	for _, part := range []string{"debug", "px", command, fmt.Sprintf("%x", sum[:8])} {
		name = filepath.Join(name, part)
		err := dir.Mkdir(name, 0755)
		if err != nil && !os.IsExist(err) {
			return "", err
		}
		info, err := dir.Lstat(name)
		if err != nil {
			return "", err
		}
		if !info.IsDir() {
			return "", fmt.Errorf("%s は出力フォルダに使えません", name)
		}
	}
	return name, nil
}

func writeFile(dir *os.Root, name string, encode func(*os.File) error) error {
	// 既存の出力がリンクでも、その参照先を上書きしない。
	tmp := name + ".tmp"
	f, err := dir.OpenFile(tmp, os.O_WRONLY|os.O_CREATE|os.O_EXCL, 0644)
	if err != nil {
		return err
	}
	err = encode(f)
	if closeErr := f.Close(); err == nil {
		err = closeErr
	}
	if err == nil {
		err = dir.Rename(tmp, name)
	}
	if err != nil {
		_ = dir.Remove(tmp)
	}
	return err
}

func writePNG(dir *os.Root, name string, img image.Image) error {
	return writeFile(dir, name, func(f *os.File) error { return png.Encode(f, img) })
}

type sprite struct {
	frames map[string]*image.NRGBA
	names  []string
	clips  map[string]any
	anchor any
}
type doc map[string]*sprite

func checkFile(dir *os.Root, name string) error {
	if !filepath.IsLocal(name) {
		return fmt.Errorf("ゲーム内のファイルを指定してください %q", name)
	}
	info, err := dir.Stat(name)
	if err != nil {
		return err
	}
	if !info.Mode().IsRegular() || info.Size() > 16<<20 {
		return fmt.Errorf("%s は16 MiB以下の通常ファイルを指定してください", name)
	}
	return nil
}

func load(dir *os.Root, name string) (doc, error) {
	if filepath.IsAbs(name) {
		base, err := filepath.Abs(dir.Name())
		if err != nil {
			return nil, err
		}
		rel, err := filepath.Rel(base, name)
		if err != nil {
			return nil, err
		}
		name = rel
	}
	if err := checkFile(dir, name); err != nil {
		return nil, err
	}
	data, err := dir.ReadFile(name)
	if err != nil {
		return nil, err
	}
	raw, err := pxlib.DecodeOrdered(data)
	if err != nil {
		return nil, fmt.Errorf("%s: %w", name, err)
	}
	obj, ok := raw.(*pxlib.Obj)
	if !ok {
		return nil, fmt.Errorf("%s はオブジェクトを指定してください", name)
	}
	specs, ok := obj.GetOr("sprites", nil).(*pxlib.Obj)
	if !ok || specs.Len() > 1024 {
		return nil, fmt.Errorf("%s: sprites は1024件以下のオブジェクトにしてください", name)
	}
	fields := map[string]any{}
	for _, key := range []string{"legend", "paletteFile", "palette"} {
		fields[key] = pxlib.Plain(obj.GetOr(key, nil))
	}
	if ref, ok := fields["paletteFile"].(string); ok && ref != "" {
		if err := checkFile(dir, filepath.Clean(ref)); err != nil {
			return nil, err
		}
	}
	// LegendColorsOf が読む theme もゲーム内の通常ファイルに限る。
	for _, file := range pxlib.WalkJSON(dir.Name(), pxlib.SpriteExcludedDirs) {
		if strings.HasSuffix(file, ".theme.json") {
			if err := checkFile(dir, file); err != nil {
				return nil, err
			}
		}
	}
	colors, missing := pxlib.LegendColorsOf(dir.Name(), fields)
	if len(missing) != 0 {
		return nil, fmt.Errorf("%s: legend の色を解決できません %s", name, strings.Join(missing, ", "))
	}
	sprites := doc{}
	remaining := maxPixels
	remainingFrames := 16384
	for _, key := range specs.Keys() {
		if strings.HasPrefix(key, "//") {
			continue
		}
		spec, ok := specs.GetOr(key, nil).(*pxlib.Obj)
		if !ok || key == "" || len(key) > 256 {
			return nil, fmt.Errorf("%s: sprite の名前か定義が不正です", name)
		}
		frames, ok := spec.GetOr("frames", nil).(*pxlib.Obj)
		if !ok || frames.Len() == 0 || frames.Len() > 4096 {
			return nil, fmt.Errorf("%s: frames は1〜4096件にしてください", key)
		}
		remainingFrames -= frames.Len()
		if remainingFrames < 0 {
			return nil, fmt.Errorf("%s: フレームは合計16384件までです", name)
		}
		sp := &sprite{frames: map[string]*image.NRGBA{}, anchor: pxlib.Plain(spec.GetOr("anchor", nil))}
		sp.clips, _ = pxlib.Plain(spec.GetOr("clips", nil)).(map[string]any)
		for _, id := range frames.Keys() {
			if strings.HasPrefix(id, "//") {
				continue
			}
			rows, _ := frames.GetOr(id, nil).([]any)
			if id == "" || len(id) > 256 {
				return nil, fmt.Errorf("%s: フレーム名が不正です", key)
			}
			img, err := frameOf(rows, colors, remaining)
			if err != nil {
				return nil, fmt.Errorf("%s %s/%s: %w", name, key, id, err)
			}
			remaining -= img.Rect.Dx() * img.Rect.Dy()
			sp.frames[id] = img
			sp.names = append(sp.names, id)
		}
		if len(sp.names) == 0 {
			return nil, fmt.Errorf("%s: フレームがありません", key)
		}
		sprites[key] = sp
	}
	return sprites, nil
}

func frameOf(rows []any, colors map[string]pxlib.RGBA, remaining int) (*image.NRGBA, error) {
	if len(rows) == 0 || len(rows) > maxSide {
		return nil, fmt.Errorf("高さは1〜%dpxにしてください", maxSide)
	}
	var img *image.NRGBA
	for y, row := range rows {
		line, _ := row.(string)
		if len(line) > 4*maxSide {
			return nil, fmt.Errorf("幅は%dpxまでです", maxSide)
		}
		chars := []rune(line)
		if y == 0 {
			if len(chars) == 0 || len(chars) > maxSide || len(chars)*len(rows) > remaining {
				return nil, fmt.Errorf("幅は1〜%dpx、合計は%d画素以下にしてください", maxSide, maxPixels)
			}
			img = image.NewNRGBA(image.Rect(0, 0, len(chars), len(rows)))
		}
		if len(chars) != img.Rect.Dx() {
			return nil, fmt.Errorf("%d行目の幅が異なります", y+1)
		}
		for x, r := range chars {
			if r == '.' || r == ' ' {
				continue
			}
			c, ok := colors[string(r)]
			if !ok {
				return nil, fmt.Errorf("文字 %q の色を解決できません", r)
			}
			copy(img.Pix[img.PixOffset(x, y):], c[:])
		}
	}
	return img, nil
}

func printResult(out *strings.Builder, asJSON bool, report any, summary string) error {
	if asJSON {
		return json.NewEncoder(out).Encode(report)
	}
	out.WriteString(summary)
	return nil
}
