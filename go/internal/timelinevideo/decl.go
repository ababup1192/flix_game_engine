// Package timelinevideo は、時刻だけで決まる映像（project.json の videos）を撮る `bin/fge video <名前>` と、
// 時刻を指定した静止画 `bin/fge render --at` の本体（plans/fge-unify.md の 1 段目）。
//
// 描くのは engine の TimelineVideo（Flix）で、ここは区間の分け方・ffmpeg の引数・並列・再開・つなぎを持つ。
// flow（入力の台本）を撮る道は go/internal/videoclip で、こちらは触らない。
package timelinevideo

import (
	"encoding/json"
	"fmt"
	"os"
	"path/filepath"
	"regexp"
	"sort"
	"strings"

	"github.com/ababup1192/flix_game_engine/go/internal/capturesize"
)

// Decl は project.json の videos の 1 本。長さは書かない（Flix の Clip#seconds が source of truth）。
type Decl struct {
	Entry   string   `json:"entry"`
	About   string   `json:"about"`
	FPS     int      `json:"fps"`
	Size    string   `json:"size"`
	Samples int      `json:"samples"`
	Quality string   `json:"quality"`
	Audio   string   `json:"audio"`
	Inputs  []string `json:"inputs"`
}

// Project は project.json のうち、映像が読む欄。
type Project struct {
	DesignWidth  int             `json:"designWidth"`
	DesignHeight int             `json:"designHeight"`
	Videos       map[string]Decl `json:"videos"`
	Textures     []struct {
		Path string `json:"path"`
	} `json:"textures"`
	Fonts []struct {
		Path string `json:"path"`
	} `json:"fonts"`
	raw map[string]json.RawMessage
}

var nameRe = regexp.MustCompile(`^[A-Za-z0-9_-]+$`)

// LoadProject は root の project.json を読み、videos の書き方を確かめる。
func LoadProject(root string) (Project, error) {
	var p Project
	b, err := os.ReadFile(filepath.Join(root, "project.json"))
	if err != nil {
		return p, fmt.Errorf("ここはゲームのフォルダでない（project.json を読めない）: %w", err)
	}
	if err := json.Unmarshal(b, &p); err != nil {
		return p, fmt.Errorf("project.json を読めない: %w", err)
	}
	if err := json.Unmarshal(b, &p.raw); err != nil {
		return p, fmt.Errorf("project.json を読めない: %w", err)
	}
	for name, d := range p.Videos {
		at := "project.json の videos." + name
		if !nameRe.MatchString(name) {
			return p, fmt.Errorf("%s: 名前に使えるのは英数字と - と _", at)
		}
		if d.Entry == "" {
			return p, fmt.Errorf("%s に entry（Flix の入口）が無い", at)
		}
		if d.FPS == 0 {
			d.FPS = 30
		}
		if d.Samples == 0 {
			d.Samples = 1
		}
		if d.Quality == "" {
			d.Quality = "standard"
		}
		if err := checkNumbers(d.FPS, d.Samples, d.Quality); err != nil {
			return p, fmt.Errorf("%s: %w", at, err)
		}
		p.Videos[name] = d
	}
	return p, nil
}

func checkNumbers(fps, samples int, quality string) error {
	if fps < 1 || fps > 120 {
		return fmt.Errorf("fps は 1〜120 の整数（%d）", fps)
	}
	if samples < 1 || samples > 64 {
		return fmt.Errorf("samples は 1〜64 の整数（%d）", samples)
	}
	if _, ok := presets[quality]; !ok {
		return fmt.Errorf("quality は draft / standard / high から選ぶ（%s）", quality)
	}
	return nil
}

// Names は宣言した映像の名前。
func (p Project) Names() []string {
	var names []string
	for n := range p.Videos {
		names = append(names, n)
	}
	sort.Strings(names)
	return names
}

// List は宣言した映像の一覧の字（無ければ空）。
func (p Project) List() string {
	var b strings.Builder
	for _, n := range p.Names() {
		fmt.Fprintf(&b, "  %-14s %s\n", n, p.Videos[n].About)
	}
	return b.String()
}

// scaleOf は size（WxH・空なら設計サイズ）の、設計サイズに対する倍率。
func (p Project) scaleOf(size string) (int, error) {
	if p.DesignWidth <= 0 || p.DesignHeight <= 0 {
		return 0, fmt.Errorf("project.json に designWidth と designHeight が要る")
	}
	if size == "" {
		return 1, nil
	}
	s, _, err := capturesize.Split([]string{"--resolution", size})
	if err != nil {
		return 0, err
	}
	if s.Width%p.DesignWidth != 0 || s.Height%p.DesignHeight != 0 || s.Width/p.DesignWidth != s.Height/p.DesignHeight {
		return 0, fmt.Errorf("解像度 %s は設計サイズ %dx%d の整数倍にする（幅・高さは同じ倍率）", size, p.DesignWidth, p.DesignHeight)
	}
	return s.Width / p.DesignWidth, nil
}

// evenSize は描き先の画素の大きさ。奇数の辺は設計を 1 足して偶数にする（engine の VideoOut.evenSizedConfig と同じ。H.264 は偶数しか書けない）。
func (p Project) evenSize(scale int) (int, int) {
	even := func(side int) int {
		if side*scale%2 != 0 {
			side++
		}
		return side * scale
	}
	return even(p.DesignWidth), even(p.DesignHeight)
}
