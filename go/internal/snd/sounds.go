package snd

// sounds: snd build の終わりに、ゲームの project.json の sounds を台本（art/*.snd.star）が書いた音の名前から足す。
// 既存の項目と project.json の他の所は 1 バイトも変えない（足す行を sounds の ] の前へ差し込むだけ）。
// WhyNot: Sound.flix の enum は書かない（Flix の型は人が決める）。差は snd build --check が報告する。

import (
	"encoding/json"
	"fmt"
	"os"
	"path/filepath"
	"regexp"
	"sort"
	"strings"
)

// soundEntry は project.json の sounds の 1 項目になる音。
type soundEntry struct {
	Name    string
	Path    string
	Looping bool
}

// soundOf は wav を書いた spec から sounds の項目を作る。名前は target の WAV の名前（拡張子なし）。
func soundOf(s *spec) soundEntry {
	name := strings.TrimSuffix(filepath.Base(s.Target), ".wav")
	return soundEntry{Name: name, Path: strings.TrimPrefix(s.Target, "//"), Looping: s.Kind == "bgm"}
}

// addSounds は project.json の sounds に、まだ無い名前の項目を足す。足した名前を返す（既にあれば何もしない）。
func addSounds(workRoot string, entries []soundEntry) ([]string, error) {
	p := filepath.Join(workRoot, "project.json")
	data, err := os.ReadFile(p)
	if err != nil {
		if os.IsNotExist(err) {
			return nil, nil
		}
		return nil, err
	}
	out, added, err := insertSounds(string(data), entries)
	if err != nil {
		return nil, fmt.Errorf("%s: %v", p, err)
	}
	if len(added) > 0 {
		if err := os.WriteFile(p, []byte(out), 0o644); err != nil {
			return nil, err
		}
	}
	return added, nil
}

// insertSounds は text の "sounds" 配列の終わりへ足す行を差し込む。
func insertSounds(text string, entries []soundEntry) (string, []string, error) {
	var doc struct {
		Sounds *[]struct {
			Name string `json:"name"`
		} `json:"sounds"`
	}
	if err := json.Unmarshal([]byte(text), &doc); err != nil {
		return "", nil, err
	}
	if doc.Sounds == nil {
		return "", nil, fmt.Errorf("sounds の欄が無い")
	}
	have := map[string]bool{}
	for _, s := range *doc.Sounds {
		have[s.Name] = true
	}
	var added []string
	var lines []string
	for _, e := range entries {
		if have[e.Name] {
			continue
		}
		have[e.Name] = true
		added = append(added, e.Name)
		n, _ := json.Marshal(e.Name)
		pa, _ := json.Marshal(e.Path)
		lines = append(lines, fmt.Sprintf(`{"name": %s, "path": %s, "looping": %t}`, n, pa, e.Looping))
	}
	if len(added) == 0 {
		return text, nil, nil
	}
	open, closeAt, err := soundsArray(text)
	if err != nil {
		return "", nil, err
	}
	body := text[open+1 : closeAt]
	trimmed := strings.TrimRight(body, " \t\r\n")
	// 項目の字下げ・] の字下げは、既存の最後の項目と ] の行から借りる。
	itemIndent, closeIndent := "    ", "  "
	if i := strings.LastIndex(text[:closeAt], "\n"); i >= 0 {
		closeIndent = leadingSpace(text[i+1 : closeAt])
		itemIndent = closeIndent + "  "
		if j := strings.LastIndex(strings.TrimRight(text[:closeAt], " \t\r\n"), "\n"); j >= 0 && strings.TrimSpace(trimmed) != "" {
			itemIndent = leadingSpace(strings.TrimRight(text[:closeAt], " \t\r\n")[j+1:])
		}
	}
	var b strings.Builder
	b.WriteString(text[:open+1])
	b.WriteString(trimmed)
	for i, l := range lines {
		if i > 0 || strings.TrimSpace(trimmed) != "" {
			b.WriteString(",")
		}
		b.WriteString("\n" + itemIndent + l)
	}
	b.WriteString("\n" + closeIndent + text[closeAt:])
	return b.String(), added, nil
}

func leadingSpace(s string) string {
	return s[:len(s)-len(strings.TrimLeft(s, " \t"))]
}

// soundsArray は "sounds" の [ と対の ] の位置。文字列の中の括弧は数えない。
func soundsArray(text string) (int, int, error) {
	// 先頭の { から深さ 1 の鍵だけを見て "sounds" を探す。
	depth, i := 0, 0
	for i < len(text) {
		c := text[i]
		switch {
		case c == '"':
			end := stringEnd(text, i)
			if depth == 1 && text[i+1:end] == "sounds" {
				j := end + 1
				for j < len(text) && (text[j] == ' ' || text[j] == ':' || text[j] == '\n' || text[j] == '\t' || text[j] == '\r') {
					j++
				}
				if j < len(text) && text[j] == '[' {
					k, d := j+1, 1
					for k < len(text) && d > 0 {
						switch text[k] {
						case '"':
							k = stringEnd(text, k)
						case '[':
							d++
						case ']':
							d--
						}
						k++
					}
					return j, k - 1, nil
				}
			}
			i = end
		case c == '{' || c == '[':
			depth++
		case c == '}' || c == ']':
			depth--
		}
		i++
	}
	return 0, 0, fmt.Errorf("sounds の配列が見つからない")
}

// stringEnd は i（開き "）に対する閉じ " の位置。
func stringEnd(text string, i int) int {
	for j := i + 1; j < len(text); j++ {
		if text[j] == '\\' {
			j++
		} else if text[j] == '"' {
			return j
		}
	}
	return len(text) - 1
}

var flixSoundName = regexp.MustCompile(`case\s+\w+\.\w+\s*=>\s*"([^"]+)"`)

// soundDiff は src/Sound.flix の enum の名前（seName・bgmName の match の文字列）と project.json の sounds の差。
type soundDiff struct {
	OnlyFlix    []string `json:"onlyFlix"`    // Sound.flix にあって sounds に無い（鳴らすと見つからない）
	OnlySounds  []string `json:"onlySounds"`  // sounds にあって Sound.flix に無い（Flix から鳴らせない）
	SoundsCount int      `json:"soundsCount"` // 比べた sounds の数
}

func (d soundDiff) empty() bool { return len(d.OnlyFlix) == 0 && len(d.OnlySounds) == 0 }

// diffSounds は workRoot の Sound.flix と project.json を比べる。どちらかが無ければ ok=false。
func diffSounds(workRoot string) (soundDiff, bool, error) {
	flix, err := os.ReadFile(filepath.Join(workRoot, "src", "Sound.flix"))
	if err != nil {
		return soundDiff{}, false, nil
	}
	proj, err := os.ReadFile(filepath.Join(workRoot, "project.json"))
	if err != nil {
		return soundDiff{}, false, nil
	}
	var doc struct {
		Sounds []struct {
			Name string `json:"name"`
		} `json:"sounds"`
	}
	if err := json.Unmarshal(proj, &doc); err != nil {
		return soundDiff{}, false, fmt.Errorf("project.json: %v", err)
	}
	inFlix, inJSON := map[string]bool{}, map[string]bool{}
	for _, m := range flixSoundName.FindAllStringSubmatch(string(flix), -1) {
		inFlix[m[1]] = true
	}
	for _, s := range doc.Sounds {
		inJSON[s.Name] = true
	}
	d := soundDiff{SoundsCount: len(inJSON)}
	for n := range inFlix {
		if !inJSON[n] {
			d.OnlyFlix = append(d.OnlyFlix, n)
		}
	}
	for n := range inJSON {
		if !inFlix[n] {
			d.OnlySounds = append(d.OnlySounds, n)
		}
	}
	sort.Strings(d.OnlyFlix)
	sort.Strings(d.OnlySounds)
	return d, true, nil
}

func (d soundDiff) text() string {
	if d.empty() {
		return "sounds: Sound.flix の名前と project.json の sounds は揃っている\n"
	}
	var b strings.Builder
	if len(d.OnlyFlix) > 0 {
		fmt.Fprintf(&b, "sounds: Sound.flix にだけある名前 %s（project.json の sounds へ足す。bin/fge snd build で足る）\n", strings.Join(d.OnlyFlix, "・"))
	}
	if len(d.OnlySounds) > 0 {
		fmt.Fprintf(&b, "sounds: project.json の sounds にだけある名前 %s（Sound.flix の enum と seName・bgmName へ足す）\n", strings.Join(d.OnlySounds, "・"))
	}
	return b.String()
}
