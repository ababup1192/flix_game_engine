package main

import (
	"encoding/json"
	"fmt"
	"os"
	"path/filepath"
	"sort"
	"strings"

	"github.com/ababup1192/flixlint/go/checkres"
	"github.com/ababup1192/flixlint/go/refactor"
)

// patternQuery は `usages --receiver T --what pattern`（--label を省いた形）の引数。
type patternQuery struct {
	receiver string
	limit    int // 0 は全部
	asJSON   bool
}

// parsePatternQuery は rest が欄を問わない record のパターンの問いか（usages・--receiver あり・--label なし・--what に pattern）。
// 当たらなければ ok=false（flixlint の usages へそのまま渡す）。--what に pattern 以外も並べた時は msg に断る訳を返す。
func parsePatternQuery(rest []string) (q patternQuery, ok bool, msg string) {
	q.limit = 10
	var pos []string
	label, what := false, ""
	for i := 0; i < len(rest); i++ {
		switch x := rest[i]; x {
		case "--receiver":
			if i+1 < len(rest) {
				i++
				q.receiver = rest[i]
			}
		case "--label":
			label = true
			i++
		case "--what":
			if i+1 < len(rest) {
				i++
				what = rest[i]
			}
		case "--all":
			q.limit = 0
		case "--limit":
			if i+1 < len(rest) {
				i++
				fmt.Sscanf(rest[i], "%d", &q.limit)
			}
		case "--json":
			q.asJSON = true
		default:
			if !strings.HasPrefix(x, "-") {
				pos = append(pos, x)
			}
		}
	}
	if len(pos) == 0 || pos[0] != "usages" || q.receiver == "" || label || len(pos) > 1 || what == "" {
		return q, false, ""
	}
	kinds := strings.Split(what, ",")
	has := false
	for _, k := range kinds {
		has = has || k == "pattern"
	}
	if !has {
		return q, false, ""
	}
	if len(kinds) > 1 {
		return q, false, "refactor usages: --label を省けるのは --what pattern だけ（読み・書き・組み立ては欄ごとに --label <欄> --receiver " + q.receiver + "）"
	}
	return q, true, ""
}

// RecordPattern は型 T を record のパターンで分解している所 1 つ。
type RecordPattern struct {
	File   string   `json:"file"`
	Line   int      `json:"line"`
	Col    int      `json:"col"`
	Owner  string   `json:"owner"`
	Fields []string `json:"fields"` // パターンに出る欄（書いた順）
	Rest   string   `json:"rest"`   // `| _`・`| r`（残りを束ねた名前）・""（閉じたパターン）
	Sure   bool     `json:"sure"`   // false は欄の組でしか当たらず、同じ組の別の型と見分けられない
}

func (p RecordPattern) where() string { return fmt.Sprintf("%s:%d:%d", p.File, p.Line, p.Col) }

func (p RecordPattern) text() string {
	s := "{ " + strings.Join(p.Fields, ", ")
	if p.Rest != "" {
		s += " " + p.Rest
	}
	return clipText(s+" }", 100)
}

func clipText(s string, n int) string {
	r := []rune(s)
	if len(r) <= n {
		return s
	}
	return string(r[:n]) + "…"
}

// patternTarget は --receiver の型: 欄の組（並べ替えた鍵）と、同じ組の別の型の置き場。
type patternTarget struct {
	sym, kind, decl string
	key             string
	others          []string
	external        bool // 宣言が索引のソースの外（パッケージ）で、欄の組では当てない
}

// patternAst は record のパターンの節を引く口（テストが差し替える）。
type patternAst interface {
	OfKind(kind string) []int32
	KindOf(n int32) string
	ChildrenIn(n int32, slot string) []int32
	Child(n int32, slot string) int32
	Attr(n int32, name string) (string, bool)
	SpanOf(n int32) refactor.Row
	RootName(n int32) string
	TypeOf(n int32) int32
	TypeHeads(t int32) []string
	AliasOf(t int32, name string) bool
	RecordFields(t int32) ([]refactor.RecordField, bool)
	ParentOf(n int32) int32
}

// astView は *refactor.Ast を patternAst にする（節の型と親は列のまま持つので口を足す）。
type astView struct{ *refactor.Ast }

func (a astView) TypeOf(n int32) int32   { return a.Type[n] }
func (a astView) ParentOf(n int32) int32 { return a.Parent[n] }

// findRecordPatterns は a の record のパターンのうち、型が t の物（欄の組だけで当たる物は t.others が無い時だけ sure）。
func findRecordPatterns(a patternAst, t patternTarget) []RecordPattern {
	var out []RecordPattern
	for _, n := range a.OfKind("Pattern.Record") {
		if p := a.ParentOf(n); p >= 0 && a.KindOf(p) == "Pattern.Record" {
			continue // `{ a | { b | _ } }` の内側は外側と同じ record
		}
		typ := a.TypeOf(n)
		sure, byLabels := false, false
		for _, h := range a.TypeHeads(typ) {
			if sameSym(h, t.sym) {
				sure = true
			}
		}
		if t.kind == "case" {
			if p := a.ParentOf(n); p >= 0 && a.KindOf(p) == "Pattern.Tag" {
				if s, ok := a.Attr(p, "symUse"); ok && sameSym(s, t.sym) {
					sure = true
				}
			}
		} else if !sure && a.AliasOf(typ, t.sym) {
			byLabels = true
		}
		if !sure && !byLabels {
			if fs, ok := a.RecordFields(typ); ok && t.key != "" && labelKey(fs) == t.key {
				byLabels = true
			}
		}
		if !sure && !byLabels {
			continue
		}
		span := a.SpanOf(n)
		p := RecordPattern{File: span.File, Line: span.Line, Col: span.Col, Owner: a.RootName(n), Sure: sure || len(t.others) == 0}
		for _, c := range a.ChildrenIn(n, "pats") {
			if l, ok := a.Attr(c, "label"); ok {
				p.Fields = append(p.Fields, l)
			}
		}
		if tail := a.Child(n, "pat"); tail >= 0 {
			switch a.KindOf(tail) {
			case "Pattern.Wild":
				p.Rest = "| _"
			case "Pattern.Var":
				name, _ := a.Attr(tail, "sym")
				p.Rest = "| " + lastSymPart(name)
			}
		}
		out = append(out, p)
	}
	sort.SliceStable(out, func(i, j int) bool {
		if out[i].File != out[j].File {
			return out[i].File < out[j].File
		}
		if out[i].Line != out[j].Line {
			return out[i].Line < out[j].Line
		}
		return out[i].Col < out[j].Col
	})
	return out
}

// sameSym は AST の名前 got（fpkg の物は $pkg$…$ の頭が付く）が索引の名前 want と同じ物か。
func sameSym(got, want string) bool {
	return got == want || strings.HasSuffix(got, "."+want) || strings.HasSuffix(got, "$"+want)
}

// lastSymPart は局所の名前の sym（`state$123` の形もある）から書いた名前を取る。
func lastSymPart(s string) string {
	if i := strings.IndexByte(s, '$'); i > 0 {
		s = s[:i]
	}
	return s[strings.LastIndex(s, ".")+1:]
}

func labelKey(fs []refactor.RecordField) string {
	ls := make([]string, len(fs))
	for i, f := range fs {
		ls[i] = f.Label
	}
	sort.Strings(ls)
	return strings.Join(ls, ",")
}

// resolvePatternTarget は --receiver を型 alias か enum の case（record の payload）に当て、欄の組と同じ組の別の型を引く。
func resolvePatternTarget(rows []refactor.Row, srcs map[string]string, receiver string) (patternTarget, error) {
	t, err := refactor.ResolveTarget(rows, receiver)
	if err != nil {
		return patternTarget{}, err
	}
	var shape refactor.Shape
	switch t.Kind {
	case "alias":
		if shape, err = refactor.FindAliasShape(srcs, t.Sym); err != nil {
			// パッケージの型（索引のソースの外）は欄の組が読めない。型の名前と AST の型の表の alias で当てる所だけ。
			return patternTarget{sym: t.Sym, kind: t.Kind, decl: orText(t.Decl, "宣言は索引の外"), external: true}, nil
		}
	case "case":
		var decl *refactor.Row
		for i := range rows {
			if rows[i].Kind == "case-decl" && rows[i].Sym == t.Sym {
				decl = &rows[i]
				break
			}
		}
		if decl == nil {
			return patternTarget{}, fmt.Errorf("case %s の宣言が索引に無い", t.Sym)
		}
		if shape, err = refactor.FindCaseShape(srcs[decl.File], *decl); err != nil {
			return patternTarget{}, err
		}
	default:
		return patternTarget{}, fmt.Errorf("--receiver %s は %s。record の型 alias か、record を持つ enum の case（E.C）を渡す", receiver, t.Kind)
	}
	ls := append([]string{}, shape.Fields...)
	sort.Strings(ls)
	key := strings.Join(ls, ",")
	own := fmt.Sprintf("%s:%d", shape.File, shape.Brace)
	var others []string
	for _, at := range refactor.AllShapeKeys(srcs)[key] {
		if at != own {
			others = append(others, at[:strings.LastIndex(at, ":")])
		}
	}
	sort.Strings(others)
	return patternTarget{sym: t.Sym, kind: t.Kind, decl: orText(t.Decl, shape.File), key: key, others: others}, nil
}

func orText(s, alt string) string {
	if s == "" {
		return alt
	}
	return s
}

// runPatternUsages は typed の索引（と同じ走行の汎用の AST）を今のソースに合わせてから、T を record のパターンで分解している所を並べる。
// WhyNot: spans の索引（名前の位置）からは引かない。record のパターンは spans に行が無く、欄の名前と型を持つのは汎用の AST だけ。
func runPatternUsages(out, errOut *strings.Builder, root string, q patternQuery, opts refactor.Options) int {
	dir := filepath.Join(root, "build", "refactor")
	gen := filepath.Join(dir, "generic-typed")
	for try := 0; ; try++ {
		args := []string{"index", "--stage", "typed"}
		if try > 0 {
			args = append(args, "--rebuild")
		}
		var o, e strings.Builder
		if code := refactor.Run(&o, &e, root, args, opts); code != 0 {
			errOut.WriteString(e.String())
			return code
		}
		if genericMatchesIndex(gen, filepath.Join(dir, "spans-typed.key")) {
			break
		}
		if try > 0 {
			fmt.Fprintf(errOut, "refactor usages: 汎用の AST（%s）が typed の索引と合わない（作り直しても）\n", gen)
			return 2
		}
	}
	cfg, err := refactor.LoadConfig(root)
	if err != nil {
		fmt.Fprintf(errOut, "refactor: %v\n", err)
		return 2
	}
	fl, err := refactor.FindFlixlint(root, "", cfg)
	if err != nil {
		fmt.Fprintf(errOut, "refactor: %v\n", err)
		return 2
	}
	ast, err := refactor.LoadAst(gen, fl)
	if err != nil {
		fmt.Fprintf(errOut, "refactor: %v\n", err)
		return 2
	}
	rows, err := refactor.ReadIndex(filepath.Join(dir, "spans-typed.tsv"), refactor.Typed)
	if err != nil {
		fmt.Fprintf(errOut, "refactor: %v\n", err)
		return 2
	}
	srcs := map[string]string{}
	for _, f := range ast.Files {
		if b, err := os.ReadFile(filepath.Join(root, f)); err == nil {
			srcs[filepath.ToSlash(f)] = string(b)
		}
	}
	t, err := resolvePatternTarget(rows, srcs, q.receiver)
	if err != nil {
		fmt.Fprintf(errOut, "refactor usages: %v\n", err)
		return 2
	}
	ps := findRecordPatterns(astView{ast}, t)
	return writePatternUsages(out, dir, t, ps, q)
}

// genericMatchesIndex は汎用の AST の写しが、今の typed の索引と同じ走行の物か（key.txt と spans-typed.key の鍵）。
func genericMatchesIndex(genDir, keyPath string) bool {
	g, err1 := os.ReadFile(filepath.Join(genDir, "key.txt"))
	k, err2 := os.ReadFile(keyPath)
	if err1 != nil || err2 != nil {
		return false
	}
	kf := strings.Fields(string(k))
	return len(kf) > 0 && strings.TrimSpace(string(g)) == kf[0]
}

func writePatternUsages(out *strings.Builder, dir string, t patternTarget, ps []RecordPattern, q patternQuery) int {
	var sure, unsure []RecordPattern
	for _, p := range ps {
		if p.Sure {
			sure = append(sure, p)
		} else {
			unsure = append(unsure, p)
		}
	}
	if q.asJSON {
		js, _ := json.Marshal(map[string]any{"op": "usages", "what": "pattern", "sym": t.sym, "kind": t.kind, "decl": t.decl, "sites": orNoPatterns(sure), "maybe": orNoPatterns(unsure), "sameShape": t.others})
		out.Write(js)
		out.WriteString("\n")
		return 0
	}
	owners, files := map[string]bool{}, map[string]bool{}
	open := 0
	for _, p := range sure {
		owners[p.Owner], files[p.File] = true, true
		if p.Rest != "" {
			open++
		}
	}
	notes := []string{"record のパターン（let { a = … | _ } = e・case { … } =>）で分解している所だけ。欄ごとの読み・書き・組み立ては --label <欄> --receiver " + t.sym}
	if t.external {
		notes = append(notes, "型の宣言がパッケージの中（索引のソースの外）なので、欄の組が同じ別の型と見分けていない")
	}
	if len(t.others) > 0 {
		notes = append(notes, fmt.Sprintf("欄の組が同じ別の型 %s があり、型の名前が残っていない %d か所はどちらか決められない（数えていない・末尾に ? で並べた）", strings.Join(t.others, "・"), len(unsure)))
	}
	var lines []string
	for _, p := range sure {
		lines = append(lines, p.where()+"\t"+p.Owner+"\t"+p.text())
	}
	for _, p := range unsure {
		lines = append(lines, p.where()+"\t"+p.Owner+"\t"+p.text()+" ?")
	}
	b := checkres.Brief{
		Head:  fmt.Sprintf("usages %s のパターン（%s・%s）", t.sym, t.kind, t.decl),
		Count: fmt.Sprintf("%d か所（残りを | で受ける %d・閉じた %d）・使う側 %d def・%d ファイル", len(sure), open, len(sure)-open, len(owners), len(files)),
		Notes: notes,
		Sites: checkres.Sites{Lines: lines, Limit: q.limit},
	}
	b.Sites.Save(filepath.Join(dir, "last-usages.txt"))
	out.WriteString(b.Text())
	return 0
}

func orNoPatterns(ps []RecordPattern) []RecordPattern {
	if ps == nil {
		return []RecordPattern{}
	}
	return ps
}
