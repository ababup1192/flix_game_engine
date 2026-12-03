package texfetch

import (
	"encoding/json"
	"fmt"
	"strings"

	"github.com/ababup1192/flix_game_engine/go/internal/teximport"
)

// ambientCG は ambientCG（CC0）の公開 API。材質 1 つを zip 1 つ（大きさ × 形式ごと）で配る。
// zip の中のファイル名（_Color・_NormalGL・_Roughness・_AmbientOcclusion・_Metalness）の当てはめは teximport の表に任せる。
type ambientCG struct{}

const ambientCGAPI = "https://ambientcg.com/api/v2/full_json"

func (ambientCG) Plan(get Getter, id, res string) (Remote, error) {
	b, err := get(ambientCGAPI + "?id=" + id + "&include=downloadData")
	if err != nil {
		return Remote{}, fmt.Errorf("API を引けない: %w", err)
	}
	return planAmbientCG(id, res, b)
}

func planAmbientCG(id, res string, body []byte) (Remote, error) {
	var resp struct {
		FoundAssets []struct {
			AssetID       string `json:"assetId"`
			DisplayName   string `json:"displayName"`
			ShortLink     string `json:"shortLink"`
			DownloadFolds struct {
				Default struct {
					Categories struct {
						Zip struct {
							Downloads []struct {
								Attribute    string `json:"attribute"`
								DownloadLink string `json:"downloadLink"`
							} `json:"downloads"`
						} `json:"zip"`
					} `json:"downloadFiletypeCategories"`
				} `json:"default"`
			} `json:"downloadFolders"`
		} `json:"foundAssets"`
	}
	if err := json.Unmarshal(body, &resp); err != nil {
		return Remote{}, fmt.Errorf("API の答えを読めない: %w", err)
	}
	if len(resp.FoundAssets) == 0 {
		return Remote{}, fmt.Errorf("ambientcg に %s が無い（id は Rock030 のような字）", id)
	}
	a := resp.FoundAssets[0]
	// 法線と粗さを JPEG の乱れで傷めない PNG を先に選ぶ。
	var link string
	var have []string
	for _, want := range []string{"-PNG", "-JPG"} {
		for _, d := range a.DownloadFolds.Default.Categories.Zip.Downloads {
			have = append(have, d.Attribute)
			if strings.EqualFold(d.Attribute, res+want) {
				link = d.DownloadLink
			}
		}
		if link != "" {
			break
		}
	}
	if link == "" {
		return Remote{}, fmt.Errorf("%s の大きさ %s の zip が無い（ある物: %s）", id, res, strings.Join(have, ", "))
	}
	page := a.ShortLink
	if page == "" {
		page = "https://ambientcg.com/view?id=" + a.AssetID
	}
	return Remote{
		Archive: link,
		Meta: teximport.Meta{
			Name: a.DisplayName, Authors: map[string]string{"ambientCG": ""},
			Page: page, License: "CC0 1.0", LicenseURL: "https://creativecommons.org/publicdomain/zero/1.0/",
		},
	}, nil
}
