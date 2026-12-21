// Package capturesize は描画前に指定した解像度を検査する。
package capturesize

import (
	"encoding/json"
	"fmt"
	"os"
	"path/filepath"
	"strconv"
	"strings"
)

const Env = "FGE_CAPTURE_SCALE"

type Size struct {
	Width, Height int
}

const maxEdge = 8192

// Split は --resolution だけを取り出し、残りの引数の順序を保つ。
func Split(args []string) (Size, []string, error) {
	var size Size
	var rest []string
	for i := 0; i < len(args); i++ {
		arg, value, inline := strings.Cut(args[i], "=")
		if arg != "--resolution" {
			rest = append(rest, args[i])
			continue
		}
		if size.Width != 0 {
			return Size{}, nil, fmt.Errorf("--resolution は1回だけ指定してください")
		}
		if !inline && i+1 < len(args) {
			i++
			value = args[i]
		}
		w, h, ok := strings.Cut(strings.ToLower(value), "x")
		width, e1 := strconv.ParseUint(w, 10, 32)
		height, e2 := strconv.ParseUint(h, 10, 32)
		if !ok || e1 != nil || e2 != nil || width == 0 || height == 0 || width > maxEdge || height > maxEdge {
			return Size{}, nil, fmt.Errorf("--resolution は幅と高さを1〜%dで指定してください（例 1920x1200）", maxEdge)
		}
		size = Size{int(width), int(height)}
	}
	return size, rest, nil
}

// Scale は描画倍率を返す。空ならゲームの既定値を保つ。
func (s Size) Scale(root string) (string, error) {
	if s == (Size{}) {
		return "", nil
	}
	var p struct {
		DesignWidth  int `json:"designWidth"`
		DesignHeight int `json:"designHeight"`
	}
	data, err := os.ReadFile(filepath.Join(root, "project.json"))
	if err != nil {
		return "", err
	}
	if err := json.Unmarshal(data, &p); err != nil {
		return "", fmt.Errorf("project.json: %w", err)
	}
	w, h := p.DesignWidth, p.DesignHeight
	if w <= 0 || h <= 0 {
		return "", fmt.Errorf("--resolution には project.json の designWidth と designHeight が必要です")
	}
	// WhyNot: 別々に拡大すると、クリック位置や 3D の画角と出力が一致しない。
	if s.Width%w != 0 || s.Height%h != 0 || s.Width/w != s.Height/h {
		return "", fmt.Errorf("--resolution %dx%d は設計サイズ %dx%d の整数倍にしてください（幅・高さは同じ倍率）", s.Width, s.Height, w, h)
	}
	return strconv.Itoa(s.Width / w), nil
}
