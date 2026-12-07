package explainerror

// 構文エラーの行から、名前の位置に置かれた予約語を拾う。
//
// WhyNot: 括弧・カンマ・`=` の隣というだけでは決めない。式の頭の語（`= if`・`(match`・`, true`・`(not x)`・
// `= new`）を予約語の誤用と読む誤報が出るため。名前を「置く」位置（引数・型注釈の `:` の前、record の欄、
// `#` の読み、let・def の直後、case X( の直後）だけを数え、どれにも当たらなければ名指さない側へ倒す。

import (
	"regexp"
	"strings"
)

var (
	identRe    = regexp.MustCompile(`[A-Za-z_][A-Za-z0-9_]*`)
	caseOpenRe = regexp.MustCompile(`\bcase\s+[A-Z][A-Za-z0-9_.]*\($`)
	prevWordRe = regexp.MustCompile(`([A-Za-z_][A-Za-z0-9_]*)$`)
	// literalWords は名前の位置に置けない語（リテラル）。case Some(true) の true を束縛名と読まない。
	literalWords = map[string]bool{"true": true, "false": true, "null": true}
)

// cleanSource は .flix の字から、文字列・文字・行コメント・ブロックコメントを同じ長さの空白に替えた行の並びを返す。
// 行をまたぐ /* */ の状態は上から持ち回る。
func cleanSource(lines []string) []string {
	out := make([]string, len(lines))
	inBlock := false
	for li, line := range lines {
		b := []byte(line)
		i := 0
		blank := func(from, to int) {
			for k := from; k < to && k < len(b); k++ {
				if b[k] != '\t' {
					b[k] = ' '
				}
			}
		}
		for i < len(b) {
			switch {
			case inBlock:
				if i+1 < len(b) && b[i] == '*' && b[i+1] == '/' {
					blank(i, i+2)
					i += 2
					inBlock = false
				} else {
					blank(i, i+1)
					i++
				}
			case b[i] == '/' && i+1 < len(b) && b[i+1] == '/':
				blank(i, len(b))
				i = len(b)
			case b[i] == '/' && i+1 < len(b) && b[i+1] == '*':
				inBlock = true
				blank(i, i+2)
				i += 2
			case b[i] == '"':
				j := i + 1
				for j < len(b) && b[j] != '"' {
					if b[j] == '\\' {
						j++
					}
					j++
				}
				end := j + 1
				if end > len(b) {
					end = len(b)
				}
				blank(i, end)
				i = end
			case b[i] == '\'':
				// 文字リテラル 'a'・'\n'。型変数の ' は Flix に無い。
				if j := charLiteralEnd(b, i); j > 0 {
					blank(i, j)
					i = j
				} else {
					i++
				}
			default:
				i++
			}
		}
		out[li] = string(b)
	}
	return out
}

func charLiteralEnd(b []byte, i int) int {
	if i+2 < len(b) && b[i+1] != '\\' && b[i+2] == '\'' {
		return i + 3
	}
	if i+3 < len(b) && b[i+1] == '\\' && b[i+3] == '\'' {
		return i + 4
	}
	return 0
}

// isNamePosition は line の [start,end) の語が、名前を置く位置にあるか。
func isNamePosition(line string, start, end int) bool {
	w := line[start:end]
	if literalWords[w] {
		return false
	}
	prev := strings.TrimRight(line[:start], " \t")
	next := strings.TrimLeft(line[end:], " \t")
	// 規則の段階で外す形: 演算子の隣は名前の位置ではない。
	for _, op := range []string{"::", "==", "=>", "<=", ">=", "!="} {
		if strings.HasSuffix(prev, op) || strings.HasPrefix(next, op) {
			return false
		}
	}
	if strings.HasSuffix(prev, ".") {
		return false
	}
	switch {
	case strings.HasPrefix(next, ":"):
		return true
	case (strings.HasSuffix(prev, "{") || strings.HasSuffix(prev, ",")) && strings.HasPrefix(next, "="):
		return true
	case strings.HasSuffix(prev, "#"):
		return true
	case caseOpenRe.MatchString(prev):
		return true
	}
	if m := prevWordRe.FindStringSubmatch(prev); m != nil && (m[1] == "let" || m[1] == "def") {
		return true
	}
	return false
}

// reservedCandidates は cleaned の 1 行にある、名前の位置の予約語（重複なし・出現順）。
func (r *Rules) reservedCandidates(cleaned string) []string {
	var out []string
	seen := map[string]bool{}
	for _, loc := range identRe.FindAllStringIndex(cleaned, -1) {
		w := cleaned[loc[0]:loc[1]]
		if _, ok := r.Reserved[w]; !ok || seen[w] {
			continue
		}
		if isNamePosition(cleaned, loc[0], loc[1]) {
			seen[w] = true
			out = append(out, w)
		}
	}
	return out
}

// reservedAtLine は構文エラーの行（lineNo は 1 から）とその前 2 行から、名前の位置の予約語を 1 つに絞れたらそれを返す。
// 2 つ以上の候補があれば名指さない。
func (r *Rules) reservedAtLine(src []string, lineNo int) string {
	if lineNo < 1 || lineNo > len(src) {
		return ""
	}
	cleaned := cleanSource(src[:lineNo])
	from := lineNo - 3
	if from < 0 {
		from = 0
	}
	found := map[string]bool{}
	var only string
	for _, l := range cleaned[from:] {
		for _, w := range r.reservedCandidates(l) {
			if !found[w] {
				found[w] = true
				only = w
			}
		}
	}
	if len(found) != 1 {
		return ""
	}
	return only
}
