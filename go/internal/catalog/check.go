package catalog

import (
	"fmt"
	"io"
	"os"
	"path/filepath"
	"regexp"
	"slices"
	"sort"
	"strings"
)

var (
	labelTextRe = regexp.MustCompile(`\b(name|group)\s*=\s*"`)
	// 字で書き並べた all に出てくる物: List・Nil・case の名前・括弧・区切り。ほかの字（関数の呼び出し）が残れば計算で作っている。
	listedRe = regexp.MustCompile(`List#|Nil|(?:[A-Z]\w*\.)*[A-Z]\w*|-?\d[\d_.]*\w*|[\s{}()\[\],:]`)
	wordRe   = regexp.MustCompile(`\b[A-Z]\w*`)
	// A.B.Case の Case。前の mod や enum の名前が case と同じでも、書いたと数えない。
	lastWordRe = regexp.MustCompile(`\b(?:[A-Z]\w*\.)*([A-Z]\w*)`)
	useRe      = regexp.MustCompile(`\buse\s[^;]*;`)
	functionRe = regexp.MustCompile(`\b(?:[A-Z]\w*\.)*[a-z]\w*`)
)

// Problems は一覧の enum（GameCatalog.Entry）の書き方の誤りと、止めない知らせ。ソースだけで見る。
func (s *Source) Problems() (bad []Problem, notes []string) {
	titles := map[string]*entry{}
	for _, e := range s.entries {
		add := func(pos int, format string, args ...any) {
			bad = append(bad, Problem{e.file.rel, e.file.line(pos), fmt.Sprintf(format, args...)})
		}
		if e.enum == nil {
			notes = append(notes, fmt.Sprintf("%s:%d 名前の enum %s が src に見つからない（抜けを数えられない）", e.file.rel, e.file.line(e.pos), e.target))
		}
		if !e.matched && (e.enum == nil || len(e.enum.cases) > 1) && e.label.file != nil {
			add(e.label.from, "%s の label が引数を match で case ごとに分けていない（足した case の名前の書き忘れが止まらない）", e.target)
		}
		for _, a := range e.arms {
			if a.name == "" {
				add(a.from, "%s の label に「その他」の腕がある。case ごとに名前を書く", e.target)
			}
		}
		if e.label.file != nil {
			for _, m := range labelTextRe.FindAllStringSubmatchIndex(e.file.code[e.label.from:e.label.to], -1) {
				from := e.label.from + m[1]
				if end := strings.IndexByte(e.file.code[from:], '"'); end >= 0 && strings.TrimSpace(e.file.text[from:from+end]) == "" {
					add(e.label.from+m[0], "%s の label の %s が空", e.target, e.file.code[e.label.from+m[2]:e.label.from+m[3]])
				}
			}
		}
		if e.title == "" {
			add(e.pos, "%s の section が、セクションの題を \"…\" の字だけで返していない（直す所と使う所を引けない）", e.target)
		} else if first := titles[e.title]; first != nil {
			add(e.pos, "%s と %s の section が同じ「%s」（ID が区別できない）", first.target, e.target, e.title)
		} else {
			titles[e.title] = e
		}
		if e.enum == nil {
			continue
		}
		all := useRe.ReplaceAllString(e.all, "")
		called := s.calledBodies(e, all)
		words := map[string]bool{}
		for _, m := range lastWordRe.FindAllStringSubmatch(all+called, -1) {
			words[m[1]] = true
		}
		var missing []string
		for _, c := range e.enum.cases {
			if !words[c] {
				missing = append(missing, c)
			}
		}
		if len(missing) == 0 && !e.enum.singleton {
			continue
		}
		if e.enum.singleton || len(missing) == len(e.enum.cases) && listedRe.ReplaceAllString(all, "") != "" {
			notes = append(notes, fmt.Sprintf("%s:%d %s の all は計算で作っているので、抜けを数えられない（case: %s）", e.file.rel, e.file.line(e.allPos), e.target, strings.Join(e.enum.cases, "・")))
			continue
		}
		if listedRe.ReplaceAllString(all, "") != "" {
			add(e.allPos, "%s の all に %s が 1 度も出てこない。計算で足しているなら、その case を all の中に書く", e.target, strings.Join(missing, "・"))
			continue
		}
		add(e.allPos, "%s の all に %s が無い%s", e.target, strings.Join(missing, "・"), e.wholeList())
	}
	return bad, notes
}

// calledBodies は、all が呼んでいる、項目の列を返す src の関数の本文。case の列を別の関数に分けて書いた all も数えるため。
// WhyNot: 呼んだ関数の全部を数えない — 並べ替えの順を決める関数は全部の case を書くので、all の抜けが隠れる。
func (s *Source) calledBodies(e *entry, all string) string {
	var b strings.Builder
	for _, name := range functionRe.FindAllString(all, -1) {
		for scope := e.file.scopeAt(e.pos); ; scope = scope[:max(strings.LastIndexByte(scope, '.'), 0)] {
			if d, ok := s.defs[join(scope, name)]; ok {
				if eq := bodyStart(d.file.code, d); eq >= 0 && returnsListOf(d.file.code[d.from:eq], e.enum.name) {
					b.WriteString("\n" + d.file.code[eq:d.to])
				}
				break
			}
			if scope == "" {
				break
			}
		}
	}
	return b.String()
}

// returnsListOf は、関数の署名 sig の戻り値が enum の値の集まり（List[Kind] など）か。
func returnsListOf(sig, enum string) bool {
	_, result, ok := cutLast(sig, ":")
	return ok && regexp.MustCompile(`^\s*(?:List|Vector|Set|Chain|Nel|Option)\[(?:\w+\.)*`+regexp.QuoteMeta(enum[strings.LastIndexByte(enum, '.')+1:])+`\]`).MatchString(result)
}

func cutLast(s, sep string) (before, after string, found bool) {
	if i := strings.LastIndex(s, sep); i >= 0 {
		return s[:i], s[i+len(sep):], true
	}
	return s, "", false
}

// missingSections は、名前を付けたのに一覧の JSON に出ていない enum。
func (s *Source) missingSections(book *Book) (bad []Problem) {
	for _, e := range s.entries {
		if e.title != "" && !slices.ContainsFunc(book.Sections, func(sec Section) bool { return sec.Title == e.title }) {
			bad = append(bad, Problem{e.file.rel, e.file.line(e.pos), fmt.Sprintf("%s（%s）が一覧に無い。CatalogOut.write の sections に GameCatalog.section(…) を足す", e.target, e.title)})
		}
	}
	return bad
}

// wholeList は、all を丸ごと置き換える字の 1 句。値を持つ case がある enum では、入れる値が分からないので空。
func (e *entry) wholeList() string {
	body := e.enum.file.code[e.enum.pos:e.enum.end]
	if i := strings.IndexByte(body, '{'); i < 0 || strings.Contains(body[i:], "(") {
		return ""
	}
	names := make([]string, len(e.enum.cases))
	for i, c := range e.enum.cases {
		names[i] = e.target + "." + c
	}
	return "。全部なら List#{" + strings.Join(names, ", ") + "}"
}

// Check は一覧の検査。止める物があれば 1。カタログを必ず作るゲームなら、載せ忘れも止める。
func Check(out, errOut io.Writer, root string) (int, error) {
	required, err := Required(root)
	if err != nil {
		return 2, err
	}
	return inspect(out, errOut, root, required, required)
}

// CheckRequired は、必ず作るゲームと同じ強さで見る（スターターの説明の残りだけは止めない）。スターター自身を確かめる口。
func CheckRequired(out, errOut io.Writer, root string) (int, error) {
	return inspect(out, errOut, root, true, false)
}

// CheckLint は仕上げの lint の中の検査。必ず作るゲームでなければ何もしない。
func CheckLint(out, errOut io.Writer, root string) (int, error) {
	required, err := Required(root)
	if err != nil {
		return 2, err
	}
	if !required {
		return 0, nil
	}
	if os.Getenv("FGE_GPU") == "off" {
		fmt.Fprintln(out, "[catalog] FGE_GPU=off なので、絵の要る検査を飛ばした（GPU のある所で bin/fge catalog build）")
		if err := Gate(root); err != nil {
			fmt.Fprintf(errOut, "!! %v\n", err)
			return 1, nil
		}
		return 0, nil
	}
	return inspect(out, errOut, root, true, true)
}

func inspect(out, errOut io.Writer, root string, required, starter bool) (int, error) {
	src, err := LoadSource(root)
	if err != nil {
		return 2, err
	}
	bad, notes := src.Problems()
	if required {
		missing, err := src.missing(root, starter)
		if err != nil {
			return 2, err
		}
		bad = append(bad, missing...)
	}
	book, err := Load(root, src)
	items := 0
	switch {
	case err != nil:
		bad = append(bad, Problem{File: "一覧:", What: err.Error()})
	default:
		if book.stale != "" {
			bad = append(bad, Problem{File: "一覧:", What: book.stale})
		}
		book.checkPictures(src)
		book.noteSimilarThumbs()
		bad = append(bad, book.problems...)
		bad = append(bad, src.missingSections(book)...)
		if required {
			docs, err := LoadDocs(root)
			if err != nil {
				return 2, err
			}
			bad = append(bad, book.demands(docs)...)
			bad = append(bad, book.wholePictures(src)...)
		}
		notes = append(notes, book.notes...)
		items += len(book.Overview)
		for _, s := range book.Sections {
			items += len(s.Items)
		}
	}
	for _, n := range notes {
		fmt.Fprintf(out, "  ・%s\n", n)
	}
	for _, p := range bad {
		fmt.Fprintf(errOut, "!! %s\n", p)
	}
	if len(bad) > 0 {
		fmt.Fprintf(errOut, "[catalog] 直す所 %d 件\n", len(bad))
		return 1, nil
	}
	fmt.Fprintf(out, "[catalog] OK（項目 %d・画面 %d・知らせ %d）\n", items, len(book.Screens), len(notes))
	return 0, nil
}

// Lint はコミット時の検査。args は触った .flix で、それが属すゲームごとに名前の書き方だけを見る（JSON は読まない）。
func Lint(_, errOut *strings.Builder, root string, args []string) (int, error) {
	games := map[string]bool{}
	for _, a := range args {
		if g := gameOf(root, a); g != "" {
			games[g] = true
		}
	}
	var dirs []string
	for g := range games {
		dirs = append(dirs, g)
	}
	sort.Strings(dirs)
	code := 0
	for _, g := range dirs {
		src, err := LoadSource(filepath.Join(root, g))
		if err != nil {
			return 2, err
		}
		bad, _ := src.Problems()
		for _, p := range bad {
			p.File = filepath.ToSlash(filepath.Join(g, p.File))
			fmt.Fprintf(errOut, "!! %s\n", p)
			code = 1
		}
	}
	if code != 0 {
		fmt.Fprintln(errOut, "[catalog] ゲームの一覧（GameCatalog.Entry）の名前の書き忘れを直す")
	}
	return code, nil
}

// gameOf は file の属すゲームの、root からの相対（project.json と src がある一番近い上のフォルダ。無ければ ""）。
func gameOf(root, file string) string {
	for d := filepath.Dir(filepath.FromSlash(file)); ; d = filepath.Dir(d) {
		_, noProject := os.Stat(filepath.Join(root, d, "project.json"))
		_, noSrc := os.Stat(filepath.Join(root, d, "src"))
		if noProject == nil && noSrc == nil {
			return d
		}
		if d == "." || d == string(filepath.Separator) {
			return ""
		}
	}
}
