package snd

import (
	"encoding/json"
	"fmt"
	"math"
	"strings"

	"github.com/ababup1192/flix_game_engine/go/internal/soundbank"
)

type StudioSettings struct {
	Mix         float64 `json:"mix"`
	Bass        float64 `json:"bass"`
	Presence    float64 `json:"presence"`
	Compression float64 `json:"compression"`
	Seed        int     `json:"seed"`
	Pitch       float64 `json:"pitch"`
	Brightness  float64 `json:"brightness"`
	Duration    float64 `json:"duration"`
	Reverb      float64 `json:"reverb"`
}

type StudioRequest struct {
	Hybrid bool           `json:"hybrid"`
	ID     string         `json:"id"`
	A      StudioSettings `json:"a"`
	B      StudioSettings `json:"b"`
}

type StudioTake struct {
	WAV  []byte  `json:"wav"`
	Star string  `json:"star"`
	LUFS float64 `json:"lufs"`
}
type StudioPair struct {
	A StudioTake `json:"a"`
	B StudioTake `json:"b"`
}

func (p StudioSettings) valid() bool {
	return p.Mix >= 0 && p.Mix <= 1 && math.Abs(p.Bass) <= 9 && math.Abs(p.Presence) <= 9 && p.Compression >= 0 && p.Compression <= 1 &&
		p.Seed >= 1 && p.Seed <= 9999 && p.Pitch >= .7 && p.Pitch <= 1.4 && p.Brightness >= 0 && p.Brightness <= 1 && p.Duration >= .6 && p.Duration <= 1.5 && p.Reverb >= 0 && p.Reverb <= .4
}

func (q StudioRequest) Render() (StudioPair, error) {
	var pair StudioPair
	if !q.A.valid() || !q.B.valid() {
		return pair, fmt.Errorf("音の設定が範囲外です")
	}
	catalog := soundbank.Catalog
	if q.Hybrid {
		catalog = soundbank.HybridCatalog
	}
	for _, p := range catalog {
		if p.ID != q.ID {
			continue
		}
		var err error
		pair.A, err = q.studioTake("A", q.A, -20)
		if err != nil {
			return StudioPair{}, err
		}
		pair.B, err = q.studioTake("B", q.B, -20)
		if err != nil {
			return StudioPair{}, err
		}
		// ピーク制限で片方だけ小さくなると音色を公平に比較できない。
		for range 3 {
			if math.Abs(pair.A.LUFS-pair.B.LUFS) < .05 {
				return pair, nil
			}
			if pair.A.LUFS > pair.B.LUFS {
				pair.A, err = q.studioTake("A", q.A, pair.B.LUFS)
			} else {
				pair.B, err = q.studioTake("B", q.B, pair.A.LUFS)
			}
			if err != nil {
				return StudioPair{}, err
			}
		}
		return StudioPair{}, fmt.Errorf("音量を揃えられませんでした")
	}
	return pair, fmt.Errorf("未知のプリセットです")
}

func (q StudioRequest) studioTake(side string, p StudioSettings, target float64) (StudioTake, error) {
	id := q.ID
	name := fmt.Sprintf("%s_%s_%d", id, strings.ToLower(side), p.Seed)
	var voices []map[string]any
	post := []any{}
	if q.Hybrid {
		name = "hybrid_" + name
		voices = soundbank.HybridVoices(id, side, p.Seed, p.Pitch, p.Brightness, p.Duration, p.Mix)
		if id != "rain" && id != "campfire" && id != "bird" {
			post = append(post, map[string]any{"transient": map[string]any{"attack": 1.5, "sustain": -.5}})
		}
	} else {
		voices = soundbank.Voices(id, side, p.Seed, p.Pitch, p.Brightness, p.Duration)
	}
	for _, band := range []struct{ hz, db float64 }{{175, p.Bass}, {3200, p.Presence}} {
		if band.db != 0 {
			post = append(post, map[string]any{"eq": map[string]any{"hz": band.hz, "q": .8, "db": band.db}})
		}
	}
	if p.Compression > 0 {
		post = append(post, map[string]any{"compressor": map[string]any{"threshold_db": -15 - 21*p.Compression, "ratio": 1 + 7*p.Compression, "attack_ms": 2, "release_ms": 65}})
	}
	if p.Reverb > 0 {
		post = append(post, map[string]any{"reverb": map[string]any{"room": .52, "damp": .45, "wet": p.Reverb}})
	}
	post = append(post, map[string]any{"finish": map[string]any{"in_ms": 1, "out_ms": 18}})
	if q.Hybrid {
		// 薪の破裂や薬莢の衝撃だけでペア全体の音量が決まるのを避ける。
		ceiling := map[string]float64{"campfire": -10, "shell": -15, "glass": -6, "gravel": -6, "grass": -5, "ice": -5, "drop": -5, "snow": -3}[id]
		if ceiling < 0 {
			post = append(post, map[string]any{"limiter": map[string]any{"ceiling_db": ceiling, "lookahead_ms": 1.5, "release_ms": 16}})
		}
	}
	return renderTake(name, id, side, p.Seed, q.Hybrid, voices, post, target)
}

func renderTake(name, id, side string, seed int, credit bool, voices []map[string]any, post []any, target float64) (StudioTake, error) {
	post = append(post, map[string]any{"normalize": map[string]any{"lufs": target, "peak_dbtp": -2}})
	doc := map[string]any{"version": 1, "target": "//atelier/sfx/" + name + ".wav", "rate": 48000, "kind": "sfx", "style": "free", "voices": voices, "post": post}
	data, err := json.MarshalIndent(doc, "", "  ")
	if err != nil {
		return StudioTake{}, err
	}
	path := "//art/sfx/" + name + ".sndsrc.json"
	s, err := parseSpec(path, data)
	if err != nil {
		return StudioTake{}, err
	}
	r, err := newRenderer(&rctx{rate: float64(s.Rate), kindLUFS: -20, truePeak: -2}, s).render(nil)
	if err != nil {
		return StudioTake{}, err
	}
	l := LUFS(s.Rate, r.out)
	if math.IsInf(l, 0) || math.IsNaN(l) {
		return StudioTake{}, fmt.Errorf("%s: 音量が測れません", name)
	}
	literal := strings.NewReplacer(": true", ": True", ": false", ": False").Replace(string(data))
	star := fmt.Sprintf("# Sound Studio / %s %s / seed %d\nsnd.write_spec(%q, %s)\n", id, side, seed, path, literal)
	if credit {
		star = "# " + soundbank.Credit + "\n" + star
	}
	return StudioTake{EncodeWAV(s.Rate, r.out, r.loopStart), star, l}, nil
}
