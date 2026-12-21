package snd

import (
	"bytes"
	"math"
	"os"
	"path/filepath"
	"strings"
	"testing"

	"github.com/ababup1192/flix_game_engine/go/internal/soundbank"
)

func TestStudioBank(t *testing.T) {
	p := StudioSettings{Seed: 1, Pitch: 1, Brightness: .5, Duration: 1, Reverb: .08}
	checkStudioCatalog(t, soundbank.Catalog, p, false)
}

func TestHybridBank(t *testing.T) {
	checkStudioCatalog(t, soundbank.HybridCatalog, StudioSettings{Seed: 1, Pitch: 1, Brightness: .5, Duration: 1, Reverb: .08, Mix: .8}, true)
}

func checkStudioCatalog(t *testing.T, catalog []soundbank.Preset, p StudioSettings, hybrid bool) {
	for _, item := range catalog {
		t.Run(item.ID, func(t *testing.T) {
			q := StudioRequest{Hybrid: hybrid, ID: item.ID, A: p, B: p}
			pair, err := q.Render()
			if err != nil {
				t.Fatal(err)
			}
			if bytes.Equal(pair.A.WAV, pair.B.WAV) {
				t.Fatal("A/B が同じ波形")
			}
			var levels []float64
			for _, take := range []StudioTake{pair.A, pair.B} {
				clip, err := DecodeWAV(take.WAV)
				if err != nil {
					t.Fatal(err)
				}
				if clip.Rate != 48000 || len(clip.Chans) != 2 || dBFS(truePeakOf(clip.Chans...)) > -1.95 {
					t.Fatal("音声形式またはピークが範囲外")
				}
				level := LUFS(clip.Rate, clip.Chans)
				if hybrid && math.Abs(level+20) > 6 {
					t.Errorf("音量が目安の範囲外 %v", level)
				}
				levels = append(levels, level)
			}
			if !(math.Abs(levels[0]-levels[1]) < .1) {
				t.Fatalf("音量差 %v", levels)
			}
		})
	}
}

func TestStudioStarRoundTrip(t *testing.T) {
	p := StudioSettings{Seed: 123, Pitch: 1.1, Brightness: .7, Duration: .8, Reverb: .12, Bass: 3, Presence: -2, Compression: .6}
	pair, err := (StudioRequest{ID: "coin", A: p, B: p}).Render()
	if err != nil {
		t.Fatal(err)
	}
	dir := t.TempDir()
	if err = os.WriteFile(filepath.Join(dir, "preview.snd.star"), []byte(pair.B.Star), 0644); err != nil {
		t.Fatal(err)
	}
	var out, errs strings.Builder
	if cmdBuild(&out, &errs, engineRoot, dir, []string{"preview.snd.star"}, true) != 0 {
		t.Fatal(errs.String(), out.String())
	}
	wav, err := os.ReadFile(filepath.Join(dir, "atelier/sfx/coin_b_123.wav"))
	if err != nil || !bytes.Equal(wav, pair.B.WAV) {
		t.Fatalf("試聴と書き出しが違う %v", err)
	}
}
