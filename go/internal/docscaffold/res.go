package docscaffold

import (
	"fmt"
	"regexp"
	"strings"
)

var (
	typeStartPat = regexp.MustCompile(`^\s*pub type alias Res = \{\s*$`)
	closePat     = regexp.MustCompile(`^\s*\}\s*$`)
	defaultsPat  = regexp.MustCompile(`^(\s*)pub def defaults\(`)
	docRowsPat   = regexp.MustCompile(`^\s*pub def docRows\(`)
)

// AddToRes は Res.flix へ 3 行（型の欄・defaults・docRows の 1 行）を足した全文を返す。
// 3 か所のどれかが見つからない・形が読めない時は missing に見つからなかった所の名前を返し、何も足さない（壊れた Res を半端に書き換えない）。
func AddToRes(src string, d Doc) (out string, missing []string, err error) {
	if !strings.Contains(src, "mod Res") {
		return "", []string{"型の欄", "defaults", "docRows"}, nil
	}
	if regexp.MustCompile(`(?m)^\s*` + d.ID + ` = `).MatchString(src) {
		return "", nil, fmt.Errorf("Res に欄 %s が既にあります（足し直さない）", d.ID)
	}
	lines := strings.Split(src, "\n")
	typeField, defaultsField, row := d.ResLines()
	steps := []struct {
		name string
		edit func([]string) ([]string, bool)
	}{
		{"型の欄", func(ls []string) ([]string, bool) { return addTypeField(ls, typeField) }},
		{"defaults", func(ls []string) ([]string, bool) { return addDefaultsField(ls, defaultsField) }},
		{"docRows", func(ls []string) ([]string, bool) { return addRow(ls, row) }},
	}
	for _, s := range steps {
		next, ok := s.edit(lines)
		if !ok {
			missing = append(missing, s.name)
			continue
		}
		lines = next
	}
	if len(missing) > 0 {
		return "", missing, nil
	}
	return strings.Join(lines, "\n"), nil, nil
}

func indexFrom(lines []string, from int, pat *regexp.Regexp) int {
	for i := from; i < len(lines); i++ {
		if pat.MatchString(lines[i]) {
			return i
		}
	}
	return -1
}

// lastBodyLine は from（閉じ括弧の行）の手前で、空でも注釈でもない最後の行。
func lastBodyLine(lines []string, closeAt int) int {
	for i := closeAt - 1; i >= 0; i-- {
		if t := strings.TrimSpace(lines[i]); t != "" && !strings.HasPrefix(t, "//") {
			return i
		}
	}
	return -1
}

func indentOf(s string) string { return s[:len(s)-len(strings.TrimLeft(s, " \t"))] }

func insertAfter(lines []string, at int, line string) []string {
	out := append([]string{}, lines[:at+1]...)
	out = append(out, line)
	return append(out, lines[at+1:]...)
}

// addAfterLast は閉じ括弧の行の手前の最後の行へ「,」を足し、同じ字下げで newLine の次の行を足す。注釈つきの行は読み違えるので断る。
func addAfterLast(lines []string, closeAt int, newLine string) ([]string, bool) {
	last := lastBodyLine(lines, closeAt)
	if last < 0 || strings.Contains(lines[last], "//") {
		return nil, false
	}
	out := append([]string{}, lines...)
	if !strings.HasSuffix(strings.TrimRight(out[last], " \t"), ",") {
		out[last] = strings.TrimRight(out[last], " \t") + ","
	}
	return insertAfter(out, last, indentOf(lines[last])+newLine), true
}

func addTypeField(lines []string, field string) ([]string, bool) {
	start := indexFrom(lines, 0, typeStartPat)
	if start < 0 {
		return nil, false
	}
	end := indexFrom(lines, start+1, closePat)
	if end < 0 {
		return nil, false
	}
	return addAfterLast(lines, end, field)
}

func addRow(lines []string, row string) ([]string, bool) {
	start := indexFrom(lines, 0, docRowsPat)
	if start < 0 {
		return nil, false
	}
	list := -1
	for i := start; i < len(lines) && list < 0; i++ {
		if strings.Contains(lines[i], "List#{") {
			list = i
		}
	}
	if list < 0 || strings.Contains(lines[list], "}") {
		return nil, false
	}
	end := indexFrom(lines, list+1, closePat)
	if end < 0 || lastBodyLine(lines, end) <= list {
		return nil, false
	}
	return addAfterLast(lines, end, row)
}

// addDefaultsField は defaults の本体の最後の行が record の閉じ括弧「}」で終わる形だけ読む。
func addDefaultsField(lines []string, field string) ([]string, bool) {
	start := indexFrom(lines, 0, defaultsPat)
	if start < 0 {
		return nil, false
	}
	base := len(indentOf(lines[start]))
	end := len(lines)
	for i := start + 1; i < len(lines); i++ {
		if strings.TrimSpace(lines[i]) != "" && len(indentOf(lines[i])) <= base {
			end = i
			break
		}
	}
	last := lastBodyLine(lines, end)
	if last <= start || strings.Contains(lines[last], "//") {
		return nil, false
	}
	t := strings.TrimRight(lines[last], " \t")
	if !strings.HasSuffix(t, "}") {
		return nil, false
	}
	head := strings.TrimRight(strings.TrimSuffix(t, "}"), " \t")
	if strings.TrimSpace(head) == "" || strings.HasSuffix(head, "{") {
		return nil, false
	}
	out := append([]string{}, lines...)
	out[last] = head + ", " + field + " }"
	return out, true
}

// MissingMessage は見つからなかった時の標準出力（足す 3 行と次の 1 手）。
func MissingMessage(d Doc, missing []string) string {
	typeField, defaultsField, row := d.ResLines()
	var b strings.Builder
	fmt.Fprintf(&b, "doc new: src/Res.flix の %s が見つからない（または形が読めない）ので、何も書かずに止めました。\n", strings.Join(missing, "・"))
	b.WriteString("src/Res.flix へ次の 3 行を足してください:\n")
	fmt.Fprintf(&b, "  型の欄    （pub type alias Res = { … } の中）  %s\n", typeField)
	fmt.Fprintf(&b, "  defaults  （pub def defaults の record の中）  %s\n", defaultsField)
	fmt.Fprintf(&b, "  docRows   （pub def docRows の List#{ … } の中）  %s\n", row)
	fmt.Fprintf(&b, "次の 1 手: 3 行を貼ってから、同じ doc new を流し直す（%s は書かずに残さない・まだ書いていません）。\n", "src/doc/"+d.Mod()+".flix")
	fmt.Fprintf(&b, "決まり: ファイルは src/doc/%s.flix・mod 名は %s。\n", d.Mod(), d.Mod())
	return b.String()
}
