package catalog

import (
	"regexp"
	"slices"
	"strings"

	"github.com/ababup1192/flix_game_engine/go/internal/stateshape"
)

// Use は項目の名前（enum の case）を書いている所。字で探した候補で、型は見ていない。
type Use struct {
	Where string `json:"where"`
	In    string `json:"in"`             // 囲む関数
	Draw  string `json:"draw,omitempty"` // named(項目, f(…)) の f と、その場所
}

var (
	qualifiedRe = regexp.MustCompile(`(?:[A-Za-z_]\w*(?:\.|::))*[A-Z]\w*`)
	bookTypeRe  = regexp.MustCompile(`(?:^|[^.\w])((?:fge::)?GameCatalog\.)?(Detail|Overview|Screen|Section|Book|Fact|Link|Label)\b`)
	writeRe     = regexp.MustCompile(`\bCatalogOut\.write\(`)
	useLineRe   = regexp.MustCompile(`\buse\s+(?:\w+::)?([A-Z]\w*(?:\.\w+)*)(?:\.\{([^}]*)\})?`)
)

// withInterpolations は code に、文字列の中の ${ } の中身だけを戻した字（位置は同じ）。コメントと、中の文字列は戻さない。
// WhyNot: 文字列を丸ごと消した字で探さない — "攻撃力＋${Rule.amount(Rule.Kind.HighGround)}" のような表示の行を落とす。
func withInterpolations(text, code string) string {
	b := []byte(code)
	for i := 0; i < len(code); i++ {
		if code[i] != '"' {
			continue
		}
		end := i + 1
		for end < len(code) && code[end] != '"' {
			end++
		}
		for k := i + 1; k+1 < end; k++ {
			if text[k] == '\\' {
				k++
			} else if text[k] == '$' && text[k+1] == '{' {
				to := min(stateshape.InterpolationEnd(text, k), end)
				copy(b[k+1:to], withInterpolations(text[k+1:to], stateshape.Blank(text[k+1:to])))
				k = to - 1
			}
		}
		i = end
	}
	return string(b)
}

// span は f の from から to まで。
type span struct {
	f        *srcFile
	from, to int
}

func inAny(spans []span, f *srcFile, pos int) bool {
	for _, s := range spans {
		if s.f == f && s.from <= pos && pos < s.to {
			return true
		}
	}
	return false
}

// notUses は使う所に数えない範囲: enum の宣言・instance・一覧に書く説明を組む関数（Detail や Overview を返す物と、CatalogOut.write を呼ぶ物）。
func (s *Source) notUses() []span {
	var out []span
	for _, e := range s.enums {
		out = append(out, span{e.file, e.pos, e.end})
	}
	for _, e := range s.entries {
		out = append(out, span{e.file, e.pos, e.end})
	}
	for _, f := range s.files {
		for _, m := range useLineRe.FindAllStringIndex(f.code, -1) {
			out = append(out, span{f, m[0], m[1]})
		}
	}
	for _, d := range s.defs {
		if eq := bodyStart(d.file.code, d); eq >= 0 && (makesBook(d.file, d.from, eq) || writeRe.MatchString(d.file.code[eq:d.to])) {
			out = append(out, span{d.file, d.from, d.to})
		}
	}
	return out
}

// makesBook は f の from..eq の署名に GameCatalog の Detail・Fact などがあるか。ゲームが持つ同じ名前の型は数えない。
func makesBook(f *srcFile, from, eq int) bool {
	for _, m := range bookTypeRe.FindAllStringSubmatch(f.code[from:eq], -1) {
		if m[1] != "" || slices.Contains(f.imports(), "GameCatalog."+m[2]) {
			return true
		}
	}
	return false
}

// useName は use で入れた名前 1 つ。short はそのファイルで書く名前・full は元の道。
type useName struct{ short, full string }

func (f *srcFile) useNames() []useName {
	if f.used != nil {
		return f.used
	}
	f.used = []useName{}
	for _, m := range useLineRe.FindAllStringSubmatch(f.code, -1) {
		if m[2] == "" {
			f.used = append(f.used, useName{m[1][strings.LastIndexByte(m[1], '.')+1:], m[1]})
			continue
		}
		for _, n := range strings.Split(m[2], ",") {
			name, short, renamed := strings.Cut(n, "=>")
			if name = strings.TrimSpace(name); !renamed {
				short = name
			}
			if name != "" {
				f.used = append(f.used, useName{strings.TrimSpace(short), m[1] + "." + name})
			}
		}
	}
	return f.used
}

// imports は use で入れた物の元の道。
func (f *srcFile) imports() []string {
	var out []string
	for _, u := range f.useNames() {
		out = append(out, u.full)
	}
	return out
}

// resolve は書いてある道を . で分けた列。use の => で付けた別名は元の道に戻す。
func (f *srcFile) resolve(written string) []string {
	parts := strings.Split(strings.ReplaceAll(written, "::", "."), ".")
	for _, u := range f.useNames() {
		if u.short == parts[0] && !strings.HasSuffix("."+u.full, "."+u.short) {
			return append(strings.Split(u.full, "."), parts[1:]...)
		}
	}
	return parts
}

// usesOf は e の case ごとの使う所。1 か所も無い case は、鍵が無い。
func (s *Source) usesOf(e *entry) map[string][]Use {
	out := map[string][]Use{}
	if e == nil || e.enum == nil || e.enum.singleton {
		return out
	}
	cases := map[string]bool{}
	for _, c := range e.enum.cases {
		cases[c] = true
	}
	skip := s.notUses()
	for _, f := range s.files {
		for _, m := range qualifiedRe.FindAllStringIndex(f.uses, -1) {
			if m[0] > 0 && (f.uses[m[0]-1] == '.' || f.uses[m[0]-1] == '#') {
				continue
			}
			parts := f.resolve(f.uses[m[0]:m[1]])
			name := parts[len(parts)-1]
			if !cases[name] || inAny(skip, f, m[0]) || !s.refersTo(e.enum, f, m[0], parts) {
				continue
			}
			u := Use{Where: at(f.rel, f.line(m[0])), In: s.enclosing(f, m[0]), Draw: s.drawnBy(f, m[0], m[1])}
			if list := out[name]; len(list) == 0 || list[len(list)-1] != u {
				out[name] = append(list, u)
			}
		}
	}
	return out
}

var (
	namedRe = regexp.MustCompile(`\bnamed\(\s*$`)
	callRe  = regexp.MustCompile(`^\s*,\s*((?:[A-Z]\w*\.)*[a-z]\w*)\(`)
)

// drawnBy は、f の from..to が named(項目, f(…)) の項目で、描く物が関数 1 つの呼び出しだけの時、その関数と場所。
func (s *Source) drawnBy(f *srcFile, from, to int) string {
	m := callRe.FindStringSubmatchIndex(f.code[to:])
	if m == nil || !namedRe.MatchString(f.code[max(from-40, 0):from]) {
		return ""
	}
	depth, end := 1, to+m[1]
	for ; end < len(f.code) && depth > 0; end++ {
		switch f.code[end] {
		case '(':
			depth++
		case ')':
			depth--
		}
	}
	if !strings.HasPrefix(strings.TrimSpace(f.code[end:]), ")") {
		return ""
	}
	call := f.code[to+m[2] : to+m[3]]
	for scope := f.scopeAt(from); ; {
		if d, ok := s.defs[join(scope, call)]; ok {
			return join(scope, call) + "  " + at(d.file.rel, d.file.line(d.from))
		}
		if scope == "" {
			return ""
		}
		scope = scope[:max(strings.LastIndexByte(scope, '.'), 0)]
	}
}

// refersTo は f の pos に書いた parts（A.B.Case）が enum の case を指すか。
func (s *Source) refersTo(enum *enumDecl, f *srcFile, pos int, parts []string) bool {
	name := parts[len(parts)-1]
	inside := func(e *enumDecl) bool {
		scope := f.scopeAt(pos)
		outer := e.name[:max(strings.LastIndexByte(e.name, '.'), 0)]
		return scope == e.name || strings.HasPrefix(scope, e.name+".") || outer != "" && (scope == outer || strings.HasPrefix(scope, outer+"."))
	}
	if len(parts) == 1 {
		return f.usesCase(enum, name)
	}
	qualifier := strings.Join(parts[:len(parts)-1], ".")
	if !strings.HasSuffix("."+enum.name, "."+qualifier) {
		return false
	}
	// 同じ書き方で指せる enum がほかにもあれば、近い方（同じ mod の中か、use した物）だけを取る。
	for _, other := range s.enums {
		if other == enum || !strings.HasSuffix("."+other.name, "."+qualifier) || !slices.Contains(other.cases, name) {
			continue
		}
		if other.name == qualifier {
			return false
		}
		if enum.name != qualifier && !inside(enum) && !f.usesEnum(enum) {
			return false
		}
	}
	return true
}

func (f *srcFile) usesEnum(e *enumDecl) bool {
	return slices.ContainsFunc(f.imports(), func(full string) bool { return full == e.name || strings.HasPrefix(full, e.name+".") })
}

// usesCase は f が case を `use Mod.Enum.Case` か `use Mod.Enum.{A, Case}` で入れているか。
func (f *srcFile) usesCase(e *enumDecl, name string) bool {
	return slices.ContainsFunc(f.useNames(), func(u useName) bool {
		return u.short == name && strings.Contains(u.full, ".") && strings.HasSuffix("."+e.name+"."+name, "."+u.full)
	})
}

// enclosing は pos を囲む関数の名前。
func (s *Source) enclosing(f *srcFile, pos int) string {
	for name, d := range s.defs {
		if d.file == f && d.from <= pos && pos < d.to {
			return name
		}
	}
	return ""
}

// signatureUses は enum の型を引数か戻り値に書いた関数。case を 1 つも名指ししていない enum（番号や表から作る物）の手がかり。
func (s *Source) signatureUses(e *entry) []Use {
	if e == nil || e.enum == nil {
		return nil
	}
	short := e.enum.name[strings.LastIndexByte(e.enum.name, '.')+1:]
	re := regexp.MustCompile(`(?:[A-Z]\w*\.)*\b` + short + `\b`)
	skip := s.notUses()
	var out []Use
	for _, f := range s.files {
		for _, m := range defRe.FindAllStringIndex(f.code, -1) {
			name := s.enclosing(f, m[0])
			d, ok := s.defs[name]
			if !ok || d.from != m[0] || inAny(skip, f, m[0]) {
				continue
			}
			eq := bodyStart(f.code, d)
			if eq < 0 {
				continue
			}
			for _, h := range re.FindAllString(f.code[d.from:eq], -1) {
				if !strings.HasSuffix("."+e.enum.name, "."+h) || (h == short && f.scopeAt(m[0]) != e.enum.name[:max(len(e.enum.name)-len(short)-1, 0)] && !f.usesEnum(e.enum)) {
					continue
				}
				out = append(out, Use{Where: at(f.rel, f.line(d.from)), In: name})
				break
			}
		}
	}
	return out
}
