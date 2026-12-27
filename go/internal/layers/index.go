package layers

import (
	"bufio"
	"fmt"
	"os"
	"path/filepath"
	"strings"
)

// Ref は索引の参照 1 件（参照元のファイルと、参照した宣言の名前）。
type Ref struct {
	File string
	Sym  string
}

// Index は refactor の索引（build/refactor/spans-resolved.{decl,refs}.tsv）の、この検査に要る部分。
type Index struct {
	DeclFile map[string]string // 宣言の名前（Mod.名前）→ 宣言のあるファイル
	Decls    []Decl
	Refs     []Ref
	RefCount map[string]int // 宣言の名前 → 参照された回数（どのファイルからでも）
	topMods  map[string][]modCount
}

// Decl は索引の宣言 1 件。
type Decl struct {
	Kind string // def-decl・enum-decl・alias-decl・case-decl
	File string
	Sym  string
	Pub  bool
	// Inst は trait の instance の def。
	Inst bool
	// ExtLine・ExtCol は宣言の全体（注釈から本文の終わりまで）の始まり（1 起点・無ければ 0）。
	ExtLine, ExtCol int
}

type modCount struct {
	mod string
	n   int
}

// realPath は根の src/<pkg>/… の写しの道を、実体の <pkg>/src/… に直す（索引に写しの道で載る時がある）。
func realPath(p string) string {
	if !strings.HasPrefix(p, "src/") {
		return p
	}
	rest := p[4:]
	pk, r, ok := strings.Cut(rest, "/")
	if !ok {
		return p
	}
	return pk + "/src/" + r
}

// LoadIndex は索引を読む。無ければ、作り方を添えてエラーにする。
func LoadIndex(root string) (*Index, error) {
	dir := filepath.Join(root, "build", "refactor")
	ix := &Index{DeclFile: map[string]string{}, RefCount: map[string]int{}, topMods: map[string][]modCount{}}
	err := eachLine(filepath.Join(dir, "spans-resolved.decl.tsv"), func(c []string) {
		if len(c) < 7 {
			return
		}
		f := realPath(c[1])
		ix.DeclFile[c[6]] = f
		d := Decl{Kind: c[0], File: f, Sym: c[6]}
		if len(c) > 8 {
			for _, w := range strings.Fields(c[8]) {
				if w == "pub" {
					d.Pub = true
				} else if w == "inst" {
					d.Inst = true
				} else if rest, ok := strings.CutPrefix(w, "ext="); ok {
					fmt.Sscanf(rest, "%d:%d", &d.ExtLine, &d.ExtCol)
				}
			}
		}
		ix.Decls = append(ix.Decls, d)
		if c[0] != "case-decl" {
			ix.addMod(f, strings.SplitN(c[6], ".", 2)[0])
		}
	})
	if err != nil {
		return nil, err
	}
	err = eachLine(filepath.Join(dir, "spans-resolved.refs.tsv"), func(c []string) {
		if len(c) < 5 {
			return
		}
		ix.Refs = append(ix.Refs, Ref{File: realPath(c[1]), Sym: c[4]})
		ix.RefCount[c[4]]++
	})
	if err != nil {
		return nil, err
	}
	return ix, nil
}

func (ix *Index) addMod(file, mod string) {
	list := ix.topMods[file]
	for i := range list {
		if list[i].mod == mod {
			list[i].n++
			return
		}
	}
	ix.topMods[file] = append(list, modCount{mod, 1})
}

// TopMod はファイルの宣言のうち一番多い最上位の mod（表示の名札。同数なら先に出た方）。
func (ix *Index) TopMod(file string) string {
	best, n := "", 0
	for _, mc := range ix.topMods[file] {
		if mc.n > n {
			best, n = mc.mod, mc.n
		}
	}
	if best == "" {
		return strings.TrimSuffix(filepath.Base(file), ".flix")
	}
	return best
}

func eachLine(path string, fn func(cols []string)) error {
	f, err := os.Open(path)
	if err != nil {
		return fmt.Errorf("索引を読めません（%v）。bin/fge refactor search <語> で索引を作ってください", err)
	}
	defer f.Close()
	sc := bufio.NewScanner(f)
	sc.Buffer(make([]byte, 1<<20), 1<<24)
	for sc.Scan() {
		line := sc.Text()
		if line == "" || line[0] == '#' {
			continue
		}
		fn(strings.Split(line, "\t"))
	}
	return sc.Err()
}
