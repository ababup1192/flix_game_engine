package layers

import (
	"os"
	"path/filepath"
	"regexp"
	"strings"
)

// Effect は effect の宣言 1 つ（完全名と宣言のあるファイル）。
type Effect struct {
	Name string // 例: Platform.Input・Loop
	File string
}

var (
	effDeclRe = regexp.MustCompile(`^(\s*)(?:pub\s+)?eff\s+([A-Z][A-Za-z0-9_]*)`)
	modDeclRe = regexp.MustCompile(`^(\s*)(?:pub\s+)?mod\s+([A-Z][A-Za-z0-9_.]*)`)
	tokenRe   = regexp.MustCompile(`[A-Z][A-Za-z0-9_]*(?:\.[A-Z][A-Za-z0-9_]*)*`)
	withRe    = regexp.MustCompile(`\bwith\s+(?:handler\s+)?([A-Z][A-Za-z0-9_]*(?:\.[A-Z][A-Za-z0-9_]*)*)`)
)

// stripCode は 1 行から行コメントと文字列の中身を落とす（字の検査が文字列やコメントの中の語を拾わないように）。
func stripCode(line string) string {
	var b strings.Builder
	inStr := false
	for i := 0; i < len(line); i++ {
		c := line[i]
		if inStr {
			if c == '\\' {
				i++
			} else if c == '"' {
				inStr = false
			}
			continue
		}
		if c == '"' {
			inStr = true
			continue
		}
		if c == '/' && i+1 < len(line) && line[i+1] == '/' {
			break
		}
		b.WriteByte(c)
	}
	return b.String()
}

func readCode(root, rel string) ([]string, error) {
	data, err := os.ReadFile(filepath.Join(root, filepath.FromSlash(rel)))
	if err != nil {
		return nil, err
	}
	lines := strings.Split(string(data), "\n")
	for i, l := range lines {
		lines[i] = stripCode(l)
	}
	return lines, nil
}

// FindEffects は src のファイルから `eff` の宣言を字で拾う（索引に effect は載らない）。
// mod の入れ子は字下げで追う（このリポジトリの .flix は mod の中を 4 字下げで書く）。
func FindEffects(root string, files []File) ([]Effect, error) {
	var out []Effect
	for _, f := range files {
		if f.Kind != Src {
			continue
		}
		lines, err := readCode(root, f.Path)
		if err != nil {
			return nil, err
		}
		type frame struct {
			indent int
			name   string
		}
		var stack []frame
		for _, l := range lines {
			if m := modDeclRe.FindStringSubmatch(l); m != nil {
				ind := len(m[1])
				for len(stack) > 0 && stack[len(stack)-1].indent >= ind {
					stack = stack[:len(stack)-1]
				}
				stack = append(stack, frame{ind, m[2]})
				continue
			}
			if m := effDeclRe.FindStringSubmatch(l); m != nil {
				ind := len(m[1])
				for len(stack) > 0 && stack[len(stack)-1].indent >= ind {
					stack = stack[:len(stack)-1]
				}
				parts := make([]string, 0, len(stack)+1)
				for _, s := range stack {
					parts = append(parts, s.name)
				}
				parts = append(parts, m[2])
				out = append(out, Effect{Name: strings.Join(parts, "."), File: f.Path})
			}
		}
	}
	return out, nil
}

// effectPositions は 1 ファイルの「effect を書く位置」（`\ ` の後ろから `=` か行末まで・`{` の集合は閉じるまで・`with <名前>`）の字を返す。
func effectPositions(lines []string) []string {
	var out []string
	for i := 0; i < len(lines); i++ {
		l := lines[i]
		if j := strings.Index(l, `\ `); j >= 0 {
			seg := l[j+1:]
			if k := strings.IndexByte(seg, '='); k >= 0 {
				seg = seg[:k]
			}
			// 集合が行をまたぐ時は閉じるまで足す。
			for n := i; strings.Count(seg, "{") > strings.Count(seg, "}") && n+1 < len(lines) && n < i+8; n++ {
				seg += " " + lines[n+1]
				if k := strings.IndexByte(seg, '='); k >= 0 {
					seg = seg[:k]
					break
				}
			}
			out = append(out, seg)
		}
		for _, m := range withRe.FindAllStringSubmatch(l, -1) {
			out = append(out, m[1])
		}
	}
	return out
}

// EffectUses は 1 ファイルが effect の位置で書いた effect ごとの回数（自分が宣言した effect は数えない）。
func EffectUses(root string, f File, effs []Effect) (map[string]int, error) {
	lines, err := readCode(root, f.Path)
	if err != nil {
		return nil, err
	}
	text := strings.Join(lines, "\n")
	// 取り込みで短くした名前: `use Prefix.{.., Bare, ..}`・`use Prefix.Bare`。
	alias := map[string]string{}
	for _, e := range effs {
		if e.File == f.Path {
			continue
		}
		i := strings.LastIndexByte(e.Name, '.')
		if i < 0 {
			alias[e.Name] = e.Name
			continue
		}
		prefix, bare := e.Name[:i], e.Name[i+1:]
		short := regexp.MustCompile(`\buse\s+` + regexp.QuoteMeta(e.Name) + `\b`)
		group := regexp.MustCompile(`\buse\s+` + regexp.QuoteMeta(prefix) + `\.\{[^}]*\b` + bare + `\b[^}]*\}`)
		if short.MatchString(text) || group.MatchString(text) {
			alias[bare] = e.Name
		}
	}
	full := map[string]bool{}
	for _, e := range effs {
		if e.File != f.Path {
			full[e.Name] = true
		}
	}
	uses := map[string]int{}
	for _, seg := range effectPositions(lines) {
		for _, tok := range tokenRe.FindAllString(seg, -1) {
			if full[tok] {
				uses[tok]++
			} else if n, ok := alias[tok]; ok {
				uses[n]++
			}
		}
	}
	return uses, nil
}
