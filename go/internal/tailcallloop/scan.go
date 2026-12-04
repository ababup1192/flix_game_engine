package tailcallloop

// 1 ファイルの本文から「ループの 1 個ぶんが末尾呼び出しで終わる」形を拾う
// (docs/performance.md §13「JIT から外れる形」の 2 つ目)。
//
// 見るのは 2 つ:
//   - lambda: loopCalls の関数 (List.map など) へ渡したラムダの末尾の式が、呼び出しになっている
//   - callee: そのラムダが直に呼ぶ同じファイルの def の末尾の式が、自分自身でない呼び出しになっている
//
// 末尾の式は if・match の各枝・ブロックの最後の式までたどる。`; ()` や値の式で終わる物は拾わない。
// 字を読む目安の検査で、型は見ない (小さな列しか回らない所も拾う)。

import (
	"regexp"
	"sort"
	"strings"
)

var (
	defRe    = regexp.MustCompile(`(?m)^([ \t]*)(?:pub\s+)?(?:def|law)\s+([a-zA-Z][A-Za-z0-9_]*)`)
	modRe    = regexp.MustCompile(`\bmod\s+([A-Z][A-Za-z0-9_]*)`)
	callRe   = regexp.MustCompile(`([A-Za-z_][A-Za-z0-9_.]*)\s*\(`)
	leafRe   = regexp.MustCompile(`^([A-Za-z_][A-Za-z0-9_.]*)\s*\(`)
	identRe  = regexp.MustCompile(`^[A-Za-z_][A-Za-z0-9_.]*$`)
	keywords = map[string]bool{"discard": true, "unsafe": true, "unchecked_cast": true, "checked_cast": true,
		"typematch": true, "new": true, "if": true, "match": true, "region": true, "run": true}
)

// Hit は鳴らす 1 件。
type Hit struct {
	Path   string
	Line   int
	End    int    // 当たりの範囲の終わりの行 (ループの呼び出しの閉じかっこ・def の最後)。差分の + 行がこの範囲にあるかを見る
	Def    string // 鳴らす def (lambda のときはラムダを書いた def・callee のときは呼ばれた def)
	Kind   string // "lambda" / "callee"
	Loop   string // 渡した先 (List.map など)
	Target string // 末尾で呼んでいる名前
}

func (h Hit) key() string { return h.Path + "::" + h.Def }

type defInfo struct {
	name      string
	line      int
	from, to  int // def 全体
	bodyFrom  int // 本体 (= の後)
	bodyTo    int
	hasBody   bool
	defIndent int
	startsAt  int
}

// Scan は path の本文 body を見る。
func Scan(path, body string, rules *Rules) []Hit {
	code := blank(body)
	defs := parseDefs(code)
	if len(defs) == 0 {
		return nil
	}
	local := *rules
	local.fileSkip = fileSkipOf(code, rules)
	rules = &local
	byName := map[string]*defInfo{}
	for i := range defs {
		if defs[i].hasBody {
			byName[defs[i].name] = &defs[i]
		}
	}
	mods := map[string]bool{}
	for _, m := range modRe.FindAllStringSubmatch(code, -1) {
		mods[m[1]] = true
	}
	var hits []Hit
	seen := map[string]bool{}
	add := func(h Hit) {
		k := h.Kind + "|" + h.Path + "|" + h.Def + "|" + h.Loop + "|" + h.Target
		if !seen[k] {
			seen[k] = true
			hits = append(hits, h)
		}
	}
	for _, loop := range rules.LoopCalls {
		for from := 0; ; {
			i := strings.Index(code[from:], loop+"(")
			if i < 0 {
				break
			}
			at := from + i
			from = at + len(loop)
			if at > 0 && (isIdent(code[at-1]) || code[at-1] == '.') {
				continue
			}
			open := at + len(loop)
			close := matching(code, open)
			if close < 0 {
				continue
			}
			encl := enclosing(defs, at)
			if encl == nil {
				continue
			}
			line := 1 + strings.Count(code[:at], "\n")
			endLine := 1 + strings.Count(code[:close], "\n")
			for _, arg := range splitTop(code[open+1:close], ',') {
				if arrow := topLevelArrow(arg); arrow >= 0 {
					lambda := arg[arrow+2:]
					for _, leaf := range tails(lambda) {
						if t, ok := callOf(leaf, rules); ok && t != encl.name {
							add(Hit{Path: path, Line: line, End: endLine, Def: encl.name, Kind: "lambda", Loop: loop, Target: t})
						}
					}
				}
				for _, callee := range calleesOf(arg, mods, byName) {
					if callee.name == encl.name && callee == encl {
						continue
					}
					bodyText := code[callee.bodyFrom:callee.bodyTo]
					for _, leaf := range tails(bodyText) {
						if t, ok := callOf(leaf, rules); ok && t != callee.name && lastPart(t) != callee.name {
							add(Hit{Path: path, Line: callee.line, End: 1 + strings.Count(code[:callee.to], "\n"), Def: callee.name, Kind: "callee", Loop: loop, Target: t})
						}
					}
				}
			}
		}
	}
	// 自分自身を末尾で呼ぶ def は、それ自体がループ。1 個ぶんで呼ぶ同じファイルの def の末尾も見る
	for i := range defs {
		d := &defs[i]
		if !d.hasBody {
			continue
		}
		text := code[d.bodyFrom:d.bodyTo]
		recursive := false
		for _, leaf := range tails(text) {
			if t, ok := callOf(leaf, rules); ok && lastPart(t) == d.name {
				recursive = true
			}
		}
		if !recursive {
			continue
		}
		for _, callee := range calleesOf(text, mods, byName) {
			if callee == d {
				continue
			}
			for _, leaf := range tails(code[callee.bodyFrom:callee.bodyTo]) {
				if t, ok := callOf(leaf, rules); ok && lastPart(t) != callee.name {
					add(Hit{Path: path, Line: callee.line, End: 1 + strings.Count(code[:callee.to], "\n"), Def: callee.name, Kind: "callee", Loop: "recursion(" + d.name + ")", Target: t})
				}
			}
		}
	}
	sort.Slice(hits, func(i, j int) bool {
		if hits[i].Line != hits[j].Line {
			return hits[i].Line < hits[j].Line
		}
		return hits[i].Target < hits[j].Target
	})
	return hits
}

func lastPart(name string) string {
	if i := strings.LastIndex(name, "."); i >= 0 {
		return name[i+1:]
	}
	return name
}

// calleesOf は引数の中で直に呼ぶ (または関数として渡す) 同じファイルの def。
func calleesOf(arg string, mods map[string]bool, byName map[string]*defInfo) []*defInfo {
	var out []*defInfo
	seen := map[string]bool{}
	pick := func(name string) {
		short := name
		if i := strings.LastIndex(name, "."); i >= 0 {
			if !mods[name[:i]] {
				return
			}
			short = name[i+1:]
		}
		if d, ok := byName[short]; ok && !seen[short] {
			seen[short] = true
			out = append(out, d)
		}
	}
	for _, m := range callRe.FindAllStringSubmatchIndex(arg, -1) {
		if m[0] > 0 && (isIdent(arg[m[0]-1]) || arg[m[0]-1] == '.' || arg[m[0]-1] == '#') {
			continue
		}
		pick(arg[m[2]:m[3]])
	}
	if t := strings.TrimSpace(arg); identRe.MatchString(t) {
		pick(t)
	}
	return out
}

// callOf は末尾の式 leaf が「自分以外の def を呼んで終わる式」なら、その名前を返す。
func callOf(leaf string, rules *Rules) (string, bool) {
	t := strings.TrimSpace(leaf)
	if p := lastTopLevel(t, "|>"); p >= 0 {
		rhs := strings.TrimSpace(t[p+2:])
		if m := leafRe.FindStringSubmatch(rhs); m != nil {
			if close := matching(rhs, len(m[0])-1); close == len(rhs)-1 {
				return nameIfFunction(m[1], rules)
			}
			return "", false
		}
		if identRe.MatchString(rhs) {
			return nameIfFunction(rhs, rules)
		}
		return "", false
	}
	if topLevelArrow(t) >= 0 {
		return "", false
	}
	m := leafRe.FindStringSubmatch(t)
	if m == nil {
		return "", false
	}
	if close := matching(t, len(m[0])-1); close != len(t)-1 {
		return "", false
	}
	return nameIfFunction(m[1], rules)
}

func nameIfFunction(name string, rules *Rules) (string, bool) {
	last := lastPart(name)
	if keywords[name] || (last != "" && last[0] >= 'A' && last[0] <= 'Z') || rules.Cheap[name] {
		return "", false
	}
	if !rules.IncludeStd && outsideOwnCode(name, rules) {
		return "", false
	}
	return name, true
}

// outsideOwnCode は標準ライブラリか Java の呼び出しか。JIT の OSR を外すか確かめるのは自作の def の連なりで、
// 標準・Java の小さな呼び出しまで拾うと全量で数千行になり、警告が読まれなくなる。
func outsideOwnCode(name string, rules *Rules) bool {
	first := name
	if i := strings.Index(name, "."); i >= 0 {
		first = name[:i]
		// 小文字の受け手 (gl.scissor など) は Java の物か record の欄
		if first != "" && first[0] >= 'a' && first[0] <= 'z' {
			return true
		}
	}
	return rules.Std[first] || rules.fileSkip[first]
}

var (
	importRe = regexp.MustCompile(`(?m)^[ \t]*import\s+([A-Za-z0-9_.]+)(?:\.\{([^}]*)\})?`)
	useRe    = regexp.MustCompile(`(?m)^[ \t]*use\s+([A-Za-z0-9_.]+?)(?:\.\{([^}]*)\}|\.([A-Za-z0-9_]+))\s*$`)
)

// fileSkipOf はこのファイルが import した Java の型と、標準の mod から use で入れた素の名前。
func fileSkipOf(code string, rules *Rules) map[string]bool {
	skip := map[string]bool{}
	for _, m := range importRe.FindAllStringSubmatch(code, -1) {
		if m[2] != "" {
			for _, n := range strings.Split(m[2], ",") {
				skip[strings.TrimSpace(n)] = true
			}
		} else {
			skip[lastPart(m[1])] = true
		}
	}
	for _, m := range useRe.FindAllStringSubmatch(code, -1) {
		if !rules.Std[strings.SplitN(m[1], ".", 2)[0]] {
			continue
		}
		if m[2] != "" {
			for _, n := range strings.Split(m[2], ",") {
				skip[strings.TrimSpace(n)] = true
			}
		} else {
			skip[m[3]] = true
		}
	}
	return skip
}

// tails は式の「最後に評価される式」を全部返す (if・match の枝・ブロックの最後の式まで)。
func tails(expr string) []string {
	e := strings.TrimSpace(expr)
	if e == "" {
		return nil
	}
	if segs := splitTop(e, ';'); len(segs) > 1 {
		return tails(segs[len(segs)-1])
	}
	if (e[0] == '{' || e[0] == '(') && matching(e, 0) == len(e)-1 {
		return tails(e[1 : len(e)-1])
	}
	if hasWord(e, "if") && strings.HasPrefix(e, "if") {
		open := strings.Index(e, "(")
		if open >= 0 {
			if close := matching(e, open); close > 0 {
				rest := e[close+1:]
				if at := ownElse(rest); at >= 0 {
					return append(tails(rest[:at]), tails(rest[at+4:])...)
				}
			}
		}
		return []string{e}
	}
	if strings.HasPrefix(e, "match") && hasWord(e, "match") {
		open := strings.Index(e, "{")
		if open >= 0 {
			if close := matching(e, open); close == len(e)-1 {
				var out []string
				for _, c := range splitWord(e[open+1:close], "case") {
					if arrow := topLevelFatArrow(c); arrow >= 0 {
						out = append(out, tails(c[arrow+2:])...)
					}
				}
				return out
			}
		}
	}
	return []string{e}
}

// ownElse は if の枝の並びの中で、この if に対応する else の位置 (入れ子の if の else は飛ばす)。
func ownElse(s string) int {
	depth, pending := 0, 0
	for i := 0; i < len(s); i++ {
		switch s[i] {
		case '(', '[', '{':
			depth++
		case ')', ']', '}':
			depth--
		}
		if depth != 0 {
			continue
		}
		if wordAt(s, i, "if") {
			pending++
		} else if wordAt(s, i, "else") {
			if pending == 0 {
				return i
			}
			pending--
		}
	}
	return -1
}

func wordAt(s string, i int, w string) bool {
	if !strings.HasPrefix(s[i:], w) {
		return false
	}
	if i > 0 && isIdent(s[i-1]) {
		return false
	}
	return i+len(w) >= len(s) || !isIdent(s[i+len(w)])
}

func hasWord(s, w string) bool {
	for i := 0; i+len(w) <= len(s); i++ {
		if wordAt(s, i, w) {
			return true
		}
	}
	return false
}

// splitWord は深さ 0 の語 w で s を切る (語の前の部分は捨てる)。
func splitWord(s, w string) []string {
	var out []string
	depth, start := 0, -1
	for i := 0; i < len(s); i++ {
		switch s[i] {
		case '(', '[', '{':
			depth++
		case ')', ']', '}':
			depth--
		}
		if depth == 0 && wordAt(s, i, w) {
			if start >= 0 {
				out = append(out, s[start:i])
			}
			start = i + len(w)
		}
	}
	if start >= 0 {
		out = append(out, s[start:])
	}
	return out
}

// splitTop は深さ 0 の sep で切る。
func splitTop(s string, sep byte) []string {
	var out []string
	depth, start := 0, 0
	for i := 0; i < len(s); i++ {
		switch s[i] {
		case '(', '[', '{':
			depth++
		case ')', ']', '}':
			depth--
		case sep:
			if depth == 0 {
				out = append(out, s[start:i])
				start = i + 1
			}
		}
	}
	return append(out, s[start:])
}

func topLevelArrow(s string) int { return topLevelTok(s, "->", false) }

func topLevelFatArrow(s string) int { return topLevelTok(s, "=>", false) }

func lastTopLevel(s, tok string) int { return topLevelTok(s, tok, true) }

func topLevelTok(s, tok string, last bool) int {
	depth, found := 0, -1
	for i := 0; i+len(tok) <= len(s); i++ {
		switch s[i] {
		case '(', '[', '{':
			depth++
		case ')', ']', '}':
			depth--
		}
		if depth == 0 && strings.HasPrefix(s[i:], tok) {
			if !last {
				return i
			}
			found = i
		}
	}
	return found
}

func parseDefs(code string) []defInfo {
	locs := defRe.FindAllStringSubmatchIndex(code, -1)
	var defs []defInfo
	for i, loc := range locs {
		indent := len(code[loc[2]:loc[3]])
		end := len(code)
		for _, next := range locs[i+1:] {
			if next[3]-next[2] <= indent {
				end = next[0]
				break
			}
		}
		d := defInfo{name: code[loc[4]:loc[5]], line: 1 + strings.Count(code[:loc[0]], "\n"),
			from: loc[0], to: end, defIndent: indent}
		d.bodyFrom, d.bodyTo, d.hasBody = bodyOf(code, loc[5], end, indent)
		defs = append(defs, d)
	}
	return defs
}

// bodyOf は def の本体 (= の後ろ) の範囲。= が無い宣言 (eff の演算・trait の署名) は hasBody=false。
func bodyOf(code string, afterName, end, indent int) (int, int, bool) {
	i := afterName
	if i < end && code[i] == '[' {
		if c := matching(code, i); c > 0 {
			i = c + 1
		}
	}
	for i < end && code[i] != '(' && code[i] != '=' && code[i] != '\n' {
		i++
	}
	if i >= end || code[i] != '(' {
		return 0, 0, false
	}
	close := matching(code, i)
	if close < 0 || close >= end {
		return 0, 0, false
	}
	rest := code[close+1 : end]
	eq := topLevelEquals(rest)
	if eq < 0 {
		return 0, 0, false
	}
	sig := rest[:eq]
	if strings.Contains(sig, "\n") {
		for _, l := range strings.Split(sig, "\n")[1:] {
			t := strings.TrimSpace(l)
			for _, p := range []string{"}", "def ", "pub ", "eff ", "mod ", "enum ", "case ", "instance ", "trait ", "@"} {
				if strings.HasPrefix(t, p) {
					return 0, 0, false
				}
			}
		}
	}
	from := close + 1 + eq + 1
	body := code[from:end]
	if t := strings.TrimLeft(body, " \t\n"); strings.HasPrefix(t, "{") {
		open := from + (len(body) - len(t))
		if c := matching(code, open); c > 0 && c < end {
			return open, c + 1, true
		}
	}
	// ブレースの無い本体は、def と同じ深さ以下の字下げの行で終わる
	lines := strings.SplitAfter(body, "\n")
	pos, depth := 0, 0
	for n, l := range lines {
		if n > 0 && depth <= 0 && strings.TrimSpace(l) != "" && indentOf(l) <= indent {
			break
		}
		depth += strings.Count(l, "(") + strings.Count(l, "[") + strings.Count(l, "{") -
			strings.Count(l, ")") - strings.Count(l, "]") - strings.Count(l, "}")
		pos += len(l)
	}
	return from, from + pos, true
}

func indentOf(l string) int {
	n := 0
	for n < len(l) && (l[n] == ' ' || l[n] == '\t') {
		n++
	}
	return n
}

// enclosing は位置 at を含む一番内側の def。
func enclosing(defs []defInfo, at int) *defInfo {
	var best *defInfo
	for i := range defs {
		d := &defs[i]
		if at >= d.from && at < d.to && (best == nil || d.from > best.from) {
			best = d
		}
	}
	return best
}

func topLevelEquals(s string) int {
	depth := 0
	for i := 0; i < len(s); i++ {
		switch s[i] {
		case '(', '[', '{':
			depth++
		case ')', ']', '}':
			depth--
		case '=':
			prev, next := byte(' '), byte(' ')
			if i > 0 {
				prev = s[i-1]
			}
			if i+1 < len(s) {
				next = s[i+1]
			}
			if depth == 0 && next != '=' && next != '>' && prev != '=' && prev != '<' && prev != '>' && prev != '!' {
				return i
			}
		}
	}
	return -1
}

func isIdent(c byte) bool {
	return c == '_' || c >= '0' && c <= '9' || c >= 'a' && c <= 'z' || c >= 'A' && c <= 'Z'
}

// blank は // のコメントと文字列の中身を空白に置き換える (長さと改行の位置は変えない)。
func blank(text string) string {
	b := []byte(text)
	for i := 0; i < len(b); i++ {
		switch {
		case b[i] == '/' && i+1 < len(b) && b[i+1] == '/':
			for i < len(b) && b[i] != '\n' {
				b[i] = ' '
				i++
			}
		case b[i] == '"':
			i++
			for i < len(b) && b[i] != '"' && b[i] != '\n' {
				if b[i] == '\\' && i+1 < len(b) {
					b[i], b[i+1] = ' ', ' '
					i += 2
					continue
				}
				b[i] = ' '
				i++
			}
		}
	}
	return string(b)
}

func matching(code string, open int) int {
	depth := 0
	for i := open; i < len(code); i++ {
		switch code[i] {
		case '(', '[', '{':
			depth++
		case ')', ']', '}':
			depth--
			if depth == 0 {
				return i
			}
		}
	}
	return -1
}
