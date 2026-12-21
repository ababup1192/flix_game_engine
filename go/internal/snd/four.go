package snd

import (
	"fmt"
	"math"
	"strings"

	"github.com/ababup1192/flix_game_engine/go/internal/soundbank"
)

type ComparisonTake struct {
	StudioTake
	Label string `json:"label"`
}
type Comparison struct {
	soundbank.Preset
	Takes [4]ComparisonTake `json:"takes"`
}

func renderDesign(id string, i int, d soundbank.Design, target float64) (ComparisonTake, error) {
	side := string("ABCD"[i])
	name := "four_" + id + "_" + strings.ToLower(side)
	post := []any{
		map[string]any{"reverb": map[string]any{"room": .49, "damp": .46, "wet": d.Wet}},
		map[string]any{"finish": map[string]any{"in_ms": .75, "out_ms": 26}},
		map[string]any{"limiter": map[string]any{"ceiling_db": -7, "lookahead_ms": 1.4, "release_ms": 17}},
	}
	take, err := renderTake(name, id, side, 71, true, d.Voices, post, target)
	if err != nil {
		return ComparisonTake{}, fmt.Errorf("%s: %w", name, err)
	}
	return ComparisonTake{take, d.Label}, nil
}

func RenderFour() ([]Comparison, error) {
	var bank []Comparison
	for _, item := range soundbank.FourDesigns() {
		c := Comparison{Preset: item.Preset}
		target := -20.
		for i, d := range item.Designs {
			t, err := renderDesign(item.ID, i, d, -20)
			if err != nil {
				return nil, err
			}
			c.Takes[i] = t
			target = min(target, t.LUFS)
		}
		// ピークを抑えた後で最も小さい案に合わせる。音量差があると比較が音量に引きずられる。
		for i, t := range c.Takes {
			if t.LUFS-target > .025 {
				adjusted, err := renderDesign(item.ID, i, item.Designs[i], target)
				if err != nil {
					return nil, err
				}
				c.Takes[i] = adjusted
			}
			if math.Abs(c.Takes[i].LUFS-target) > .05 {
				return nil, fmt.Errorf("%s: 4 案の音量差が大きすぎます", item.ID)
			}
		}
		bank = append(bank, c)
	}
	return bank, nil
}
