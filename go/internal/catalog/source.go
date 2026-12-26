// Package catalog はゲームの一覧（Flix の GameCatalog）を読む: ソースとの照合（check）・検索（find）・ページ（build）。
package catalog

import (
	"io/fs"
	"os"
	"path/filepath"
	"regexp"
	"sort"
	"strings"

	"github.com/ababup1192/flix_game_engine/go/internal/stateshape"
	"github.com/ababup1192/flix_game_engine/go/internal/suggest"
)

// srcFile は .flix 1 つ。code は text のコメントと文字列の中身を空白にした物・uses は code に文字列の ${ } の中を戻した物（位置は同じ）。
type srcFile struct {
	rel, text, code, uses string
	scopeAt               func(int) string // 位置を囲む mod の名前（A.B）
	used                  []useName        // useNames の覚え
}

func (f *srcFile) line(pos int) int { return 1 + strings.Count(f.code[:pos], "\n") }

// def は関数 1 つ。from は def の字の位置・to は本文の終わり。
type def struct {
	file     *srcFile
	from, to int
}

type enumDecl struct {
	name      string
	file      *srcFile
	pos, end  int
	cases     []string
	singleton bool // enum X(…) の形。case の名前は X だけ
}

// arm は label の match の腕 1 つ。name は case の名前（空なら catch-all）。
type arm struct {
	name     string
	from, to int
}

// entry は instance GameCatalog.Entry[X] 1 つ。
type entry struct {
	file    *srcFile
	pos     int
	end     int
	title   string // セクションの題（section の字。字で書いていなければ空）
	target  string
	enum    *enumDecl // パッケージの外の enum なら nil
	arms    []arm
	matched bool // label が引数を match で分けているか
	all     string
	allPos  int
	label   def
}

// Source はゲームの src の、一覧の照合に要る宣言。
type Source struct {
	files   []*srcFile
	defs    map[string]def
	enums   []*enumDecl
	entries []*entry
}

var (
	modRe      = regexp.MustCompile(`\bmod\s+([A-Z][\w.]*)\s*\{`)
	defRe      = regexp.MustCompile(`\bdef\s+([a-z]\w*)\s*[\[(]`)
	enumRe     = regexp.MustCompile(`\benum\s+([A-Z]\w*)`)
	enumOpenRe = regexp.MustCompile(`^\s*(?:with\s+[\w.,\s]+?)?\{`)
	entryRe    = regexp.MustCompile(`\binstance\s+(?:fge::)?(?:GameCatalog\.)?Entry\[\s*(?:fge::)?([A-Z][\w.]*)`)
	titleRe    = regexp.MustCompile(`^\s*"([^"$\\]*)"\s*$`)
	caseRe     = regexp.MustCompile(`\bcase\b`)
	caseNameRe = regexp.MustCompile(`^\s*(?:[A-Z]\w*\.)*([A-Z]\w*)`)
	paramRe    = regexp.MustCompile(`\blabel\s*\(\s*(\w+)`)
)

// LoadSource は root/src の .flix を読む。
func LoadSource(root string) (*Source, error) {
	s := &Source{defs: map[string]def{}}
	err := filepath.WalkDir(filepath.Join(root, "src"), func(p string, d fs.DirEntry, err error) error {
		if err != nil {
			return err
		}
		if d.IsDir() || !strings.HasSuffix(p, ".flix") {
			return nil
		}
		b, err := os.ReadFile(p)
		if err != nil {
			return err
		}
		rel, err := filepath.Rel(root, p)
		if err != nil {
			return err
		}
		f := &srcFile{rel: filepath.ToSlash(rel), text: string(b), code: stateshape.Blank(string(b))}
		f.uses = withInterpolations(f.text, f.code)
		s.files = append(s.files, f)
		return nil
	})
	if err != nil {
		return nil, err
	}
	type pending struct {
		e     *entry
		scope string
	}
	var found []pending
	for _, f := range s.files {
		f.scopeAt = s.scan(f)
		if !strings.Contains(f.code, "GameCatalog") {
			continue
		}
		for _, m := range entryRe.FindAllStringSubmatchIndex(f.code, -1) {
			open := strings.IndexByte(f.code[m[1]:], '{')
			if open < 0 {
				continue
			}
			e := readEntry(f, m[0], m[1]+open)
			e.target = f.code[m[2]:m[3]]
			found = append(found, pending{e, f.scopeAt(m[0])})
		}
	}
	for _, p := range found {
		p.e.enum = s.findEnum(p.scope, p.e.target)
		s.entries = append(s.entries, p.e)
	}
	return s, nil
}

// scan は f の関数と enum を集め、位置から外側の mod の名前（A.B）を返す関数を返す。
func (s *Source) scan(f *srcFile) func(int) string {
	type mod struct {
		name     string
		from, to int
	}
	var mods []mod
	for _, m := range modRe.FindAllStringSubmatchIndex(f.code, -1) {
		mods = append(mods, mod{f.code[m[2]:m[3]], m[1] - 1, stateshape.CloseOf(f.code, m[1]-1)})
	}
	scopeAt := func(pos int) string {
		var names []string
		for _, m := range mods {
			if m.from < pos && pos < m.to {
				names = append(names, m.name)
			}
		}
		return strings.Join(names, ".")
	}
	depth := braceDepth(f.code)
	depthOf := func(pos int) int { return depth[pos] }
	modDepth := func(pos int) int {
		n := 0
		for _, m := range mods {
			if m.from < pos && pos < m.to {
				n++
			}
		}
		return n
	}
	end := 0
	for _, m := range defRe.FindAllStringSubmatchIndex(f.code, -1) {
		// 関数の中の def と、instance・trait の中の def は「Mod.名前」で指せない。
		if m[0] < end || depthOf(m[0]) != modDepth(m[0]) {
			continue
		}
		d := def{f, m[0], bodyEnd(f.code, m[0])}
		end = d.to
		name := join(scopeAt(m[0]), f.code[m[2]:m[3]])
		if _, dup := s.defs[name]; !dup {
			s.defs[name] = d
		}
	}
	for _, m := range enumRe.FindAllStringSubmatchIndex(f.code, -1) {
		e := &enumDecl{name: join(scopeAt(m[0]), f.code[m[2]:m[3]]), file: f, pos: m[0]}
		at := m[1]
		if at < len(f.code) && f.code[at] == '[' {
			at = stateshape.CloseOf(f.code, at) + 1
		}
		rest := f.code[min(at, len(f.code)):]
		if strings.HasPrefix(strings.TrimLeft(rest, " \t\n"), "(") {
			e.singleton = true
			e.cases = []string{f.code[m[2]:m[3]]}
			e.end = stateshape.CloseOf(f.code, at+strings.IndexByte(rest, '('))
		} else if o := enumOpenRe.FindStringIndex(rest); o != nil {
			open := at + o[1] - 1
			e.end = stateshape.CloseOf(f.code, open)
			body := f.code[open:e.end]
			depth := bracketDepth(body)
			// WhyNot: case の字の後だけを見ない — `case Run, Dash` のコンマの後ろも case。中身の型は括弧の中なので深さで除ける。
			for _, c := range wordRe.FindAllStringIndex(body, -1) {
				if depth[c[0]] == 1 {
					e.cases = append(e.cases, body[c[0]:c[1]])
				}
			}
		}
		s.enums = append(s.enums, e)
	}
	return scopeAt
}

func readEntry(f *srcFile, pos, open int) *entry {
	e := &entry{file: f, pos: pos}
	end := stateshape.CloseOf(f.code, open)
	e.end = end
	for _, m := range defRe.FindAllStringSubmatchIndex(f.code[open:end], -1) {
		from := open + m[0]
		d := def{f, from, min(bodyEnd(f.code, from), end)}
		switch f.code[open+m[2] : open+m[3]] {
		case "section":
			if eq := bodyStart(f.code, d); eq >= 0 {
				if t := titleRe.FindStringSubmatch(f.text[eq:d.to]); t != nil {
					e.title = t[1]
				}
			}
		case "all":
			if eq := bodyStart(f.code, d); eq >= 0 {
				e.all, e.allPos = f.code[eq:d.to], from
			}
		case "label":
			e.label = d
			e.arms, e.matched = labelArms(f.code, d)
		}
	}
	return e
}

// labelArms は label の引数を分ける match の腕。
func labelArms(code string, d def) ([]arm, bool) {
	p := paramRe.FindStringSubmatch(code[d.from:d.to])
	if p == nil {
		return nil, false
	}
	m := regexp.MustCompile(`\bmatch\s+\(?\s*` + p[1] + `\s*\)?\s*\{`).FindStringIndex(code[d.from:d.to])
	if m == nil {
		return nil, false
	}
	return armsAt(code, d.from+m[1]-1), true
}

// armsAt は code[open] の { から始まる match の、一番外の腕。
func armsAt(code string, open int) []arm {
	end := stateshape.CloseOf(code, open)
	depth := bracketDepth(code[open:end])
	var starts []int
	for _, c := range caseRe.FindAllStringIndex(code[open:end], -1) {
		if depth[c[0]] == 1 {
			starts = append(starts, open+c[0])
		}
	}
	var arms []arm
	for i, from := range starts {
		to := end
		if i+1 < len(starts) {
			to = starts[i+1]
		}
		a := arm{from: from, to: to}
		if n := caseNameRe.FindStringSubmatch(code[from+len("case") : to]); n != nil {
			a.name = n[1]
		}
		arms = append(arms, a)
	}
	return arms
}

// findEnum は scope の中で書かれた target が指す enum。内側の mod から順に探す。
func (s *Source) findEnum(scope, target string) *enumDecl {
	for {
		want := join(scope, target)
		for _, e := range s.enums {
			if e.name == want {
				return e
			}
		}
		if scope == "" {
			break
		}
		i := strings.LastIndexByte(scope, '.')
		scope = scope[:max(i, 0)]
	}
	// use で入れた名前。
	var hit *enumDecl
	for _, e := range s.enums {
		if strings.HasSuffix(e.name, "."+target) {
			if hit != nil {
				return nil
			}
			hit = e
		}
	}
	return hit
}

// nearDefs は name に近い関数の名前の 1 句。
func (s *Source) nearDefs(name string) string {
	var known []string
	for n := range s.defs {
		known = append(known, n)
	}
	sort.Strings(known)
	return nearHint(name, known)
}

func nearHint(name string, known []string) string {
	near := suggest.Near(name, known)
	if len(near) == 0 {
		return ""
	}
	return "（近い名前: " + strings.Join(near, " ") + "）"
}

// shotPlaces は、場面の名前 shot を "…" の字で書いた所。
func (s *Source) shotPlaces(shot string) []string {
	var out []string
	quoted := `"` + shot + `"`
	for _, f := range s.files {
		for from := 0; ; {
			i := strings.Index(f.text[from:], quoted)
			if i < 0 {
				break
			}
			if at0 := from + i; f.code[at0] == '"' && f.code[at0+len(quoted)-1] == '"' {
				out = append(out, at(f.rel, f.line(at0)))
			}
			from += i + len(quoted)
		}
	}
	return out
}

// overviewPlace は、ゲーム全体の説明の欄（ID は「全体/欄」）を書いた所。
func (s *Source) overviewPlace(id string) string {
	field := regexp.MustCompile(`\b` + regexp.QuoteMeta(strings.TrimPrefix(id, "全体/")) + `\s*=`)
	for _, f := range s.files {
		if !strings.Contains(f.code, "GameCatalog") || !strings.Contains(f.code, "winCondition") {
			continue
		}
		if m := field.FindStringIndex(f.code); m != nil {
			return at(f.rel, f.line(m[0]))
		}
	}
	return ""
}

// callSite は call("arg1", "arg2" … の字がある所（無ければ ""・0）。
func (s *Source) callSite(call string, args ...string) (string, int) {
	quoted := make([]string, len(args))
	for i, a := range args {
		quoted[i] = `"` + regexp.QuoteMeta(a) + `"`
	}
	re := regexp.MustCompile(`\b` + call + `\(\s*` + strings.Join(quoted, `\s*,\s*`))
	callRe := regexp.MustCompile(`\b` + call + `\(`)
	for _, f := range s.files {
		for _, m := range re.FindAllStringIndex(f.text, -1) {
			// コメントの中の書き方の例を拾わない。
			if callRe.MatchString(f.code[m[0]:m[1]]) {
				return f.rel, f.line(m[0])
			}
		}
	}
	// 引数を定数や関数で組んだ時は、最後の引数の字だけで探す。
	last := `"` + args[len(args)-1] + `"`
	for _, f := range s.files {
		if !callRe.MatchString(f.code) {
			continue
		}
		if i := strings.Index(f.text, last); i >= 0 && f.code[i] == '"' {
			return f.rel, f.line(i)
		}
	}
	return "", 0
}

func join(scope, name string) string {
	if scope == "" {
		return name
	}
	return scope + "." + name
}

// depths は各位置の手前で開いている括弧（opens・closes の字）の数。
func depths(code, opens, closes string) []int {
	out := make([]int, len(code)+1)
	d := 0
	for i := 0; i < len(code); i++ {
		out[i] = d
		if strings.IndexByte(opens, code[i]) >= 0 {
			d++
		} else if strings.IndexByte(closes, code[i]) >= 0 {
			d--
		}
	}
	out[len(code)] = d
	return out
}

func braceDepth(code string) []int   { return depths(code, "{", "}") }
func bracketDepth(code string) []int { return depths(code, "([{", ")]}") }

// bodyStart は d の「=」の次の位置（無ければ -1）。
func bodyStart(code string, d def) int {
	depth := 0
	for k := d.from; k < d.to; k++ {
		switch code[k] {
		case '(', '[', '{':
			depth++
		case ')', ']', '}':
			depth--
		case '=':
			if depth == 0 {
				return k + 1
			}
		}
	}
	return -1
}

// bodyEnd は from から始まる宣言の終わり: 外側の括弧が閉じるか、字下げが宣言の行より深くない次の行。
func bodyEnd(code string, from int) int {
	indent := indentAt(code, strings.LastIndexByte(code[:from], '\n')+1)
	depth := 0
	for k := from; k < len(code); k++ {
		switch code[k] {
		case '(', '[', '{':
			depth++
		case ')', ']', '}':
			if depth--; depth < 0 {
				return k
			}
		case '\n':
			if depth != 0 {
				continue
			}
			if n := indentAt(code, k+1); n >= 0 && n <= indent {
				return k
			}
		}
	}
	return len(code)
}

// indentAt は位置 at から始まる行の字下げ。空の行は -1。
func indentAt(code string, at int) int {
	for k := at; k < len(code); k++ {
		switch code[k] {
		case ' ', '\t':
		case '\n', '\r':
			return -1
		default:
			return k - at
		}
	}
	return -1
}
