package docscaffold

import (
	"fmt"
	"regexp"
	"strings"
)

var (
	typeStartPat = regexp.MustCompile(`^\s*pub type alias Res = \{\s*$`)
	typeLinePat  = regexp.MustCompile(`^\s*pub type alias Res = \{.*\}\s*$`)
	closePat     = regexp.MustCompile(`^\s*\}\s*$`)
	defaultsPat  = regexp.MustCompile(`^(\s*)pub def defaults\(`)
	docRowsPat   = regexp.MustCompile(`^\s*pub def docRows\(`)
	resBodyPat   = regexp.MustCompile(`\):\s*Res\s*=\s*`)
	callPat      = regexp.MustCompile(`^(?:Res\.)?([a-z]\w*)\(`)
)

// AddToRes は Res.flix へ 3 行（型の欄・defaults・docRows の 1 行）を足した全文を返す。もうある行は足さない。
// 足す所のどれかが見つからない・形が読めない時は missing に見つからなかった所の名前を返し、何も足さない（壊れた Res を半端に書き換えない）。
func AddToRes(src string, d Doc) (out string, missing []string, err error) {
	if !strings.Contains(src, "mod Res") {
		return "", []string{"型の欄", "defaults", "docRows"}, nil
	}
	typeField, defaultsField, row := d.ResLines()
	lines := strings.Split(src, "\n")
	code := make([]string, len(lines))
	for i, l := range lines {
		code[i] = withoutComment(l)
	}
	written := strings.Join(code, "\n")
	if isFieldTaken(code, d) {
		return "", nil, fmt.Errorf("Res に欄 %s が既にあります（足し直さない）", d.ID)
	}
	steps := []struct {
		name    string
		present string
		edit    func([]string) ([]string, bool)
	}{
		{"型の欄", typeField, func(ls []string) ([]string, bool) { return addTypeField(ls, typeField) }},
		{"defaults", defaultsField, func(ls []string) ([]string, bool) { return addDefaultsField(ls, defaultsField) }},
		{"docRows", d.Mod() + ".file()", func(ls []string) ([]string, bool) { return addRow(ls, row) }},
	}
	for _, s := range steps {
		if regexp.MustCompile(`(^|[^\w.])` + regexp.QuoteMeta(s.present)).MatchString(written) {
			continue
		}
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

// isFieldTaken は、欄の名前がこの Doc と別の物に使われているか（案内どおりに手で足した欄は、この Doc の物と見る）。
func isFieldTaken(code []string, d Doc) bool {
	own := regexp.MustCompile(`^` + regexp.QuoteMeta(d.Mod()) + `\.(Doc\b|defaults\(\))`)
	field := regexp.MustCompile(`^\s*` + d.ID + ` = (.*)$`)
	inLine := regexp.MustCompile(`[{,]\s*` + d.ID + `\s*=\s*(.*)$`)
	for _, l := range code {
		m := field.FindStringSubmatch(l)
		if m == nil && typeLinePat.MatchString(l) {
			m = inLine.FindStringSubmatch(l)
		}
		if m != nil && !own.MatchString(m[1]) {
			return true
		}
	}
	return false
}

// withoutComment は行の「//」から後ろを落とす（文字列の中の // は残す）。
func withoutComment(line string) string {
	inString := false
	for i := 0; i < len(line); i++ {
		switch {
		case inString && line[i] == '\\':
			i++
		case line[i] == '"':
			inString = !inString
		case !inString && strings.HasPrefix(line[i:], "//"):
			return line[:i]
		}
	}
	return line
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
		return addToOneLineType(lines, field)
	}
	end := indexFrom(lines, start+1, closePat)
	if end < 0 {
		return nil, false
	}
	return addAfterLast(lines, end, field)
}

// addToOneLineType は型の欄を 1 行に並べた形（pub type alias Res = { a = A, b = B }）へ足す。
func addToOneLineType(lines []string, field string) ([]string, bool) {
	at := indexFrom(lines, 0, typeLinePat)
	if at < 0 || withoutComment(lines[at]) != lines[at] {
		return nil, false
	}
	line, ok := addToRecord(lines[at][strings.Index(lines[at], "{"):], field)
	if !ok {
		return nil, false
	}
	out := append([]string{}, lines...)
	out[at] = lines[at][:strings.Index(lines[at], "{")] + line
	return out, true
}

// addToRecord は text（{ で始まり、対の } で終わる 1 つの record）の終わりへ欄を足す。
func addToRecord(text, field string) (string, bool) {
	t := strings.TrimRight(text, " \t")
	open, ok := openingOf(t)
	if !ok || open != 0 || t[0] != '{' || isUpdate(t) {
		return "", false
	}
	head := strings.TrimRight(strings.TrimSuffix(t, "}"), " \t")
	if head == "{" || strings.HasSuffix(head, ",") {
		return "", false
	}
	return head + ", " + field + " }", true
}

// openingOf は text の最後の閉じ括弧と対になる開き括弧の位置。
func openingOf(text string) (int, bool) {
	var stack []int
	last := -1
	ok := walk(text, func(i, _ int, c byte) bool {
		switch c {
		case '(', '[', '{':
			stack = append(stack, i)
		case ')', ']', '}':
			if len(stack) == 0 {
				return false
			}
			last = stack[len(stack)-1]
			stack = stack[:len(stack)-1]
			if i == len(text)-1 {
				return true
			}
		}
		return true
	})
	if !ok || len(stack) != 0 || text == "" || !strings.ContainsAny(text[len(text)-1:], ")]}") {
		return 0, false
	}
	return last, true
}

// isUpdate は record（{ … } の全体）が、元の record の一部だけを替える形（{ a = 1 | base }）か。
// WhyNot: この形の終わりへ欄を足さない。「| base, 欄 = …」になり、コンパイルできない。
func isUpdate(record string) bool {
	found := false
	walk(record, func(i, depth int, c byte) bool {
		if c == '|' && depth == 1 && !strings.ContainsAny(record[i+1:min(i+2, len(record))], "|>") && (i == 0 || !strings.ContainsAny(record[i-1:i], "|<")) {
			found = true
		}
		return true
	})
	return found
}

// walk は文字列と「//」の後を飛ばして 1 字ずつ渡す。depth はその字の手前までに開いている括弧の数。visit が false を返すと false で止まる。
func walk(text string, visit func(i, depth int, c byte) bool) bool {
	depth := 0
	inString := false
	for i := 0; i < len(text); i++ {
		c := text[i]
		switch {
		case inString && c == '\\':
			i++
			continue
		case c == '"':
			inString = !inString
			continue
		case inString:
			continue
		case strings.HasPrefix(text[i:], "//"):
			for i < len(text) && text[i] != '\n' {
				i++
			}
			continue
		}
		if !visit(i, depth, c) {
			return false
		}
		switch c {
		case '(', '[', '{':
			depth++
		case ')', ']', '}':
			depth--
		}
	}
	return !inString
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

// addDefaultsField は defaults の record へ欄を足す。defaults が同じ mod の関数に任せている時（= withLevel(…)）は、その関数の record へ足す。
func addDefaultsField(lines []string, field string) ([]string, bool) {
	at := indexFrom(lines, 0, defaultsPat)
	for hops := 0; at >= 0 && hops < 4; hops++ {
		end := bodyEnd(lines, at)
		if name, ok := delegateOf(lines[at:end]); ok {
			at = indexFrom(lines, 0, regexp.MustCompile(`^\s*(?:pub )?def `+name+`\(`))
			continue
		}
		return addToBody(lines, at, end, field)
	}
	return nil, false
}

// bodyEnd は start の def の次の宣言（か mod の終わり）の行。
func bodyEnd(lines []string, start int) int {
	base := len(indentOf(lines[start]))
	for i := start + 1; i < len(lines); i++ {
		if strings.TrimSpace(lines[i]) != "" && len(indentOf(lines[i])) <= base {
			return i
		}
	}
	return len(lines)
}

// delegateOf は def の本体が「関数を 1 つ呼ぶだけ」の時、その名前。Res を返す def だけを見る。
func delegateOf(def []string) (string, bool) {
	code := make([]string, len(def))
	for i, l := range def {
		code[i] = withoutComment(l)
	}
	text := strings.TrimSpace(strings.Join(code, "\n"))
	loc := resBodyPat.FindStringIndex(text)
	if loc == nil {
		return "", false
	}
	body := text[loc[1]:]
	m := callPat.FindStringSubmatch(body)
	if m == nil {
		return "", false
	}
	open, ok := openingOf(body)
	return m[1], ok && open == strings.Index(body, "(")
}

// addToBody は、本体の最後が record の閉じ括弧「}」で終わる形だけ読む。
func addToBody(lines []string, start, end int, field string) ([]string, bool) {
	last := lastBodyLine(lines, end)
	if last < start || strings.Contains(lines[last], "//") {
		return nil, false
	}
	out := append([]string{}, lines...)
	if last == start {
		loc := resBodyPat.FindStringIndex(lines[start])
		if loc == nil {
			return nil, false
		}
		record, ok := addToRecord(lines[start][loc[1]:], field)
		if !ok {
			return nil, false
		}
		out[start] = lines[start][:loc[1]] + record
		return out, true
	}
	t := strings.TrimRight(lines[last], " \t")
	body := strings.TrimRight(strings.Join(lines[start:last+1], "\n"), " \t")
	open, ok := openingOf(body)
	if !strings.HasSuffix(t, "}") || !ok || isUpdate(body[open:]) {
		return nil, false
	}
	head := strings.TrimRight(strings.TrimSuffix(t, "}"), " \t")
	if strings.TrimSpace(head) == "" || strings.HasSuffix(head, "{") {
		return nil, false
	}
	out[last] = head + ", " + field + " }"
	return out, true
}

// MissingMessage は見つからなかった時の標準出力（足す 3 行と次の 1 手）。
func MissingMessage(d Doc, missing []string) string {
	typeField, defaultsField, row := d.ResLines()
	var b strings.Builder
	fmt.Fprintf(&b, "doc new: src/Res.flix の %s が見つからない（または形が読めない）ので、何も書かずに止めました。\n", strings.Join(missing, "・"))
	b.WriteString("src/Res.flix へ次の 3 行のうち、まだ無い物を足してください:\n")
	fmt.Fprintf(&b, "  型の欄    （pub type alias Res = { … } の中）  %s\n", typeField)
	fmt.Fprintf(&b, "  defaults  （pub def defaults か、その呼び先の record の中）  %s\n", defaultsField)
	fmt.Fprintf(&b, "  docRows   （pub def docRows の List#{ … } の中）  %s\n", row)
	fmt.Fprintf(&b, "次の 1 手: 3 行がそろったら、同じ doc new を流し直す（%s はその時に書く。まだ書いていません）。\n", "src/doc/"+d.Mod()+".flix")
	fmt.Fprintf(&b, "決まり: ファイルは src/doc/%s.flix・mod 名は %s。\n", d.Mod(), d.Mod())
	return b.String()
}
