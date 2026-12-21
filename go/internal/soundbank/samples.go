package soundbank

import (
	"embed"
	"fmt"
	"strings"
)

//go:embed samples/*.wav
var samples embed.FS

func Sample(id string) ([]byte, error) {
	if id == "" || len(id) > 64 || strings.Trim(id, "abcdefghijklmnopqrstuvwxyz0123456789_") != "" {
		return nil, fmt.Errorf("不正な素材 ID %q", id)
	}
	data, err := samples.ReadFile("samples/" + id + ".wav")
	if err != nil {
		return nil, fmt.Errorf("内蔵素材 %q がありません", id)
	}
	return data, nil
}

var HybridCatalog = func() []Preset {
	var items []Preset
	for _, p := range Catalog {
		switch p.ID {
		case "cursor", "bow", "ice", "shield", "wood", "stone", "glass", "metal", "pot", "grass", "gravel", "plank", "water", "snow", "rain", "campfire", "drop", "bird", "shot", "reload", "shell", "ricochet", "blast":
			items = append(items, p)
		}
	}
	return items
}()

//go:embed samples.csv
var SampleIndex []byte

const Credit = "Kenney Impact Sounds (CC0) · Freesound CC0 clips, edited excerpts from FSD50K by E. Fonseca, X. Favory, J. Pons, F. Font & X. Serra (https://doi.org/10.5281/zenodo.4060432), compilation CC BY 4.0 https://creativecommons.org/licenses/by/4.0/"
