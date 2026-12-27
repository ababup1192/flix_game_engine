package fontcatalog

import (
	"encoding/binary"
	"encoding/json"
	"fmt"
	"os"
	"path/filepath"
	"slices"
	"strings"
	"unicode"
)

// coverage は TrueType の cmap（format 4・12）を読み、その字があるかを返す関数にする。
func coverage(font []byte) (func(rune) bool, error) {
	bad := fmt.Errorf("書体の cmap が読めません")
	u16 := func(at int) int {
		if at < 0 || at+2 > len(font) {
			return 0
		}
		return int(binary.BigEndian.Uint16(font[at:]))
	}
	u32 := func(at int) int {
		if at < 0 || at+4 > len(font) {
			return 0
		}
		return int(binary.BigEndian.Uint32(font[at:]))
	}
	cmap := 0
	for i := 0; i < u16(4); i++ {
		if rec := 12 + 16*i; rec+16 <= len(font) && string(font[rec:rec+4]) == "cmap" {
			cmap = u32(rec + 8)
		}
	}
	if cmap == 0 {
		return nil, bad
	}
	var ranges [][2]rune
	for i := 0; i < u16(cmap+2); i++ {
		sub := cmap + u32(cmap+4+8*i+4)
		switch u16(sub) {
		case 4:
			n := u16(sub+6) / 2
			for s := 0; s < n; s++ {
				end, start := u16(sub+14+2*s), u16(sub+16+2*n+2*s)
				if start <= end && start != 0xFFFF {
					ranges = append(ranges, [2]rune{rune(start), rune(end)})
				}
			}
		case 12:
			for g := 0; g < u32(sub+12); g++ {
				at := sub + 16 + 12*g
				if at+12 > len(font) {
					break
				}
				ranges = append(ranges, [2]rune{rune(u32(at)), rune(u32(at + 4))})
			}
		}
	}
	if len(ranges) == 0 {
		return nil, bad
	}
	return func(r rune) bool {
		for _, x := range ranges {
			if r >= x[0] && r <= x[1] {
				return true
			}
		}
		return false
	}, nil
}

// missingDocGlyphs はゲームの assets の JSON の値に出る字のうち、書体に無い物。
func missingDocGlyphs(game string, has func(rune) bool) []rune {
	seen := map[rune]bool{}
	var walk func(v any)
	walk = func(v any) {
		switch x := v.(type) {
		case string:
			for _, r := range x {
				if unicode.IsGraphic(r) && !unicode.IsSpace(r) && !has(r) {
					seen[r] = true
				}
			}
		case []any:
			for _, y := range x {
				walk(y)
			}
		case map[string]any:
			for k, y := range x {
				if !strings.HasPrefix(k, "//") {
					walk(y)
				}
			}
		}
	}
	files, _ := filepath.Glob(filepath.Join(game, "assets", "*.json"))
	for _, f := range files {
		if strings.HasSuffix(f, ".schema.json") {
			continue
		}
		var v any
		if b, err := os.ReadFile(f); err == nil && json.Unmarshal(b, &v) == nil {
			walk(v)
		}
	}
	var out []rune
	for r := range seen {
		out = append(out, r)
	}
	slices.Sort(out)
	return out
}

// punctuation は日本語の文言でよく使い、書体によって抜ける記号。
const punctuation = "―—…‥〜～・、。！？「」『』（）％※→←↑↓×♪★"

func missingPunctuation(has func(rune) bool) string {
	var out []rune
	for _, r := range punctuation {
		if !has(r) {
			out = append(out, r)
		}
	}
	return string(out)
}

// joyo は engine の常用漢字の表の字（表が無ければ空）。
func joyo(engine string) []rune {
	b, err := os.ReadFile(filepath.Join(engine, "engine", "src", "core", "JoyoKanji.flix"))
	if err != nil {
		return nil
	}
	var out []rune
	seen := map[rune]bool{}
	for _, line := range strings.Split(string(b), "\n") {
		if strings.HasPrefix(strings.TrimSpace(line), "//") {
			continue
		}
		for _, r := range line {
			if unicode.Is(unicode.Han, r) && !seen[r] {
				seen[r] = true
				out = append(out, r)
			}
		}
	}
	return out
}

func glyphReport(engine, game, name string, font []byte) []string {
	has, err := coverage(font)
	if err != nil {
		return []string{name + ": " + err.Error()}
	}
	var out []string
	if lacks := missingPunctuation(has); lacks != "" {
		out = append(out, fmt.Sprintf("%s: よく使う記号のうち %s がありません（文言で使わないか、別の書体にする）", name, lacks))
	}
	missing := 0
	all := joyo(engine)
	for _, r := range all {
		if !has(r) {
			missing++
		}
	}
	if missing > 0 {
		out = append(out, fmt.Sprintf("%s: 常用漢字 %d 字のうち %d 字がありません", name, len(all), missing))
	}
	if doc := missingDocGlyphs(game, has); len(doc) > 0 {
		out = append(out, fmt.Sprintf("%s: assets の文言にある %d 字がありません（%s）", name, len(doc), string(doc[:min(len(doc), 12)])))
	}
	return out
}
