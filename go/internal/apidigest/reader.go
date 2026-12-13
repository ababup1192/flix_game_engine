// digest の読み手（書き出しは apidigest.go）。
//
// WhyNot: hooks・doclookup を import しない — doclookup は stageengine 経由で hooks を import するので、
// hooks が doclookup を読むと import cycle になる。読み手をこの葉に置けば両方が使える。
package apidigest

import (
	"bufio"
	"fmt"
	"os"
	"path/filepath"
	"sort"
	"strings"
	"unicode/utf8"
)

// Entry は宣言 1 つ（`## Mod — file` の節の下の `- 説明` と、字下げの `宣言`）。
type Entry struct {
	Mod, File string
	Head      string // 節の見出しから ` を除いた字
	Parts     []string
	Doc, Decl string
	Line      int // 1 から
}

// Section は節 1 つ（`## Mod — file` から次の見出しまで）。
type Section struct {
	Mod, File string
	Digest    string   // digest 自体の engine の根からの相対パス
	Line      int      // digest での節の見出しの行（1 から）。各 Entry.Line はこの行を 1 とする。
	Lines     []string // 見出しを除いた節の行（末尾の空行は落とす）
	Entries   []Entry
}

// Entries は digest 1 本の行を宣言ごとに読む。
// WhyNot: 説明の先頭で宣言かどうかを決めない — `wrapWidth` で… のような説明が宣言に化ける。宣言は最後の部分が `pub で始まる物。
func Entries(lines []string) []Entry {
	var out []Entry
	head, mod, file := "", "", ""
	for i := 0; i < len(lines); i++ {
		t := lines[i]
		if h, ok := strings.CutPrefix(t, "## "); ok {
			head = strings.ReplaceAll(h, "`", "")
			mod, file, _ = strings.Cut(head, " — ")
			continue
		}
		if !strings.HasPrefix(t, "- ") {
			continue
		}
		start := i
		parts := []string{strings.TrimPrefix(t, "- ")}
		for i+1 < len(lines) && strings.HasPrefix(lines[i+1], "  ") {
			i++
			parts = append(parts, strings.TrimSpace(lines[i]))
		}
		decl, doc := parts[len(parts)-1], strings.Join(parts[:len(parts)-1], " ")
		if !strings.HasPrefix(decl, "`pub") && strings.HasPrefix(parts[0], "`") {
			decl, doc = parts[0], strings.Join(parts[1:], " ")
		}
		out = append(out, Entry{Mod: mod, File: file, Head: head, Parts: parts, Doc: doc, Decl: decl, Line: start + 1})
	}
	return out
}

// ReadLines は path の行（改行なし）。読めなければ空。
func ReadLines(path string) []string {
	f, err := os.Open(path)
	if err != nil {
		return nil
	}
	defer f.Close()
	var out []string
	sc := bufio.NewScanner(f)
	sc.Buffer(make([]byte, 0, 64*1024), 16*1024*1024)
	for sc.Scan() {
		out = append(out, sc.Text())
	}
	return out
}

// Sections は engine の docs/api-digest/*.md の節を、ファイル名順・出てくる順に返す。
func Sections(engine string) []Section {
	files, _ := filepath.Glob(filepath.Join(engine, "docs", "api-digest", "*.md"))
	sort.Strings(files)
	var out []Section
	for _, f := range files {
		rel, _ := filepath.Rel(engine, f)
		out = append(out, sectionsOf(filepath.ToSlash(rel), ReadLines(f))...)
	}
	return out
}

func sectionsOf(digest string, lines []string) []Section {
	var out []Section
	start := -1
	flush := func(end int) {
		if start < 0 {
			return
		}
		head := strings.ReplaceAll(strings.TrimPrefix(lines[start], "## "), "`", "")
		mod, file, _ := strings.Cut(head, " — ")
		body := lines[start+1 : end]
		for len(body) > 0 && strings.TrimSpace(body[len(body)-1]) == "" {
			body = body[:len(body)-1]
		}
		out = append(out, Section{Mod: mod, File: file, Digest: digest, Line: start + 1, Lines: body, Entries: Entries(lines[start:end])})
	}
	for i, l := range lines {
		if strings.HasPrefix(l, "## ") {
			flush(i)
			start = i
		}
	}
	flush(len(lines))
	return out
}

// FileMods は engine の根からの相対パス rel（スラッシュ区切り）を見出しのパスにそのまま持つ節の Mod。
// WhyNot: 末尾の一致を使わない — Draw.flix が TextDraw.flix に当たる。
func FileMods(engine, rel string) []string { return ModsOfFile(Sections(engine), rel) }

// ModsOfFile は FileMods の、読み済みの節から引く版。
func ModsOfFile(secs []Section, rel string) []string {
	var out []string
	for _, s := range secs {
		if s.File == rel {
			out = append(out, s.Mod)
		}
	}
	return out
}

// Find は Mod 名ちょうどの節。
func Find(secs []Section, mod string) (Section, bool) {
	for _, s := range secs {
		if s.Mod == mod {
			return s, true
		}
	}
	return Section{}, false
}

// Children は mod の入れ子の子の Mod（見出しが mod. で始まる節）。
func Children(secs []Section, mod string) []string {
	var out []string
	for _, s := range secs {
		if strings.HasPrefix(s.Mod, mod+".") {
			out = append(out, s.Mod)
		}
	}
	return out
}

// lineMax は畳んだ宣言 1 行の字数の上限。
const lineMax = 200

// Render は節の本文を maxLines 行・maxChars 字（どちらも 0 なら無制限）に収めて返す。
// 順に ①説明つきで全部 ②説明を落とした宣言 1 行ずつ（超えたら切って続きの 1 行）③宣言の名前だけ。
func Render(s Section, maxLines, maxChars int) string {
	fits := func(lines []string) bool {
		if maxLines > 0 && len(lines) > maxLines {
			return false
		}
		return maxChars <= 0 || utf8.RuneCountInString(strings.Join(lines, "\n")) <= maxChars
	}
	if fits(s.Lines) {
		return strings.Join(s.Lines, "\n")
	}
	var decls []string
	for _, e := range s.Entries {
		decls = append(decls, clipRunes(strings.TrimSpace(e.Decl), lineMax))
	}
	more := func(n int) string {
		return fmt.Sprintf("[api] ほか %d 個。全部は bin/fge api %s --all・1 つは bin/fge api %s.<名前>", n, s.Mod, s.Mod)
	}
	keep := len(decls)
	if maxLines > 0 && keep > maxLines {
		keep = maxLines - 1
	}
	for ; keep > 0; keep-- {
		lines := decls[:keep]
		if keep < len(decls) {
			lines = append(append([]string{}, lines...), more(len(decls)-keep))
		}
		if maxChars <= 0 || utf8.RuneCountInString(strings.Join(lines, "\n")) <= maxChars {
			return strings.Join(lines, "\n")
		}
	}
	names := make([]string, 0, len(s.Entries))
	for _, e := range s.Entries {
		names = append(names, NameOf(e.Decl))
	}
	return clipRunes(strings.Join(names, " "), max(maxChars-120, 200)) + "\n[api] 宣言は bin/fge api " + s.Mod
}

// NameOf は宣言の字（`pub def foo(…)`）から名前。読めなければ空。
func NameOf(decl string) string {
	f := strings.Fields(strings.Trim(decl, "`"))
	for i, w := range f {
		switch w {
		case "def", "enum", "type", "trait", "eff", "struct":
			j := i + 1
			if w == "type" && j < len(f) && f[j] == "alias" {
				j++
			}
			if j < len(f) {
				if p := strings.FieldsFunc(f[j], func(r rune) bool { return r == '(' || r == '[' || r == '{' || r == ':' }); len(p) > 0 {
					return p[0]
				}
				return ""
			}
		}
	}
	return ""
}

func clipRunes(s string, n int) string {
	r := []rune(s)
	if len(r) <= n {
		return s
	}
	return string(r[:n-1]) + "…"
}
