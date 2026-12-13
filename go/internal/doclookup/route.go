package doclookup

// 問いの形による道（plans/docsearch.md §4.3 の 2〜4）: Mod の一覧・Mod.名前・正規表現らしい字。
// 語の問い（道 5）は guide.go の BM25 が受ける。

import (
	"fmt"
	"io"
	"os"
	"regexp"
	"slices"
	"strconv"
	"strings"
	"unicode"

	"github.com/ababup1192/flix_game_engine/go/internal/suggest"
)

var (
	modShapeRe  = regexp.MustCompile(`^[A-Z][A-Za-z0-9_]*(\.[A-Z][A-Za-z0-9_]*)*\.?$`)
	nameShapeRe = regexp.MustCompile(`^([A-Z][A-Za-z0-9_]*(?:\.[A-Z][A-Za-z0-9_]*)*)\.([A-Za-z_][A-Za-z0-9_]*!?)$`)
	dotRegexRe  = regexp.MustCompile(`\.[*+?]`)
)

// nameKinds は名前の表に入る種類。
var nameKinds = []Kind{KindAPI, KindSrc, KindStdlib}

// wantsNames は --kind が名前の表の種類を 1 つでも含む（絞りが無ければ真）。
func wantsNames(kinds []Kind) bool {
	if len(kinds) == 0 {
		return true
	}
	for _, k := range nameKinds {
		if containsKind(kinds, k) {
			return true
		}
	}
	return false
}

func keepKinds(ns []Name, kinds []Kind) []Name {
	if len(kinds) == 0 {
		return ns
	}
	var out []Name
	for _, n := range ns {
		if containsKind(kinds, n.Kind) {
			out = append(out, n)
		}
	}
	return out
}

func (opt GuideOptions) candidates(ns []Name) []Name {
	ns = keepKinds(ns, opt.Kinds)
	if opt.All {
		return ns
	}
	return slices.DeleteFunc(ns, func(n Name) bool {
		return n.Kind == KindAPI && renderingAPI(n.Mod, n.Ident)
	})
}

// stdlibName は標準ライブラリを引ける時の Flix の版（引けなければ空）。
func (s *searcher) stdlibVersion() string {
	if s.flix == "" {
		return ""
	}
	if _, err := os.Stat(s.jarPath); err != nil {
		return ""
	}
	return s.flix
}

// loadStdlib は標準ライブラリの名前を表に足す（1 回だけ）。引けなければ false。
func (s *searcher) loadStdlib() bool {
	if s.stdlibDone {
		return s.stdlibOK
	}
	s.stdlibDone = true
	src := s.stdlibSource()
	if src == nil || s.stdlibVersion() == "" {
		return false
	}
	ns, err := loadStdlibNames(s.jarPath, *src)
	if err != nil {
		return false
	}
	s.names.Add(ns...)
	s.stdlibOK = true
	return true
}

func (s *searcher) stdlibSource() *Source {
	for i := range s.rules.Sources {
		if s.rules.Sources[i].Kind == KindStdlib && s.rules.Sources[i].Jar != "" {
			return &s.rules.Sources[i]
		}
	}
	return nil
}

// route は q が名前の道（2 一覧・3 名前・4 正規表現らしい字）なら出して true を返す。
// 道 4 で当たらなければ、記号を空白に替えた問いを返す（BM25 が受ける）。
func (s *searcher) route(out io.Writer, q string, opt GuideOptions) (handled bool, query string) {
	query = q
	if strings.ContainsAny(q, s.rules.RegexChars) {
		query = regexToWords(q, s.rules.RegexChars)
	}
	if !wantsNames(opt.Kinds) {
		return false, query
	}
	if modShapeRe.MatchString(query) {
		mod := strings.TrimSuffix(query, ".")
		if s.hasMod(mod, opt) {
			s.writeModList(out, mod, opt)
			return true, query
		}
	}
	if query != q {
		return false, query
	}
	m := nameShapeRe.FindStringSubmatch(q)
	if m == nil || s.isFileName(m[2]) {
		return false, query
	}
	s.writeName(out, m[1], m[2], opt)
	return true, query
}

// regexToWords は正規表現らしい問いの記号を空白に替える（`draw.*Text` → `draw Text`）。
func regexToWords(q, chars string) string {
	q = dotRegexRe.ReplaceAllString(q, " ")
	q = strings.Map(func(r rune) rune {
		if strings.ContainsRune(chars, r) {
			return ' '
		}
		return r
	}, q)
	return strings.Join(strings.Fields(q), " ")
}

func (s *searcher) isFileName(ident string) bool {
	for _, x := range s.rules.FileSuffixes {
		if strings.EqualFold(ident, x) {
			return true
		}
	}
	return false
}

// hasMod は mod が表にあるか。engine・ゲームに無ければ標準ライブラリも読んで引く。
func (s *searcher) hasMod(mod string, opt GuideOptions) bool {
	if len(keepKinds(s.names.Mod(mod), opt.Kinds)) > 0 {
		return true
	}
	return s.loadStdlib() && len(keepKinds(s.names.Mod(mod), opt.Kinds)) > 0
}

// rowSig は一覧の 1 行に出す宣言（pub と def を落とす。eff の op は Eff.op の形）。
func rowSig(n Name) string {
	if n.Eff != "" {
		if m := effOpRe.FindStringSubmatchIndex(n.Signature); m != nil {
			rest := strings.TrimSpace(n.Signature[m[5]:])
			rest = strings.TrimSpace(strings.TrimSuffix(rest, "}"))
			return n.Eff + "." + n.Ident + rest
		}
	}
	sig := strings.TrimPrefix(n.Signature, "pub ")
	return strings.TrimPrefix(sig, "def ")
}

func (s *searcher) where(n Name, opt GuideOptions) string {
	if n.Kind == KindStdlib {
		return n.File
	}
	file := n.File
	if n.Kind == KindAPI {
		file = opt.Prefix + file
	}
	if n.Line > 0 {
		file += ":" + strconv.Itoa(n.Line)
	}
	return file
}

func (s *searcher) note() string {
	return format(*s.rules.Messages.StdlibNote, map[string]string{"flix": s.flix})
}

// writeModList は mod の pub を 1 行ずつ出す（道 2）。
func (s *searcher) writeModList(out io.Writer, mod string, opt GuideOptions) {
	m := s.rules.Messages
	ns := opt.candidates(s.names.Mod(mod))
	type group struct {
		kind  Kind
		file  string
		names []Name
	}
	var groups []group
	for _, n := range ns {
		found := false
		for i := range groups {
			if groups[i].kind == n.Kind && groups[i].file == n.File {
				groups[i].names = append(groups[i].names, n)
				found = true
			}
		}
		if !found {
			groups = append(groups, group{n.Kind, n.File, []Name{n}})
		}
	}
	budget := s.rules.MaxLinesAll - 4
	lines, shown := 0, 0
	var firstFile string
	for _, g := range groups {
		if lines+1 >= budget {
			break
		}
		where := s.where(Name{Kind: g.kind, File: g.file}, opt)
		if g.kind == KindStdlib {
			where = g.file + s.note()
		}
		if firstFile == "" && g.kind != KindStdlib {
			firstFile = where
		}
		fmt.Fprintln(out, clip(format(*m.ListHead, map[string]string{"kind": string(g.kind), "mod": mod, "where": where, "n": strconv.Itoa(len(g.names))}), s.rules.MaxChars))
		lines++
		for _, n := range g.names {
			if lines >= budget {
				break
			}
			row := format(*m.ListRowBare, map[string]string{"sig": rowSig(n)})
			if n.Doc != "" {
				row = format(*m.ListRow, map[string]string{"sig": rowSig(n), "doc": n.Doc})
			}
			fmt.Fprintln(out, clip(row, s.rules.MaxChars))
			lines++
			shown++
		}
	}
	if rest := len(ns) - shown; rest > 0 {
		fmt.Fprintln(out, format(*m.ListTruncated, map[string]string{"n": strconv.Itoa(rest), "mod": mod}))
	}
	// WhyNot: refactor の案内だけにしない — ゲームの根の refactor は engine の索引を持たず、engine の Mod は api でしか引けない。
	if _, ok := s.digestMods()[mod]; ok {
		target := mod
		if renderingAPI(mod, "") {
			target += " --all"
		}
		fmt.Fprintln(out, format(*m.APIFooter, map[string]string{"kind": "guide", "mods": target}))
	}
	if firstFile != "" {
		file, _, _ := strings.Cut(firstFile, ":")
		fmt.Fprintln(out, format(*m.OutlineHint, map[string]string{"file": file}))
		fmt.Fprintln(out, format(*m.BodyHint, map[string]string{"name": mod + ".<名前>"}))
	}
}

// writeName は Mod.名前 を引く（道 3）。外れたら近い名前を出す。
func (s *searcher) writeName(out io.Writer, mod, ident string, opt GuideOptions) {
	hits := keepKinds(s.names.Exact(mod, ident), opt.Kinds)
	if len(hits) == 0 && s.loadStdlib() {
		hits = keepKinds(s.names.Exact(mod, ident), opt.Kinds)
	}
	if len(hits) > 0 {
		s.writeNameHits(out, hits, opt)
		return
	}
	s.loadStdlib()
	m := s.rules.Messages
	name := mod + "." + ident
	if s.stdlibOK {
		fmt.Fprintln(out, format(*m.NameMissing, map[string]string{"name": name, "flix": s.flix}))
	} else {
		fmt.Fprintln(out, format(*m.NameMissingNoStdlib, map[string]string{"name": name}))
	}
	near := s.nearNames(mod, ident, opt)
	if len(near) > 0 {
		fmt.Fprintln(out, format(*m.NearNames, map[string]string{"names": strings.Join(near, " / ")}))
	}
	extra := 0
	if len(near) == 0 {
		for i, h := range opt.visibleHits(s.index.Search(BuildQuery(camelWords(ident), s.rules), 0)) {
			if i >= s.rules.SearchFallback {
				break
			}
			s.showHit(out, h, opt)
			extra++
		}
	}
	if len(near) == 0 && extra == 0 {
		fmt.Fprintln(out, *m.SeeAlso)
	}
}

// writeNameHits は完全一致した名前を種類つきで並べる。
func (s *searcher) writeNameHits(out io.Writer, hits []Name, opt GuideOptions) {
	m := s.rules.Messages
	lines := 0
	hinted := false
	for _, n := range hits {
		if lines+3 > s.rules.MaxLines {
			break
		}
		var head string
		if n.Kind == KindStdlib {
			head = format(*m.NameHitStdlib, map[string]string{"name": n.Qualified(), "note": s.note()})
		} else {
			head = format(*m.NameHit, map[string]string{"kind": string(n.Kind), "name": n.Qualified(), "where": s.where(n, opt)})
		}
		fmt.Fprintln(out, clip(head, s.rules.MaxChars))
		lines++
		if n.Doc != "" {
			fmt.Fprintln(out, clip(format(*m.NameDoc, map[string]string{"doc": n.Doc}), s.rules.MaxChars))
			lines++
		}
		fmt.Fprintln(out, clip(format(*m.NameSig, map[string]string{"sig": n.Signature}), s.rules.MaxChars))
		lines++
		if n.Kind != KindStdlib && !hinted {
			fmt.Fprintln(out, format(*m.BodyHint, map[string]string{"name": n.Qualified()}))
			hinted = true
		}
	}
}

// close は 2 つの名前が近いか（編集距離か、一方がもう一方の頭）。
func (s *searcher) closeIdent(a, b string) bool {
	a, b = strings.ToLower(a), strings.ToLower(b)
	if a == b {
		return false
	}
	limit := s.rules.MaxDistance
	if len([]rune(a)) <= 3 && limit > 1 {
		limit = 1
	}
	if suggest.Distance(a, b) <= limit {
		return true
	}
	short, long := a, b
	if len(short) > len(long) {
		short, long = long, short
	}
	return len([]rune(short)) >= s.rules.MinPrefix && strings.HasPrefix(long, short)
}

// nearNames は外れた Mod.名前 の代わりになりそうな名前を、同じ mod の近い名前・identifiers の言い換え・
// 別の mod の同じ名前・近い mod の順に最大 maxNear 個。
func (s *searcher) nearNames(mod, ident string, opt GuideOptions) []string {
	var out []string
	seen := map[string]bool{}
	add := func(d string) {
		if !seen[d] && len(out) < s.rules.MaxNear {
			seen[d] = true
			out = append(out, d)
		}
	}
	t := s.names
	inMod := func(n Name) bool { return n.Mod == mod || n.Mod+"."+n.Eff == mod }
	modKnown := len(keepKinds(t.Mod(mod), opt.Kinds)) > 0
	if modKnown {
		for _, n := range opt.candidates(t.Mod(mod)) {
			if s.closeIdent(ident, n.Ident) {
				add(n.Qualified())
			}
		}
	}
	// 言い換えは同じ mod の中を先に見て、そこに無ければ別の mod の同じ働きの名前を出す。
	var synOther, synSame []Name
	for _, w := range s.rules.identifiers[strings.ToLower(ident)] {
		if w == strings.ToLower(ident) {
			continue
		}
		for _, n := range opt.candidates(t.sameIdent(w)) {
			if modKnown && inMod(n) {
				synSame = append(synSame, n)
			} else {
				synOther = append(synOther, n)
			}
		}
	}
	if len(synSame) == 0 {
		synSame = synOther
	}
	for _, n := range synSame {
		add(n.Qualified())
	}
	for _, n := range opt.candidates(t.sameIdent(ident)) {
		if !inMod(n) {
			add(n.Qualified())
		}
	}
	if !modKnown {
		for _, m := range t.Mods() {
			if (opt.All || !renderingAPI(m, "")) && s.closeIdent(mod, m) {
				add(m)
			}
		}
	}
	return out
}

// camelWords は getArgs を "get Args"（大文字の前で切る）にする。
func camelWords(ident string) string {
	var b strings.Builder
	for i, r := range strings.TrimSuffix(ident, "!") {
		if i > 0 && unicode.IsUpper(r) {
			b.WriteByte(' ')
		}
		if r == '_' {
			r = ' '
		}
		b.WriteRune(r)
	}
	return b.String()
}
