package doclookup

// 名前の表: engine の api-digest・ゲームの src・Flix の標準ライブラリの宣言を Mod → 名前 で引けるようにする。
// api は docs/api-digest/*.md（読み手は index.go の digestEntries と同じ）、src と stdlib は flixdecl で読む。

import (
	"archive/zip"
	"fmt"
	"io"
	"io/fs"
	"os"
	"path/filepath"
	"regexp"
	"sort"
	"strings"

	"github.com/ababup1192/flix_game_engine/go/internal/flixdecl"
)

// Name は名前の表の 1 件（宣言 1 つ）。eff の op は Eff に eff の名前が入る。
type Name struct {
	Kind      Kind
	Mod       string
	Ident     string
	Eff       string
	Signature string
	Doc       string
	File      string
	Line      int
	// Pub は pub の宣言か。非 pub は表の Add で別に持ち、Exact・Mod・Mods・Len・sameIdent には出ない（今の使い手は pub だけ）。
	Pub bool
}

// Qualified は Mod.名前（eff の op は Mod.Eff.op）。
func (n Name) Qualified() string {
	if n.Eff != "" {
		return n.Mod + "." + n.Eff + "." + n.Ident
	}
	return n.Mod + "." + n.Ident
}

// NameTable は Mod → 名前の表。api・src・stdlib の順に足した並びを保つ。
type NameTable struct {
	names   []Name
	byMod   map[string][]int
	byKey   map[string][]int // mod + "\x00" + ident（eff の op は mod.Eff でも引ける）
	byIdent map[string][]int // 小文字の名前
	mods    []string
	// priv は非 pub の宣言（ExactAny・NearIdents だけが読む）。
	priv      []Name
	privByKey map[string][]int
}

func newNameTable() *NameTable {
	return &NameTable{byMod: map[string][]int{}, byKey: map[string][]int{}, byIdent: map[string][]int{}, privByKey: map[string][]int{}}
}

// Add は名前を足す。
func (t *NameTable) Add(ns ...Name) {
	for _, n := range ns {
		if !n.Pub {
			t.privByKey[n.Mod+"\x00"+n.Ident] = append(t.privByKey[n.Mod+"\x00"+n.Ident], len(t.priv))
			t.priv = append(t.priv, n)
			continue
		}
		i := len(t.names)
		t.names = append(t.names, n)
		if _, seen := t.byMod[n.Mod]; !seen {
			t.mods = append(t.mods, n.Mod)
		}
		t.byMod[n.Mod] = append(t.byMod[n.Mod], i)
		t.byKey[n.Mod+"\x00"+n.Ident] = append(t.byKey[n.Mod+"\x00"+n.Ident], i)
		if n.Eff != "" {
			k := n.Mod + "." + n.Eff + "\x00" + n.Ident
			t.byKey[k] = append(t.byKey[k], i)
		}
		l := strings.ToLower(n.Ident)
		t.byIdent[l] = append(t.byIdent[l], i)
	}
}

func (t *NameTable) pick(ix []int) []Name {
	out := make([]Name, 0, len(ix))
	for _, i := range ix {
		out = append(out, t.names[i])
	}
	return out
}

// HasMod は mod に宣言が 1 つでもあるか。
func (t *NameTable) HasMod(mod string) bool { return len(t.byMod[mod]) > 0 }

// Mod は mod の宣言を足した順に返す。
func (t *NameTable) Mod(mod string) []Name { return t.pick(t.byMod[mod]) }

// Exact は mod の名前 ident の宣言（完全一致）。
func (t *NameTable) Exact(mod, ident string) []Name { return t.pick(t.byKey[mod+"\x00"+ident]) }

// Mods は mod の名前を足した順に返す。
func (t *NameTable) Mods() []string { return t.mods }

// Len は名前の数。
func (t *NameTable) Len() int { return len(t.names) }

// sameIdent は名前が（大小を問わず）ident の宣言。
func (t *NameTable) sameIdent(ident string) []Name { return t.pick(t.byIdent[strings.ToLower(ident)]) }

var (
	declIdentRe = regexp.MustCompile(`^pub\s+(?:(?:opaque|lawful|sealed)\s+)*(?:def|enum|type\s+alias|type|struct|trait|eff)\s+([A-Za-z][A-Za-z0-9_]*!?)`)
	effOpRe     = regexp.MustCompile(`^pub\s+eff\s+([A-Za-z][A-Za-z0-9_]*)\s*\{\s*def\s+([A-Za-z][A-Za-z0-9_]*!?)`)
)

// identOf は宣言の字から (名前, eff の名前)。読めなければ名前が空。
func identOf(decl string) (ident, eff string) {
	if m := effOpRe.FindStringSubmatch(decl); m != nil {
		return m[2], m[1]
	}
	if m := declIdentRe.FindStringSubmatch(decl); m != nil {
		return m[1], ""
	}
	return "", ""
}

// namesOfMods は flixdecl の走査結果を名前にする（kind・file は呼ぶ側が決める）。
func namesOfMods(mods []flixdecl.ModDecls, kind Kind, file string) []Name {
	var out []Name
	for _, md := range mods {
		for _, d := range md.Decls {
			ident, eff := identOf(d.Text)
			if ident == "" {
				continue
			}
			out = append(out, Name{Kind: kind, Mod: md.Mod, Ident: ident, Eff: eff, Signature: d.Text, Doc: d.Doc, File: file, Line: d.Line, Pub: !d.Private})
		}
	}
	return out
}

// scanOptions は src・stdlib の宣言の読み方（入れ子の mod を点でつなぎ、struct・trait も拾う）。
var scanOptions = flixdecl.ScanOptions{NestedMods: true, Types: true, Private: true}

// digestEntry は api-digest の宣言 1 つ（`## Mod — file` の節の下の `- 説明` と、字下げの `宣言`）。
type digestEntry struct {
	Mod, File string
	Head      string // 節の見出しから ` を除いた字
	Parts     []string
	Doc, Decl string
	Line      int // 1 から
}

// digestEntries は api-digest 1 本を宣言ごとに読む。
func digestEntries(lines []string) []digestEntry {
	var out []digestEntry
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
		if strings.HasPrefix(parts[0], "`") {
			decl, doc = parts[0], strings.Join(parts[1:], " ")
		}
		out = append(out, digestEntry{Mod: mod, File: file, Head: head, Parts: parts, Doc: doc, Decl: decl, Line: start + 1})
	}
	return out
}

// apiNames は api-digest 1 本の名前。File は宣言があるソース（見出しの後ろ）で、digest 自体ではない。
func apiNames(path string) []Name {
	var out []Name
	for _, e := range digestEntries(readFileLines(path)) {
		decl := strings.Trim(e.Decl, "`")
		ident, eff := identOf(decl)
		if ident == "" {
			continue
		}
		out = append(out, Name{Kind: KindAPI, Mod: e.Mod, Ident: ident, Eff: eff, Signature: decl, Doc: e.Doc, File: e.File, Pub: true})
	}
	return out
}

// srcNames はゲームの根 game の walk の下の .flix の宣言（File は game からの相対）。
func srcNames(game string, s Source) []Name {
	var out []Name
	suffix := firstNonEmpty(s.Suffix, ".flix")
	var files []string
	_ = filepath.WalkDir(filepath.Join(game, filepath.FromSlash(s.Walk)), func(path string, d fs.DirEntry, err error) error {
		if err == nil && !d.IsDir() && strings.HasSuffix(d.Name(), suffix) {
			files = append(files, path)
		}
		return nil
	})
	sort.Strings(files)
	for _, f := range files {
		data, err := os.ReadFile(f)
		if err != nil {
			continue
		}
		rel, _ := filepath.Rel(game, f)
		out = append(out, namesOfMods(flixdecl.ScanTextWith(string(data), scanOptions), KindSrc, filepath.ToSlash(rel))...)
	}
	return out
}

// loadStdlibNames は Flix の jar（s.Jar の中の s.Prefix の下の .flix）の宣言を読む。外から取るので load。
func loadStdlibNames(jar string, s Source) ([]Name, error) {
	zr, err := zip.OpenReader(jar)
	if err != nil {
		return nil, err
	}
	defer zr.Close()
	var out []Name
	for _, f := range zr.File {
		rest, ok := strings.CutPrefix(f.Name, s.Prefix)
		if !ok || !strings.HasSuffix(f.Name, ".flix") || skipped(rest, s.Skip) {
			continue
		}
		rc, err := f.Open()
		if err != nil {
			return nil, fmt.Errorf("%s: %v", f.Name, err)
		}
		data, err := io.ReadAll(rc)
		rc.Close()
		if err != nil {
			return nil, fmt.Errorf("%s: %v", f.Name, err)
		}
		out = append(out, namesOfMods(flixdecl.ScanTextWith(string(data), scanOptions), KindStdlib, f.Name)...)
	}
	return out, nil
}

func skipped(rest string, skip []string) bool {
	for _, p := range skip {
		if strings.HasPrefix(rest, p) {
			return true
		}
	}
	return false
}

// flixVersion は engine の根の flix.toml（r.FlixVersionFile）の鍵（r.FlixVersionKey）の値。読めなければ空。
func flixVersion(engine string, r *Rules) string {
	data, err := os.ReadFile(filepath.Join(engine, r.FlixVersionFile))
	if err != nil {
		return ""
	}
	re := regexp.MustCompile(`(?m)^\s*` + regexp.QuoteMeta(r.FlixVersionKey) + `\s*=\s*"([^"]+)"`)
	if m := re.FindSubmatch(data); m != nil {
		return string(m[1])
	}
	return ""
}

// loadNames は engine の api と、ゲームの src の名前を読む（標準ライブラリは要る時だけ）。
func loadNames(engine, game string, r *Rules) *NameTable {
	t := newNameTable()
	for _, s := range r.Sources {
		switch {
		case s.Kind == KindAPI && s.Glob != "":
			files, _ := filepath.Glob(filepath.Join(engine, filepath.FromSlash(s.Glob)))
			sort.Strings(files)
			for _, f := range files {
				t.Add(apiNames(f)...)
			}
		case s.Kind == KindSrc && s.Walk != "" && game != "":
			t.Add(srcNames(game, s)...)
		}
	}
	return t
}
