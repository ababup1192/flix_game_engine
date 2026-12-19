package pxlib

// sprite.json の文字格子を、コマごとに拡大した PNG に描く（carve-render の中身）。

import (
	"fmt"
	"os"
	"path/filepath"
	"strings"
)

// 出力先は bin/gallery のこともある。入力ファイルが属するゲームを基準にする。
func spriteGameDir(path string) (string, error) {
	abs, err := filepath.Abs(path)
	if err != nil {
		return "", err
	}
	dir := filepath.Dir(abs)
	for root := dir; ; root = filepath.Dir(root) {
		info, err := os.Stat(filepath.Join(root, "project.json"))
		if err == nil && !info.IsDir() {
			return root, nil
		}
		if err != nil && !os.IsNotExist(err) {
			return "", err
		}
		if filepath.Dir(root) == root {
			return dir, nil // 単独の sprite.json
		}
	}
}

// RenderDoc は 1 つの sprite.json を PNG に描き、書いたパスを返す。
// 色名は theme、paletteFile、埋め込み palette の順に上書きする。
// 未定義の字は従来どおり透明。定義された色名の解決に失敗したら出力前に止める。
func RenderDoc(path, outDir string) ([]string, error) {
	doc, err := LoadOrdered(path)
	if err != nil {
		return nil, err
	}
	plain, _ := Plain(doc).(map[string]any)
	root, err := spriteGameDir(path)
	if err != nil {
		return nil, err
	}
	legend, unresolved := LegendColorsOf(root, plain)
	if len(unresolved) != 0 {
		hint := ""
		if ref, ok := plain["paletteFile"].(string); ok {
			hint = "（paletteFile=" + ref + "）"
		}
		return nil, fmt.Errorf("%s: legend の色が見つかりません%s: %s", path, hint, strings.Join(unresolved, ", "))
	}

	base := strings.Replace(filepath.Base(path), ".sprite.json", "", 1)
	var written []string
	sprites, ok := doc.GetOr("sprites", nil).(*Obj)
	if !ok {
		return written, nil
	}
	names, specs := sprites.Items()
	for i, spriteName := range names {
		spec, isObj := specs[i].(*Obj)
		if strings.HasPrefix(spriteName, "//") || !isObj {
			continue
		}
		frames, isObj := spec.GetOr("frames", nil).(*Obj)
		if !isObj {
			continue
		}
		frameNames, frameVals := frames.Items()
		for j, frameName := range frameNames {
			list, isList := frameVals[j].([]any)
			if !isList {
				continue
			}
			var rows [][]rune
			width := 0
			for _, r := range list {
				s, _ := r.(string)
				rows = append(rows, []rune(s))
				width = max(width, len([]rune(s)))
			}
			height := len(rows)
			if width == 0 || height == 0 {
				continue
			}
			scale := 4
			if max(width, height) <= 48 {
				scale = 8
			}
			out := make([][]RGBA, 0, height*scale)
			for _, row := range rows {
				line := make([]RGBA, 0, width*scale)
				for x := 0; x < width; x++ {
					var px RGBA
					if x < len(row) {
						px = legend[string(row[x])]
					}
					for range scale {
						line = append(line, px)
					}
				}
				for range scale {
					out = append(out, line)
				}
			}
			file := filepath.Join(outDir, fmt.Sprintf("%s__%s__%s.png", base, spriteName, frameName))
			if err := WritePNG(file, ImageOfRows(out)); err != nil {
				return written, err
			}
			written = append(written, file)
		}
	}
	return written, nil
}
