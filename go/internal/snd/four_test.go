package snd

import (
	"crypto/sha256"
	"encoding/json"
	"fmt"
	"math"
	"os"
	"testing"

	"github.com/ababup1192/flix_game_engine/go/internal/soundbank"
)

func TestApprovedSounds(t *testing.T) {
	data, err := os.ReadFile("../soundbank/approved.json")
	if err != nil {
		t.Fatal(err)
	}
	var entries []struct {
		ID, Source, Choice string
		WAV                string `json:"wav_sha256"`
		Star               string `json:"star_sha256"`
	}
	if err = json.Unmarshal(data, &entries); err != nil {
		t.Fatal(err)
	}
	remaining := map[string]bool{}
	for _, p := range soundbank.Catalog {
		remaining[p.ID] = true
	}
	for _, entry := range entries {
		if !remaining[entry.ID] || (entry.Source != "hybrid" && entry.Source != "synth") || (entry.Choice != "A" && entry.Choice != "B") {
			t.Fatalf("採用一覧の不整合 %s", entry.ID)
		}
		delete(remaining, entry.ID)
		p := StudioSettings{Seed: 1, Pitch: 1, Duration: 1, Brightness: .5, Reverb: .08, Mix: .8}
		pair, err := (StudioRequest{ID: entry.ID, A: p, B: p, Hybrid: entry.Source == "hybrid"}).Render()
		if err != nil {
			t.Fatal(err)
		}
		take := pair.A
		if entry.Choice == "B" {
			take = pair.B
		}
		if fmt.Sprintf("%x", sha256.Sum256(take.WAV)) != entry.WAV || fmt.Sprintf("%x", sha256.Sum256([]byte(take.Star))) != entry.Star {
			t.Errorf("採用音の変更 %s", entry.ID)
		}
	}
	for _, p := range soundbank.FourDesigns() {
		if !remaining[p.ID] {
			t.Fatalf("比較対象の重複 %s", p.ID)
		}
		delete(remaining, p.ID)
	}
	if len(remaining) != 0 || len(entries) != 42 {
		t.Fatalf("選定漏れ %v", remaining)
	}
}

func TestFourChoices(t *testing.T) {
	bank, err := RenderFour()
	if err != nil {
		t.Fatal(err)
	}
	seen := map[[32]byte]bool{}
	for _, item := range bank {
		for _, take := range item.Takes {
			clip, err := DecodeWAV(take.WAV)
			if err != nil {
				t.Fatal(err)
			}
			level := LUFS(clip.Rate, clip.Chans)
			key := sha256.Sum256(take.WAV)
			if seen[key] || take.Label == "" || !(math.Abs(level-item.Takes[0].LUFS) < .1 && math.Abs(level+20) < 6 && dBFS(truePeakOf(clip.Chans...)) <= -1.95) {
				t.Errorf("比較音の重複または音量異常 %s %s %g", item.ID, take.Label, level)
			}
			seen[key] = true
		}
	}
	if len(seen) != 32 {
		t.Errorf("比較音の数 %d", len(seen))
	}
}
