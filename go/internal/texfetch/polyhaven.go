package texfetch

import (
	"crypto/md5"
	"encoding/hex"
	"encoding/json"
	"fmt"
	"sort"
	"strings"

	"github.com/ababup1192/flix_game_engine/go/internal/teximport"
)

func md5Hex(b []byte) string {
	h := md5.Sum(b)
	return hex.EncodeToString(h[:])
}

// polyHaven は Poly Haven（CC0）の公開 API。
// files の答えは 鍵（Diffuse・nor_gl など）→ 大きさ（1k・2k）→ 形式（jpg・png）→ { url, md5 }。
// 鍵は取り先の中の名前なので、絵の役への当てはめは teximport の名前の表に任せ、ここでは鍵に形式を付けて渡すだけ。
type polyHaven struct{}

const polyHavenAPI = "https://api.polyhaven.com"

type phEntry struct {
	URL string `json:"url"`
	MD5 string `json:"md5"`
}

func (polyHaven) Plan(get Getter, id, res string) (Remote, error) {
	filesJSON, err := get(polyHavenAPI + "/files/" + id)
	if err != nil {
		return Remote{}, fmt.Errorf("files を引けない（id は合っているか）: %w", err)
	}
	return planFromAPI(get, id, res, filesJSON)
}

func planFromAPI(get Getter, id, res string, filesJSON []byte) (Remote, error) {
	var rawFiles map[string]json.RawMessage
	if err := json.Unmarshal(filesJSON, &rawFiles); err != nil {
		return Remote{}, fmt.Errorf("files の答えを読めない: %w", err)
	}
	// 絵の形（鍵 → 大きさ → 形式）でない物（将来の鍵）は読み飛ばす。
	files := map[string]map[string]map[string]phEntry{}
	for k, raw := range rawFiles {
		var byRes map[string]map[string]phEntry
		if json.Unmarshal(raw, &byRes) == nil {
			files[k] = byRes
		}
	}
	var r Remote
	resSeen := map[string]bool{}
	keys := make([]string, 0, len(files))
	for k := range files {
		keys = append(keys, k)
	}
	sort.Strings(keys)
	for _, key := range keys {
		for rs, byFmt := range files[key] {
			resSeen[rs] = true
			if rs != res {
				continue
			}
			for _, fm := range []string{"png", "jpg"} { // exr・blend・gltf などは絵として使わない
				if e, ok := byFmt[fm]; ok && e.URL != "" {
					r.Files = append(r.Files, RemoteFile{Name: key + "." + fm, URL: e.URL, MD5: e.MD5})
				}
			}
		}
	}
	if len(r.Files) == 0 {
		var have []string
		for rs := range resSeen {
			have = append(have, rs)
		}
		sort.Strings(have)
		return Remote{}, fmt.Errorf("%s の大きさ %s の絵が無い（ある大きさ: %s）", id, res, strings.Join(have, ", "))
	}

	infoJSON, err := get(polyHavenAPI + "/info/" + id)
	if err != nil {
		return Remote{}, fmt.Errorf("info を引けない: %w", err)
	}
	var info struct {
		Name    string            `json:"name"`
		Authors map[string]string `json:"authors"`
	}
	if err := json.Unmarshal(infoJSON, &info); err != nil {
		return Remote{}, fmt.Errorf("info の答えを読めない: %w", err)
	}
	r.Meta = teximport.Meta{
		Name: info.Name, Authors: info.Authors,
		Page:    "https://polyhaven.com/a/" + id,
		License: "CC0 1.0", LicenseURL: "https://creativecommons.org/publicdomain/zero/1.0/",
	}
	return r, nil
}
