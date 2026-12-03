package shape

import (
	"fmt"
	"os"
	"path/filepath"
	"sort"
	"strings"

	"github.com/ababup1192/flix_game_engine/go/internal/suggest"
)

// 別のファイルの部品を use で呼ぶ（"def": "props/phone.shape.json#phone"、# を省くとファイルの parts 全体）。
// 組む前に呼ばれたファイルを検査して defs へ写し、台本には 1 つの doc として渡す。
// 写した物が doc のハッシュに入るので、呼ばれたファイルを直すと呼んだ側の glb も古い扱いになる。

const fileRefSuffix = ".shape.json"

// isFileRef は use の def が別のファイルを指すか。
func isFileRef(def string) bool {
	file, _, _ := strings.Cut(def, "#")
	return strings.HasSuffix(file, fileRefSuffix)
}

type importer struct {
	root     string // 一番上のファイルのフォルダ（defs の鍵はここからの相対パス）
	defs     map[string]any
	mats     map[string]any
	errors   []Issue
	warnings []Issue
	loading  map[string]bool
	cache    map[string]Checked
}

// resolveUses は doc の中の別ファイルの use を defs へ写す。誤りのある use は列から除く。
func resolveUses(ck *Checked, path string) {
	im := &importer{root: filepath.Dir(path), defs: map[string]any{}, mats: map[string]any{},
		loading: map[string]bool{filepath.Clean(path): true}, cache: map[string]Checked{}}
	if d, ok := ck.Doc["defs"].(map[string]any); ok {
		im.defs = d
	}
	if m, ok := ck.Doc["materials"].(map[string]any); ok {
		im.mats = m
	}
	for _, k := range sortedKeys(im.defs) {
		im.defs[k] = im.rewrite(im.defs[k], filepath.Dir(path), "", "defs."+k)
	}
	if parts, ok := ck.Doc["parts"].([]any); ok {
		ck.Doc["parts"] = im.rewriteList(parts, filepath.Dir(path), "", "parts")
	}
	for k, v := range im.defs {
		if v == nil {
			delete(im.defs, k)
		}
	}
	if len(im.defs) > 0 {
		ck.Doc["defs"] = im.defs
	}
	if len(im.mats) > 0 {
		ck.Doc["materials"] = im.mats
	}
	ck.Errors = append(ck.Errors, im.errors...)
	ck.Warnings = append(ck.Warnings, im.warnings...)
}

// rewrite は部品の中の use を辿る。dir は部品を書いたファイルのフォルダ、prefix はそのファイルの defs の鍵の頭
// （一番上のファイルなら ""）。ok が false の部品は呼べない use で、親の列から除く。
func (im *importer) rewrite(v any, dir, prefix, at string) any {
	p, ok := v.(map[string]any)
	if !ok {
		return v
	}
	if kids, ok := p["children"].([]any); ok {
		p["children"] = im.rewriteList(kids, dir, prefix, at+".children")
	}
	if p["type"] != "use" {
		return p
	}
	def, _ := p["def"].(string)
	switch {
	case isFileRef(def):
		key, ok := im.importRef(def, dir, at+".def")
		if !ok {
			return nil
		}
		p["def"] = key
	case prefix != "":
		p["def"] = prefix + "#" + def
	}
	return p
}

func (im *importer) rewriteList(xs []any, dir, prefix, at string) []any {
	out := make([]any, 0, len(xs))
	for i, x := range xs {
		if got := im.rewrite(x, dir, prefix, fmt.Sprintf("%s[%d]", at, i)); got != nil {
			out = append(out, got)
		}
	}
	return out
}

// importRef は "file#name" を読み、defs の鍵（一番上のフォルダからの相対パス＋#名前）を返す。
func (im *importer) importRef(def, dir, at string) (string, bool) {
	file, name, hasName := strings.Cut(def, "#")
	abs := filepath.Clean(filepath.Join(dir, file))
	rel, err := filepath.Rel(im.root, abs)
	if err != nil {
		rel = abs
	}
	rel = filepath.ToSlash(rel)
	key := rel
	if hasName {
		key = rel + "#" + name
	}
	if _, done := im.defs[key]; done {
		return key, true
	}
	if im.loading[abs] {
		im.errors = append(im.errors, Issue{at, fmt.Sprintf("'%s' が自分を呼び返している（use の輪）", file)})
		return "", false
	}
	ck, err := im.load(abs)
	if err != nil {
		im.errors = append(im.errors, Issue{at, fmt.Sprintf("'%s' が読めない: %v", file, err)})
		return "", false
	}
	im.loading[abs] = true
	defer delete(im.loading, abs)
	return key, im.copyFrom(ck, rel, filepath.Dir(abs), key, name, hasName, at)
}

func (im *importer) load(abs string) (Checked, error) {
	if ck, ok := im.cache[abs]; ok {
		return ck, nil
	}
	ck, err := checkOne(abs)
	if err != nil {
		return ck, err
	}
	rel, _ := filepath.Rel(im.root, abs)
	for _, e := range ck.Errors {
		im.errors = append(im.errors, Issue{filepath.ToSlash(rel) + ": " + e.Path, e.Msg})
	}
	im.cache[abs] = ck
	return ck, nil
}

// copyFrom は読んだファイルの部品（name の def か、parts 全体）と、その中から呼ぶ defs・材質を写す。
func (im *importer) copyFrom(ck Checked, rel, dir, key, name string, hasName bool, at string) bool {
	defs, _ := ck.Doc["defs"].(map[string]any)
	var body any
	if hasName {
		d, ok := defs[name]
		if !ok {
			im.errors = append(im.errors, Issue{at, fmt.Sprintf("'%s' の defs に '%s' が無い%s", rel, name, suggest.Hint(name, sortedKeys(defs)))})
			return false
		}
		body = deepCopy(d)
	} else {
		parts, _ := ck.Doc["parts"].([]any)
		body = map[string]any{"type": "group", "children": deepCopy(parts)}
	}
	im.defs[key] = nil
	for _, k := range sortedKeys(defs) {
		if _, done := im.defs[rel+"#"+k]; !done {
			im.defs[rel+"#"+k] = im.rewrite(deepCopy(defs[k]), dir, rel, at)
		}
	}
	im.defs[key] = im.rewrite(body, dir, rel, at)
	im.copyMaterials(ck, rel)
	return true
}

// copyMaterials は呼ばれたファイルの材質を足す。呼んだ側に同じ名前があれば呼んだ側が勝つ。
func (im *importer) copyMaterials(ck Checked, rel string) {
	mats, _ := ck.Doc["materials"].(map[string]any)
	var differ []string
	for _, k := range sortedKeys(mats) {
		mine, has := im.mats[k]
		if !has {
			im.mats[k] = deepCopy(mats[k])
			continue
		}
		if fmt.Sprint(mine) != fmt.Sprint(mats[k]) {
			differ = append(differ, k)
		}
	}
	sort.Strings(differ)
	if len(differ) > 0 {
		im.warnings = append(im.warnings, Issue{rel, "材質 " + strings.Join(differ, ", ") + " は呼んだ側の物で塗る（呼ばれたファイルの値と違う）"})
	}
}

// checkOne は 1 つのファイルを読んで schema で検査する（use はまだ写さない）。
func checkOne(path string) (Checked, error) {
	raw, err := os.ReadFile(path)
	if err != nil {
		return Checked{}, err
	}
	return checkBytes(raw)
}
