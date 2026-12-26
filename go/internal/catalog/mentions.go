package catalog

import (
	"io/fs"
	"os"
	"path/filepath"
	"slices"
	"strconv"
	"strings"
	"unicode/utf8"
)

// maxMentionFile より大きいファイル・maxMentionLine より長い行は、人が書いた文ではない（生成した表や座標）ので見ない。
const (
	maxMentionFile = 1 << 20
	maxMentionLine = 1000
)

// mentionLine は数の入った行 1 つ。
type mentionLine struct {
	where, text string
	numbers     []float64
}

var halfWidth = strings.NewReplacer("０", "0", "１", "1", "２", "2", "３", "3", "４", "4", "５", "5", "６", "6", "７", "7", "８", "8", "９", "9", "．", ".")

func numbersIn(text string) []float64 {
	var out []float64
	for _, n := range numberRe.FindAllString(halfWidth.Replace(text), -1) {
		if v, err := strconv.ParseFloat(strings.ReplaceAll(n, "_", ""), 64); err == nil {
			out = append(out, v)
		}
	}
	return out
}

// mentionLines は src・test・assets の、数の入った行。
func mentionLines(root string) ([]mentionLine, error) {
	var out []mentionLine
	for _, dir := range []string{"src", "test", "assets"} {
		top := filepath.Join(root, dir)
		if _, err := os.Stat(top); os.IsNotExist(err) {
			continue
		}
		err := filepath.WalkDir(top, func(p string, d fs.DirEntry, err error) error {
			if err != nil || d.IsDir() || !slices.Contains([]string{".flix", ".json", ".yarn", ".txt", ".md", ".csv"}, filepath.Ext(p)) {
				return err
			}
			if info, err := d.Info(); err != nil || info.Size() > maxMentionFile {
				return err
			}
			b, err := os.ReadFile(p)
			if err != nil {
				return err
			}
			rel, err := filepath.Rel(root, p)
			if err != nil {
				return err
			}
			for i, line := range strings.Split(string(b), "\n") {
				if len(line) > maxMentionLine {
					continue
				}
				if ns := numbersIn(line); len(ns) > 0 {
					out = append(out, mentionLine{at(filepath.ToSlash(rel), i+1), strings.TrimSpace(line), ns})
				}
			}
			return nil
		})
		if err != nil {
			return nil, err
		}
	}
	return out, nil
}

// addMentions は、項目の名前と値の数が同じ行に出てくる文（台詞・手引き・テスト）を項目へ入れる。値を直す時に一緒に直す候補。
func (b *Book) addMentions(root string) error {
	lines, err := mentionLines(root)
	if err != nil {
		return err
	}
	for s := range b.Sections {
		for i := range b.Sections[s].Items {
			it := &b.Sections[s].Items[i]
			if utf8.RuneCountInString(it.Name) < 2 {
				continue
			}
			known := map[string]bool{it.Where: true}
			var values []float64
			for _, f := range it.Facts {
				known[f.Where] = true
				// 数が 2 つ以上ある値は、どの数の事か決められない。
				if ns := numbersIn(f.Value); f.Where != "" && len(ns) == 1 {
					values = append(values, ns[0])
				}
			}
			for _, l := range lines {
				if !known[l.where] && strings.Contains(l.text, it.Name) && slices.ContainsFunc(values, func(v float64) bool { return slices.Contains(l.numbers, v) }) {
					it.Mentions = append(it.Mentions, Mention{l.where, l.text})
				}
			}
		}
	}
	return nil
}
