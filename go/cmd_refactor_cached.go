package main

import (
	"crypto/sha256"
	"encoding/hex"
	"encoding/json"
	"fmt"
	"os"
	"path/filepath"
	"regexp"
	"sort"
	"strconv"
	"strings"
	"time"

	"github.com/ababup1192/flixlint/go/refactor"
)

// WhyNot: --cached で flixlint の refactor.Run を通さない。Run は索引の鍵を取るだけでも flix.jar の版を java で読み、
// 宣言の索引が古ければ作り直しに行く。別の担当が書き換え中で型が通らない・常駐の枠が埋まっている時に待たされる。

// cachedQuery は --cached の問い。
type cachedQuery struct {
	op, target, kind, stage string
	all, head, numbered     bool
	lines                   int
	asJSON                  bool
}

// cachedOps は --cached で引ける操作。
// WhyNot: usages・refs などは引かない。直したファイルの使い所が抜けた古い答えのまま書き換えに進むと、直し漏れが残る。
var cachedOps = map[string]bool{"search": true, "show": true, "outline": true}

func parseCachedQuery(rest []string) (cachedQuery, error) {
	q := cachedQuery{stage: "resolved"}
	var pos []string
	for i := 0; i < len(rest); i++ {
		x := rest[i]
		value := func() (string, error) {
			if i+1 >= len(rest) {
				return "", fmt.Errorf("%s には値が要ります", x)
			}
			i++
			return rest[i], nil
		}
		var err error
		switch x {
		case "--cached":
		case "--all":
			q.all = true
		case "--head":
			q.head = true
		case "--numbered":
			q.numbered = true
		case "--json":
			q.asJSON = true
		case "--kind":
			q.kind, err = value()
		case "--stage":
			q.stage, err = value()
		case "--lines":
			var v string
			if v, err = value(); err == nil {
				if q.lines, err = strconv.Atoi(v); err != nil || q.lines < 1 {
					err = fmt.Errorf("--lines には 1 以上の数を渡してください: %s", v)
				}
			}
		default:
			if strings.HasPrefix(x, "-") {
				return q, fmt.Errorf("--cached と組めない旗 %s（組めるのは --kind・--all・--head・--lines・--numbered・--stage・--json）", x)
			}
			pos = append(pos, x)
		}
		if err != nil {
			return q, err
		}
	}
	if len(pos) == 0 {
		return q, fmt.Errorf("操作がありません")
	}
	q.op = pos[0]
	if !cachedOps[q.op] {
		return q, fmt.Errorf("--cached は search・show・outline だけ（%s は索引を今のソースに合わせてから答える。古い答えで直さないように）", q.op)
	}
	if len(pos) != 2 {
		return q, fmt.Errorf("%s には名前（outline はファイル）を 1 つ渡してください（a,b で複数）", q.op)
	}
	q.target = pos[1]
	if q.stage != "resolved" && q.stage != "typed" {
		return q, fmt.Errorf("知らない stage %s（resolved か typed）", q.stage)
	}
	return q, nil
}

// cachedDecls は読んだ宣言の索引と、作った後に直したファイル。
type cachedDecls struct {
	path    string
	built   time.Time
	rows    []refactor.Row
	changed map[string]bool // 中身が替わった・消えたファイル
	added   []string        // 索引に無い .flix（索引に入れたファイルと同じフォルダの物）
}

// cachedDeclHeader は flixlint の show が書く decl.tsv の頭の行の目印。
const cachedDeclHeader = "# fge-refactor-decls 1"

// loadCachedDecls は decl.tsv を読み、#file の行のハッシュ（中身の sha256 の頭 8 バイト）を今のファイルと比べる。
func loadCachedDecls(root, stage string) (cachedDecls, error) {
	rel := filepath.Join("build", "refactor", "spans-"+stage+".decl.tsv")
	path := filepath.Join(root, rel)
	info, err := os.Stat(path)
	if err != nil {
		// WhyNot: 立てたての worktree で止めない。ここで止まると担当は grep へ戻る。main の索引でも
		// #file のハッシュを worktree の中身と比べるので、替わったファイルの答えには目印が付く。
		if main := mainCheckoutOf(root); main != "" {
			if mi, merr := os.Stat(filepath.Join(main, rel)); merr == nil {
				path, info, err = filepath.Join(main, rel), mi, nil
			}
		}
	}
	if err != nil {
		return cachedDecls{}, fmt.Errorf("索引が無い（%s）。--cached は作りに行かない。作るのは --cached を外して流すか bin/fge refactor index --decls", relTo(root, path))
	}
	data, err := os.ReadFile(path)
	if err != nil {
		return cachedDecls{}, err
	}
	lines := strings.Split(string(data), "\n")
	if !strings.HasPrefix(lines[0], cachedDeclHeader+" ") {
		return cachedDecls{}, fmt.Errorf("%s の形が読めない（頭の行が %q でない）。--cached を外して流すと作り直す", relTo(root, path), cachedDeclHeader)
	}
	d := cachedDecls{path: path, built: info.ModTime(), changed: map[string]bool{}}
	listed := map[string]bool{}
	dirs := map[string]bool{}
	for _, line := range lines[1:] {
		if rest, ok := strings.CutPrefix(line, "#file "); ok {
			f, h, ok := strings.Cut(rest, " ")
			if !ok {
				continue
			}
			listed[f] = true
			dirs[filepath.Dir(f)] = true
			if fileHash16(filepath.Join(root, f)) != h {
				d.changed[f] = true
			}
			continue
		}
		c := strings.Split(line, "\t")
		if len(c) != 9 {
			continue
		}
		var n [4]int
		for i := range n {
			n[i], _ = strconv.Atoi(c[2+i])
		}
		d.rows = append(d.rows, refactor.Row{Kind: c[0], File: c[1], Line: n[0], Col: n[1], EndLine: n[2], EndCol: n[3], Sym: c[6], Owner: c[7], Extra: c[8]})
	}
	for dir := range dirs {
		entries, _ := os.ReadDir(filepath.Join(root, dir))
		for _, e := range entries {
			f := filepath.ToSlash(filepath.Join(dir, e.Name()))
			if strings.HasSuffix(e.Name(), ".flix") && !listed[f] {
				d.added = append(d.added, f)
			}
		}
	}
	sort.Strings(d.added)
	return d, nil
}

// mainCheckoutOf は root が git の linked worktree の時に main の作業ツリーの根を返す（そうでなければ ""）。
// .git がファイルで "gitdir: <main>/.git/worktrees/<名前>" を指す形だけを読む（git を起こさない）。
func mainCheckoutOf(root string) string {
	b, err := os.ReadFile(filepath.Join(root, ".git"))
	if err != nil {
		return ""
	}
	gitdir, ok := strings.CutPrefix(strings.TrimSpace(string(b)), "gitdir: ")
	if !ok {
		return ""
	}
	i := strings.LastIndex(filepath.ToSlash(gitdir), "/.git/worktrees/")
	if i < 0 {
		return ""
	}
	return filepath.FromSlash(filepath.ToSlash(gitdir)[:i])
}

// fileHash16 は flixlint の decl.tsv の #file と同じハッシュ（読めなければ ""）。
func fileHash16(path string) string {
	b, err := os.ReadFile(path)
	if err != nil {
		return ""
	}
	h := sha256.Sum256(b)
	return hex.EncodeToString(h[:8])
}

func relTo(root, p string) string {
	if r, err := filepath.Rel(root, p); err == nil && !strings.HasPrefix(r, "..") {
		return filepath.ToSlash(r)
	}
	return p
}

// headLine は答えの頭の 1 行: どの索引を・いつ作った物か・その後に直したファイルの数。
func (d cachedDecls) headLine(root string) string {
	s := fmt.Sprintf("--cached: 索引 %s（%s に作った・java を起こさずに読んだ）・その後に直したファイル %d", relTo(root, d.path), d.built.Format("2006-01-02 15:04:05"), len(d.changed)+len(d.added))
	if len(d.added) > 0 {
		s += fmt.Sprintf("（うち足したファイル %d は索引に無いので答えに出ない）", len(d.added))
	}
	return s
}

// cachedFile は 1 つのファイルの今の字（読んだ物を覚える）。
type cachedFiles struct {
	root  string
	lines map[string][]string
}

func (c *cachedFiles) get(f string) []string {
	if c.lines == nil {
		c.lines = map[string][]string{}
	}
	if ls, ok := c.lines[f]; ok {
		return ls
	}
	b, err := os.ReadFile(filepath.Join(c.root, f))
	var ls []string
	if err == nil {
		ls = strings.Split(string(b), "\n")
	}
	c.lines[f] = ls
	return ls
}

var cachedKindName = map[string]string{"def-decl": "def", "enum-decl": "enum", "case-decl": "case", "alias-decl": "alias"}

// cachedFound は search・outline の 1 件。Edited は索引の後に直したファイルの物（行は今の字から探し直した所）。
type cachedFound struct {
	refactor.Found
	Edited bool `json:"edited,omitempty"`
	Gone   bool `json:"gone,omitempty"` // 直したファイルで同じ名前の宣言が見つからない（行は索引の時の物）
}

// found は索引の宣言の行を今のソースに合わせた 1 件にする。直したファイルは同じ名前の宣言を今の字から探し直す。
func (d cachedDecls) found(r refactor.Row, files *cachedFiles) cachedFound {
	kind := cachedKindName[r.Kind]
	f := cachedFound{Found: refactor.Found{Sym: r.Sym, Kind: kind, File: r.File, Line: r.Line}}
	lines := files.get(r.File)
	if d.changed[r.File] {
		f.Edited = true
		if at, _, ok := declLineByText(lines, kind, lastSymName(r.Sym), r.Line); ok {
			f.Line = at
		} else {
			f.Gone = true
		}
	}
	if kind == "def" {
		f.Pub = r.HasFlag("pub")
	}
	if f.Line >= 1 && f.Line <= len(lines) {
		l := lines[f.Line-1]
		if kind != "def" && kind != "case" {
			f.Pub = strings.Contains(l, "pub ")
		}
		f.Sig = clipText(strings.TrimSpace(l), 120)
	}
	return f
}

func lastSymName(sym string) string { return sym[strings.LastIndex(sym, ".")+1:] }

// declLineByText は lines の中の、kind の宣言 name の行のうち near に一番近い物（1 から）と、名前の桁（UTF-16・1 から）。
func declLineByText(lines []string, kind, name string, near int) (int, int, bool) {
	word := map[string]string{"def": "def", "enum": "enum", "alias": "type alias", "case": "case"}[kind]
	if word == "" {
		return 0, 0, false
	}
	re := regexp.MustCompile(`\b` + word + `\s+(` + regexp.QuoteMeta(name) + `)\b`)
	best, col := -1, 0
	for i, l := range lines {
		if m := re.FindStringSubmatchIndex(l); m != nil {
			if best < 0 || absDiff(i+1, near) < absDiff(best, near) {
				best, col = i+1, utf16ColAt(l, m[2])
			}
		}
	}
	return best, col, best > 0
}

func absDiff(a, b int) int {
	if a < b {
		return b - a
	}
	return a - b
}

// utf16ColAt はバイトの位置を 1 から数えた UTF-16 の桁にする（索引の桁と同じ数え方）。
func utf16ColAt(line string, at int) int {
	n := 1
	for _, r := range line[:at] {
		if r >= 0x10000 {
			n += 2
		} else {
			n++
		}
	}
	return n
}

func runCached(out, errOut *strings.Builder, root string, rest []string) int {
	q, err := parseCachedQuery(rest)
	if err != nil {
		fmt.Fprintf(errOut, "refactor: %v\n", err)
		return 2
	}
	d, err := loadCachedDecls(root, q.stage)
	if err != nil {
		fmt.Fprintf(errOut, "refactor %s --cached: %v\n", q.op, err)
		return 2
	}
	files := &cachedFiles{root: root}
	var body strings.Builder
	var code int
	switch q.op {
	case "search":
		code = cachedSearch(&body, d, q, files)
	case "outline":
		code = cachedOutline(&body, errOut, root, d, q, files)
	default:
		code = cachedShow(&body, errOut, d, q, files)
	}
	if q.asJSON {
		out.WriteString(body.String())
		return code
	}
	out.WriteString(d.headLine(root) + "\n")
	text := body.String()
	if q.numbered {
		text = numberShown(text)
	}
	out.WriteString(text)
	if len(d.changed) > 0 && q.op != "show" {
		out.WriteString("（「直した」の行は索引の後に直したファイルの物: 行は今の字から同じ名前の宣言を探し直した所。今の索引で引くなら --cached を外す）\n")
	}
	return code
}

func (d cachedDecls) all(files *cachedFiles) []cachedFound {
	var out []cachedFound
	for _, r := range d.rows {
		if _, ok := cachedKindName[r.Kind]; ok {
			out = append(out, d.found(r, files))
		}
	}
	return out
}

func cachedMarks(f cachedFound) string {
	m := ""
	if f.Pub && f.Kind != "case" {
		m += "  pub"
	}
	if f.Doc {
		m += "  doc"
	}
	if f.Gone {
		m += "  直した（同じ名前の宣言が今のファイルに無い）"
	} else if f.Edited {
		m += "  直した"
	}
	return m
}

func cachedSearch(w *strings.Builder, d cachedDecls, q cachedQuery, files *cachedFiles) int {
	all := d.all(files)
	byKey := map[string]cachedFound{}
	plain := make([]refactor.Found, len(all))
	for i, f := range all {
		plain[i] = f.Found
		byKey[f.Sym+"\x00"+f.Kind] = f
	}
	hits := refactor.Search(plain, q.target, q.kind, func(f refactor.Found) string { return docAbove(files.get(f.File), f.Line) })
	found := make([]cachedFound, len(hits))
	for i, h := range hits {
		f := byKey[h.Sym+"\x00"+h.Kind]
		f.Doc = h.Doc
		found[i] = f
	}
	code := 0
	if len(found) == 0 {
		code = 1
	}
	if q.asJSON {
		writeCachedJSON(w, q, d, map[string]any{"found": found}, code)
		return code
	}
	shown := found
	if !q.all && len(shown) > 30 {
		shown = shown[:30]
	}
	fmt.Fprintf(w, "search %s: %d 件\n", q.target, len(found))
	for _, f := range shown {
		fmt.Fprintf(w, "  %s:%d  %s %s%s\n", f.File, f.Line, f.Kind, f.Sym, cachedMarks(f))
	}
	if len(shown) < len(found) {
		fmt.Fprintf(w, "  …ほか %d 件（--all で全部・--kind def|enum|case|alias で絞る）\n", len(found)-len(shown))
	}
	return code
}

// docAbove は宣言の上に続く /// コメントの字（@ の注記の行は飛ばす）。
func docAbove(lines []string, line int) string {
	var doc []string
	for i := line - 2; i >= 0 && i < len(lines); i-- {
		l := strings.TrimSpace(lines[i])
		if strings.HasPrefix(l, "@") {
			continue
		}
		if !strings.HasPrefix(l, "///") {
			break
		}
		doc = append([]string{strings.TrimSpace(strings.TrimPrefix(l, "///"))}, doc...)
	}
	return strings.Join(doc, "\n")
}

func cachedOutline(w, errOut *strings.Builder, root string, d cachedDecls, q cachedQuery, files *cachedFiles) int {
	all := d.all(files)
	indexed := map[string]bool{}
	for _, f := range all {
		indexed[f.File] = true
	}
	var found []cachedFound
	for _, f := range strings.Split(q.target, ",") {
		if filepath.IsAbs(f) {
			if r, err := filepath.Rel(root, f); err == nil {
				f = r
			}
		}
		f = sameFileIn(root, indexed, filepath.ToSlash(filepath.Clean(f)))
		if !indexed[f] {
			fmt.Fprintf(errOut, "refactor outline --cached: %s は索引に無い（根からの相対パスで。例 src/World.flix）\n", f)
			return 2
		}
		var in []cachedFound
		enumAt := map[int]bool{}
		for _, x := range all {
			if x.File == f && x.Kind == "enum" {
				enumAt[x.Line] = true
			}
		}
		for _, x := range all {
			if x.File == f && !(x.Kind == "case" && enumAt[x.Line]) {
				in = append(in, x)
			}
		}
		sort.SliceStable(in, func(i, j int) bool { return in[i].Line < in[j].Line })
		found = append(found, in...)
	}
	type outlined struct {
		cachedFound
		Doc string `json:"doc,omitempty"` // 浅い方が勝つので、埋め込みの Doc（search の目印）を隠す
	}
	docs := make([]outlined, len(found))
	for i, f := range found {
		docs[i] = outlined{f, firstDocLine(files.get(f.File), f.Line)}
	}
	if q.asJSON {
		writeCachedJSON(w, q, d, map[string]any{"found": docs}, 0)
		return 0
	}
	file := ""
	for i, f := range found {
		if f.File != file {
			file = f.File
			mark := ""
			if d.changed[file] {
				mark = "  直した（行は今の字から同じ名前の宣言を探し直した所）"
			}
			fmt.Fprintf(w, "outline %s%s\n", file, mark)
		}
		indent := "  "
		if f.Kind == "case" {
			indent = "      "
		}
		marks := ""
		if f.Gone {
			marks = "  直した（同じ名前の宣言が今のファイルに無い）"
		}
		if docs[i].Doc != "" {
			marks = outlineDocSep + docs[i].Doc + marks
		}
		fmt.Fprintf(w, "%s%d  %s%s\n", indent, f.Line, f.Sig, marks)
	}
	return 0
}

// sameFileIn は f を索引の書くパスに替える（engine の根の src/ はパッケージの src/ への symlink 集）。
func sameFileIn(root string, indexed map[string]bool, f string) string {
	if indexed[f] {
		return f
	}
	want, err := filepath.EvalSymlinks(filepath.Join(root, f))
	if err != nil {
		return f
	}
	for g := range indexed {
		if got, err := filepath.EvalSymlinks(filepath.Join(root, g)); err == nil && got == want {
			return g
		}
	}
	return f
}

// cachedShown は show の 1 件。
type cachedShown struct {
	Sym   string `json:"sym"`
	Kind  string `json:"kind"`
	Via   string `json:"via,omitempty"`
	File  string `json:"file"`
	Start int    `json:"start"`
	End   int    `json:"end"`
	Text  string `json:"text"`
	Note  string `json:"note,omitempty"`
}

func cachedShow(w, errOut *strings.Builder, d cachedDecls, q cachedQuery, files *cachedFiles) int {
	var shown []cachedShown
	code := 0
	for _, name := range strings.Split(q.target, ",") {
		name = strings.TrimSpace(name)
		if name == "" {
			continue
		}
		s, err := d.show(name, files)
		if err != nil {
			fmt.Fprintf(errOut, "refactor show --cached: %v\n", err)
			code = 2
			continue
		}
		shown = append(shown, s)
	}
	if q.asJSON {
		writeCachedJSON(w, q, d, map[string]any{"shown": shown}, code)
		return code
	}
	for i, s := range shown {
		if i > 0 {
			w.WriteString("\n")
		}
		kind := s.Kind
		if s.Via != "" {
			kind += "・" + s.Via + " を持つ"
		}
		if s.Note != "" {
			kind += "・" + s.Note
		}
		fmt.Fprintf(w, "── %s:%d-%d  %s（%s）\n%s\n", s.File, s.Start, s.End, s.Sym, kind, clipBody(s.Text, q.head, q.lines))
	}
	return code
}

// show は name の宣言の本文。直したファイルの物は、同じ名前の宣言を今の字から探し、括弧を数えて範囲を決め直す。
func (d cachedDecls) show(name string, files *cachedFiles) (cachedShown, error) {
	t, err := refactor.ResolveTarget(d.rows, name)
	if err != nil {
		return cachedShown{}, err
	}
	s := cachedShown{Sym: t.Sym, Kind: t.Kind}
	if t.Kind == "case" {
		s.Via, s.Sym, s.Kind = t.Sym, t.Sym[:strings.LastIndex(t.Sym, ".")], "enum"
	}
	want := map[string]string{"def": "def-decl", "enum": "enum-decl", "alias": "alias-decl"}[s.Kind]
	var decl *refactor.Row
	for i := range d.rows {
		if d.rows[i].Kind == want && d.rows[i].Sym == s.Sym {
			decl = &d.rows[i]
			break
		}
	}
	if decl == nil {
		return cachedShown{}, fmt.Errorf("%s（%s）の宣言は索引の外（パッケージの物）", name, s.Kind)
	}
	lines := files.get(decl.File)
	if lines == nil {
		return cachedShown{}, fmt.Errorf("%s が読めません", decl.File)
	}
	s.File = decl.File
	var start, end int
	if d.changed[decl.File] {
		at, col, ok := declLineByText(lines, s.Kind, lastSymName(s.Sym), decl.Line)
		if !ok {
			return cachedShown{}, fmt.Errorf("%s は %s から消えたらしい（索引の後に直したファイル。--cached を外すと作り直して引く）", s.Sym, decl.File)
		}
		start = commentStart(at, lines)
		if s.Kind == "def" {
			end = indentEnd(at, lines)
		} else {
			end = bracketEnd(at, col, lines)
		}
		s.Note = "索引の後に直したファイル: 今の字から探し直した範囲"
	} else {
		start, end = declSpan(*decl, lines)
	}
	if start < 1 || end > len(lines) || start > end {
		return cachedShown{}, fmt.Errorf("%s の範囲 %d-%d がファイルの外（--cached を外すと作り直して引く）", name, start, end)
	}
	s.Start, s.End = start, end
	s.Text = strings.Join(lines[start-1:end], "\n")
	return s, nil
}

// declSpan は宣言の行の範囲（1 から・両端を含む）: def は索引の ext=（/// から本文の終わり）、enum と型 alias は括弧を数える。
func declSpan(r refactor.Row, lines []string) (int, int) {
	if p := strings.Split(r.Attr("ext"), ":"); len(p) == 4 {
		s, e1 := strconv.Atoi(p[0])
		e, e2 := strconv.Atoi(p[2])
		if e1 == nil && e2 == nil {
			return docStart(s, lines), e
		}
	}
	return docStart(r.Line, lines), bracketEnd(r.Line, r.Col, lines)
}

// docStart は start の上に続く ///・@ の行を範囲に入れる。
func docStart(start int, lines []string) int {
	for start > 1 {
		t := strings.TrimSpace(lines[start-2])
		if !strings.HasPrefix(t, "///") && !strings.HasPrefix(t, "@") {
			break
		}
		start--
	}
	return start
}

// commentStart は start の上に続くコメント（///・//）と @ の行を範囲に入れる（索引の ext= が /// から下のコメントまでを含むのに合わせる）。
func commentStart(start int, lines []string) int {
	for start > 1 {
		t := strings.TrimSpace(lines[start-2])
		if !strings.HasPrefix(t, "//") && !strings.HasPrefix(t, "@") {
			break
		}
		start--
	}
	return start
}

// indentEnd は def の行 line から、字下げが def より深い行（と空行）が続く最後の行。
// WhyNot: def に括弧の数え方を使わない。`def f(…): T =` の行で深さ 0 に戻り、本文の 1 行目より前で終わる。
func indentEnd(line int, lines []string) int {
	depth := indentOf(lines[line-1])
	end := line
	for i := line; i < len(lines); i++ {
		if strings.TrimSpace(lines[i]) == "" {
			continue
		}
		if indentOf(lines[i]) <= depth {
			break
		}
		end = i + 1
	}
	return end
}

func indentOf(l string) int { return len(l) - len(strings.TrimLeft(l, " \t")) }

// bracketEnd は宣言の名前の所（line・col）から括弧（{ [ (）を数え、深さ 0 で行が終わった所を本文の終わりにする。
// 数えるのは `=` か `{` を過ぎてから（`enum E[a]` の [ で止まらない）。字の列とコメントの中は数えない。
// WhyNot: flixlint の show の数え方を呼ばずに写す。その関数は Builder（flix.jar の版を java で読む）を通った後にしか無く、
// --cached は java を起こさないための旗。
func bracketEnd(line, col int, lines []string) int {
	depth, started, opened := 0, false, false
	for i := line - 1; i < len(lines); i++ {
		l := lines[i]
		from := 0
		if i == line-1 {
			from = byteAtUTF16(l, col)
		}
		inStr := false
		for j := from; j < len(l); j++ {
			c := l[j]
			if inStr {
				if c == '\\' {
					j++
				} else if c == '"' {
					inStr = false
				}
				continue
			}
			switch {
			case c == '"':
				inStr = true
			case c == '/' && j+1 < len(l) && l[j+1] == '/':
				j = len(l)
			case c == '=' && !started:
				started = true
			case c == '{' || c == '[' || c == '(':
				if c == '{' {
					started = true
				}
				if started {
					depth++
					opened = true
				}
			case c == '}' || c == ']' || c == ')':
				if started {
					depth--
				}
			}
		}
		if started && depth <= 0 && (opened || strings.Contains(l[from:], "=")) {
			if !opened && i+1 < len(lines) && continuesType(lines[i+1]) {
				continue
			}
			return i + 1
		}
	}
	return len(lines)
}

func continuesType(next string) bool {
	t := strings.TrimSpace(next)
	return strings.HasPrefix(t, "|") || strings.HasPrefix(t, "->") || strings.HasPrefix(t, "+") || strings.HasPrefix(t, "&")
}

// byteAtUTF16 は 1 から数えた UTF-16 の桁を、その行のバイトの位置にする。
func byteAtUTF16(line string, col int) int {
	n := 1
	for i, r := range line {
		if n >= col {
			return i
		}
		if r >= 0x10000 {
			n += 2
		} else {
			n++
		}
	}
	return len(line)
}

// clipBody は show の --head・--lines と同じ切り方（削った行の数を末尾に言う）。
func clipBody(text string, head bool, lines int) string {
	ls := strings.Split(text, "\n")
	keep := len(ls)
	if head {
		keep = 0
		for keep < len(ls) && strings.HasPrefix(strings.TrimSpace(ls[keep]), "///") {
			keep++
		}
		for start := keep; keep < len(ls) && keep-start < 8; {
			l := strings.TrimSpace(ls[keep])
			keep++
			if strings.HasSuffix(l, "=") || strings.HasSuffix(l, "{") || strings.Contains(l, " = ") {
				break
			}
		}
	}
	if lines > 0 && lines < keep {
		keep = lines
	}
	if keep >= len(ls) {
		return text
	}
	return strings.Join(ls[:keep], "\n") + fmt.Sprintf("\n    …（あと %d 行。全部は --head・--lines を外す）", len(ls)-keep)
}

func writeCachedJSON(w *strings.Builder, q cachedQuery, d cachedDecls, body map[string]any, code int) {
	changed := make([]string, 0, len(d.changed))
	for f := range d.changed {
		changed = append(changed, f)
	}
	sort.Strings(changed)
	body["op"], body["target"], body["exit"] = q.op, q.target, code
	body["cached"] = map[string]any{"index": d.path, "built": d.built.Format(time.RFC3339), "changed": changed, "added": d.added}
	js, _ := json.Marshal(body)
	w.Write(js)
	w.WriteString("\n")
}

// numberShown は show の答えの本文の各行の頭に、元のファイルの行番号を付ける（頭の行 `── file:始め-終わり` から数える）。
// 番号と本文の間はタブ 1 つ（cat -n と同じ形）。切った目印の行（…（あと N 行）と、宣言の間の空行には付けない。
func numberShown(text string) string {
	lines := strings.Split(text, "\n")
	n, end, width := 0, -1, 0
	for i, l := range lines {
		if m := shownHeadLine.FindStringSubmatch(l); m != nil {
			n, _ = strconv.Atoi(m[2])
			end, _ = strconv.Atoi(m[3])
			width = len(m[3])
			continue
		}
		if end < 0 || n > end {
			continue
		}
		if shownClipLine.MatchString(l) {
			end = -1
			continue
		}
		lines[i] = fmt.Sprintf("%*d\t%s", width, n, l)
		n++
	}
	return strings.Join(lines, "\n")
}

var (
	shownHeadLine = regexp.MustCompile(`^── (\S+):(\d+)-(\d+)  `)
	shownClipLine = regexp.MustCompile(`^    …（あと \d+ 行。全部は --head・--lines を外す）$`)
)
