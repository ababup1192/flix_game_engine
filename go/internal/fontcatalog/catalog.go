// Package fontcatalog は fge font が扱う書体の一覧と、取得・照合・ゲームへの書き込み。
package fontcatalog

import (
	_ "embed"
	"encoding/json"
	"fmt"
	"strings"
)

//go:embed catalog.json
var catalogJSON []byte

const rawBase = "https://raw.githubusercontent.com/google/fonts/"

type File struct {
	Weight  string `json:"weight,omitempty"`
	Path    string `json:"path"`
	Bytes   int64  `json:"bytes"`
	GitSHA1 string `json:"gitSha1"`
	SHA256  string `json:"sha256"`
}

type Entry struct {
	ID        string   `json:"id"`
	Name      string   `json:"name"`
	Category  string   `json:"category"`
	License   string   `json:"license"`
	Reserved  string   `json:"reserved"`
	Roles     []string `json:"roles"`
	Moods     []string `json:"moods"`
	PixelSize int      `json:"pixelSize"`
	Bundled   bool     `json:"bundled"`
	Files     []File   `json:"files"`
	// LicenseFile は公式のライセンス文。同梱の書体で全文がまだ無ければ空。
	LicenseFile File `json:"licenseFile"`
	// Missing はよく使う記号のうち書体に無い字。
	Missing string `json:"missing,omitempty"`
}

type Catalog struct {
	Commit string  `json:"commit"`
	Fonts  []Entry `json:"fonts"`
}

func Load() Catalog {
	var c Catalog
	if err := json.Unmarshal(catalogJSON, &c); err != nil {
		panic("fontcatalog: catalog.json が読めない: " + err.Error())
	}
	return c
}

func (c Catalog) URL(f File) string { return rawBase + c.Commit + "/" + f.Path }

func (c Catalog) Find(id string) (Entry, bool) {
	for _, e := range c.Fonts {
		if strings.EqualFold(e.ID, id) || strings.EqualFold(e.Name, id) {
			return e, true
		}
	}
	return Entry{}, false
}

// Search は語の全部に当たる書体を一覧の順で返す（語が無ければ全部）。
func (c Catalog) Search(words []string) []Entry {
	var out []Entry
	for _, e := range c.Fonts {
		hay := strings.ToLower(strings.Join(append(append([]string{e.ID, e.Name, e.Category}, e.Roles...), e.Moods...), "\n"))
		ok := true
		for _, w := range words {
			ok = ok && strings.Contains(hay, strings.ToLower(w))
		}
		if ok {
			out = append(out, e)
		}
	}
	return out
}

func (e Entry) Weight(name string) (File, bool) {
	for _, f := range e.Files {
		if strings.EqualFold(f.Weight, name) {
			return f, true
		}
	}
	return File{}, false
}

func (e Entry) Weights() []string {
	var out []string
	for _, f := range e.Files {
		out = append(out, f.Weight)
	}
	return out
}

// perSheet は一覧の絵 1 枚に載る書体の数（左上・右上・左下・右下の順で catalog.json の順）。
const perSheet = 4

// Sample は id の見本が載る一覧の絵（engine の根から）と、その中の位置。
func (c Catalog) Sample(id string) (file, place string) {
	for i, e := range c.Fonts {
		if e.ID == id {
			k := i % perSheet
			return fmt.Sprintf("docs/gallery/fonts/sheet-%d.png", i/perSheet+1),
				[]string{"左上", "右上", "左下", "右下"}[k]
		}
	}
	return "", ""
}

func MB(n int64) float64 { return float64(n) / 1e6 }
