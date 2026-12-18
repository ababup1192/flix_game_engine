package plugins

import (
	"bytes"
	"errors"
	"fmt"
	"io/fs"
	"os"
	"path/filepath"
	"regexp"
	"sort"
	"strings"
)

// ErrNotGame はゲームのフォルダ（project.json・src/・flix.toml）で流していない時の止め。
var ErrNotGame = errors.New("ゲームのフォルダで流してください（project.json・src/・flix.toml が要ります）")

// Result は Add が何をしたか。
type Result struct {
	ExampleUsage      string
	Asked             Decl
	Written           []string // 新しく書いた写し（ゲームの根からの / 区切り）
	Replaced          []string // --force で元へ戻した写し
	PluginFlixDiffers bool     // src/Plugin.flix が先に在って元と違った（触っていない）
	Declared          []string // project.json の plugins へ足した名前
	Copied            []string // 写した（書いた）copy 種類の Plugin
	CopyChain         []string // 連鎖の中の copy 種類
	EngineChain       []string // 連鎖の中の engine 種類（宣言だけ）
	Mod               string   // 頼んだ Plugin の主な Mod 名（src/Plugin/<Mod>.flix）
}

type srcFile struct {
	plugin string
	rel    string // plugins/<名前>/ からの / 区切り。ゲームの根からの先と同じ
	data   []byte
	mods   []string
}

type plan struct {
	f       srcFile
	exists  bool
	same    bool
	skipped bool
}

const pluginFlix = "src/Plugin.flix"

var modLine = regexp.MustCompile(`(?m)^(?:pub\s+)?mod\s+([A-Za-z_][\w.]*)`)

// Add は Plugin name を足す。copy 種類は src/Plugin/・test/ へ写し、engine 種類は宣言だけで、requires の親も同じ 1 本の連鎖で足す。
// 先に全部の写し先・二重 mod・project.json を調べ、止める物が 1 つでもあれば何も書かない。
// force は「元と違う写し」を元へ戻すだけで、二重 mod・templates の下・壊れた project.json・ゲームの根でない所は越えない。
func Add(decls []Decl, engine, game, name string, force bool) (*Result, error) {
	return add(decls, engine, game, name, force, false)
}

// AddWithExample はゲームから呼ぶ編集用の例も一緒に検査してから書く。
func AddWithExample(decls []Decl, engine, game, name string, force bool) (*Result, error) {
	return add(decls, engine, game, name, force, true)
}

func add(decls []Decl, engine, game, name string, force, example bool) (*Result, error) {
	asked, ok := Find(decls, name)
	if !ok {
		return nil, fmt.Errorf("Plugin %s は plugins/ にありません（一覧は bin/fge plugin list）", name)
	}
	if e := VerifySelection(game, engine, name); e != nil {
		return nil, e
	}
	chain, err := chainOf(decls, name)
	if err != nil {
		return nil, err
	}
	if err := checkGameRoot(game); err != nil {
		return nil, err
	}
	if underTemplates(engine, game) {
		return nil, fmt.Errorf("engine の templates の下のゲームへは足せません（テンプレへ写すと全ゲームへ配られます）。ゲームのフォルダで流してください")
	}

	res := &Result{Asked: asked}
	var files []srcFile
	var want []string
	seen := map[string]bool{}
	for _, d := range chain {
		want = append(want, d.Name)
		if d.Code != CodeCopy {
			res.EngineChain = append(res.EngineChain, d.Name)
			continue
		}
		res.CopyChain = append(res.CopyChain, d.Name)
		got, err := collect(engine, d)
		if err != nil {
			return nil, err
		}
		for _, f := range got {
			if !seen[f.rel] {
				seen[f.rel] = true
				files = append(files, f)
			}
		}
	}

	if example {
		sample, err := exampleFile(asked)
		if err != nil {
			return nil, err
		}
		if seen[sample.rel] {
			return nil, fmt.Errorf("例の置き場が Plugin と重複しています: %s", sample.rel)
		}
		dst := filepath.Join(game, filepath.FromSlash(sample.rel))
		if info, err := os.Lstat(dst); err == nil && !info.Mode().IsRegular() {
			return nil, fmt.Errorf("%s は通常のファイルではありません（何も書いていません）", sample.rel)
		} else if err != nil && !errors.Is(err, fs.ErrNotExist) {
			return nil, err
		}
		files = append(files, sample)
		for _, line := range strings.Split(string(sample.data), "\n") {
			if !strings.HasPrefix(line, "// ") {
				break
			}
			res.ExampleUsage += strings.TrimSpace(line[3:]) + "\n"
		}
	}
	plans, differ, err := planFiles(game, files, res)
	if err != nil {
		return nil, err
	}
	if example {
		// WhyNot: ゲーム側で形や動きを編集した後は --force でも差し戻さない。
		last := plans[len(plans)-1]
		if last.exists && !last.same {
			return nil, fmt.Errorf("%s は編集済みです。残して --example なしで追加してください（何も書いていません）", last.f.rel)
		}
	}
	if err := checkDuplicateMods(game, files, plans); err != nil {
		return nil, err
	}

	pj := filepath.Join(game, "project.json")
	b, err := os.ReadFile(pj)
	if err != nil {
		return nil, fmt.Errorf("ゲームの project.json が読めません: %v", err)
	}
	added, nb, err := withPlugins(b, want)
	if err != nil {
		return nil, fmt.Errorf("%s: %v（何も書いていません）", pj, err)
	}

	if len(differ) > 0 && !force {
		var lines []string
		for _, f := range differ {
			lines = append(lines, fmt.Sprintf("%s（差は diff %s %s）", f.rel,
				filepath.ToSlash(filepath.Join(engine, "plugins", f.plugin, filepath.FromSlash(f.rel))), f.rel))
		}
		return nil, fmt.Errorf("写し先が engine の物と違うため止めました（何も書いていません）:\n  %s\n残すなら何もしない・元へ戻すなら --force（差のあるファイルだけ上書きします）", strings.Join(lines, "\n  "))
	}

	copied := map[string]bool{}
	for _, p := range plans {
		if p.skipped || p.same {
			continue
		}
		dst := filepath.Join(game, filepath.FromSlash(p.f.rel))
		if err := os.MkdirAll(filepath.Dir(dst), 0o755); err != nil {
			return nil, err
		}
		if err := os.WriteFile(dst, p.f.data, 0o644); err != nil {
			return nil, err
		}
		if p.exists {
			res.Replaced = append(res.Replaced, p.f.rel)
		} else {
			res.Written = append(res.Written, p.f.rel)
		}
		copied[p.f.plugin] = true
	}
	for _, n := range res.CopyChain {
		if copied[n] {
			res.Copied = append(res.Copied, n)
		}
	}
	if len(added) > 0 {
		if err := os.WriteFile(pj, nb, 0o644); err != nil {
			return nil, err
		}
		res.Declared = added
	}
	res.Mod = mainMod(files, asked.Name)
	return res, nil
}

// planFiles は写し先の今の状態（無い・一致・違う）を調べる。src/Plugin.flix は在れば触らない（親 mod は共有）。
func planFiles(game string, files []srcFile, res *Result) ([]plan, []srcFile, error) {
	var plans []plan
	var differ []srcFile
	for _, f := range files {
		p := plan{f: f}
		cur, err := os.ReadFile(filepath.Join(game, filepath.FromSlash(f.rel)))
		if err == nil {
			p.exists = true
			p.same = bytes.Equal(lf(cur), lf(f.data))
		} else if !errors.Is(err, fs.ErrNotExist) {
			return nil, nil, fmt.Errorf("%s が読めません: %v", f.rel, err)
		}
		if f.rel == pluginFlix && p.exists {
			p.skipped = true
			res.PluginFlixDiffers = !p.same
		} else if p.exists && !p.same {
			differ = append(differ, f)
		}
		plans = append(plans, p)
	}
	return plans, differ, nil
}

// checkDuplicateMods は、書く写しが宣言する mod をゲームの別ファイルが先に宣言していたら止める（--force でも越えない）。
func checkDuplicateMods(game string, files []srcFile, plans []plan) error {
	dests := map[string]bool{}
	for _, f := range files {
		dests[f.rel] = true
	}
	owners, err := gameMods(game, dests)
	if err != nil {
		return err
	}
	var dups []string
	for _, p := range plans {
		if p.skipped || p.same {
			continue
		}
		for _, m := range p.f.mods {
			if other, ok := owners[m]; ok {
				dups = append(dups, fmt.Sprintf("%s の mod %s は %s が先に宣言しています", p.f.rel, m, other))
			}
		}
	}
	if len(dups) > 0 {
		return fmt.Errorf("mod が二重になるため止めました（何も書いていません。--force でも越えません）:\n  %s\nゲームの mod が Plugin.<Mod> を名乗っていないか確かめてください", strings.Join(dups, "\n  "))
	}
	return nil
}

// chainOf は requires を深さ優先（親が先）で並べる。エラーは requires の持ち主の名前で出す。
func chainOf(decls []Decl, name string) ([]Decl, error) {
	var out []Decl
	seen := map[string]bool{}
	var walk func(n, owner string) error
	walk = func(n, owner string) error {
		if seen[n] {
			return nil
		}
		seen[n] = true
		p, ok := Find(decls, n)
		if !ok {
			return fmt.Errorf("Plugin %s の requires %s は plugins/ にありません", owner, n)
		}
		for _, r := range p.Requires {
			if err := walk(r, p.Name); err != nil {
				return err
			}
		}
		out = append(out, p)
		return nil
	}
	if err := walk(name, name); err != nil {
		return nil, err
	}
	return out, nil
}

func checkGameRoot(game string) error {
	for _, n := range []string{"project.json", "flix.toml"} {
		if st, err := os.Stat(filepath.Join(game, n)); err != nil || st.IsDir() {
			return ErrNotGame
		}
	}
	if st, err := os.Stat(filepath.Join(game, "src")); err != nil || !st.IsDir() {
		return ErrNotGame
	}
	return nil
}

// underTemplates は game が engine の templates/ の下かを、文字列でなく相対パスで見る。
func underTemplates(engine, game string) bool {
	rel, err := filepath.Rel(realAbs(engine), realAbs(game))
	if err != nil {
		return false
	}
	rel = filepath.ToSlash(rel)
	return rel == "templates" || strings.HasPrefix(rel, "templates/")
}

func realAbs(p string) string {
	if a, err := filepath.Abs(p); err == nil {
		p = a
	}
	if r, err := filepath.EvalSymlinks(p); err == nil {
		return r
	}
	return p
}

// collect は Plugin の写す物（src/Plugin.flix・src/Plugin/**.flix・test/**.flix）を読む。他は黙って飛ばす。
func collect(engine string, d Decl) ([]srcFile, error) {
	root := filepath.Join(engine, "plugins", d.Dir)
	var out []srcFile
	err := filepath.WalkDir(root, func(path string, e fs.DirEntry, err error) error {
		if err != nil {
			return err
		}
		if e.IsDir() || !strings.HasSuffix(e.Name(), ".flix") {
			return nil
		}
		r, _ := filepath.Rel(root, path)
		rel := filepath.ToSlash(r)
		if rel != pluginFlix && !strings.HasPrefix(rel, "src/Plugin/") && !strings.HasPrefix(rel, "test/") {
			return nil
		}
		data, err := os.ReadFile(path)
		if err != nil {
			return err
		}
		out = append(out, srcFile{plugin: d.Name, rel: rel, data: data, mods: modsOf(data)})
		return nil
	})
	sort.Slice(out, func(i, j int) bool { return out[i].rel < out[j].rel })
	return out, err
}

func modsOf(data []byte) []string {
	var out []string
	for _, m := range modLine.FindAllSubmatch(data, -1) {
		out = append(out, string(m[1]))
	}
	return out
}

// gameMods はゲームの src/・test/ の .flix が宣言する mod を（写し先そのものを除いて）返す。
// WhyNot: .flix を grep ではなく go で読む — 写し先自身を数えないことと、test/ の mod も見ることを 1 か所で決めるため。
func gameMods(game string, skip map[string]bool) (map[string]string, error) {
	out := map[string]string{}
	for _, top := range []string{"src", "test"} {
		root := filepath.Join(game, top)
		if _, err := os.Stat(root); err != nil {
			continue
		}
		err := filepath.WalkDir(root, func(path string, e fs.DirEntry, err error) error {
			if err != nil || e.IsDir() || !strings.HasSuffix(e.Name(), ".flix") {
				return err
			}
			r, _ := filepath.Rel(game, path)
			rel := filepath.ToSlash(r)
			if skip[rel] {
				return nil
			}
			data, err := os.ReadFile(path)
			if err != nil {
				return err
			}
			for _, m := range modsOf(data) {
				if _, ok := out[m]; !ok {
					out[m] = rel
				}
			}
			return nil
		})
		if err != nil {
			return nil, err
		}
	}
	return out, nil
}

// lf は CRLF を LF にそろえる（比べる時だけ。書くのは元のバイト列のまま）。
func lf(b []byte) []byte { return bytes.ReplaceAll(b, []byte("\r\n"), []byte("\n")) }

// mainMod は頼んだ Plugin の src/Plugin/<Mod>.flix の Mod 名（直下の最初の 1 つ。無ければ空）。
func mainMod(files []srcFile, plugin string) string {
	for _, f := range files {
		if f.plugin != plugin || !strings.HasPrefix(f.rel, "src/Plugin/") {
			continue
		}
		rest := strings.TrimPrefix(f.rel, "src/Plugin/")
		if !strings.Contains(rest, "/") {
			return strings.TrimSuffix(rest, ".flix")
		}
	}
	return ""
}

// Lines は成功時の出力（1 行目が結果・残りが「次」。5 行まで）。
func (r *Result) Lines() []string {
	name := r.Asked.Name
	wrote := len(r.Written)+len(r.Replaced) > 0
	if len(r.CopyChain) == 0 {
		if len(r.Declared) == 0 {
			return []string{fmt.Sprintf("[plugin] %s は宣言済みです", name)}
		}
		return []string{fmt.Sprintf("[plugin] project.json の plugins へ宣言しました: %s（src は写しません。engine に入っています）", strings.Join(r.Declared, "・"))}
	}
	if !wrote {
		if len(r.Declared) == 0 {
			return []string{fmt.Sprintf("[plugin] %s は写し済み・元と同じです", name)}
		}
		return []string{fmt.Sprintf("[plugin] %s は写し済み（元と同じ）。project.json の plugins へ宣言しました", name)}
	}
	var parts []string
	all := append(append([]string{}, r.Written...), r.Replaced...)
	if len(r.CopyChain) == 1 && len(all) <= 3 {
		var ps []string
		for _, w := range r.Written {
			if w == pluginFlix {
				w += "（新規）"
			}
			ps = append(ps, w)
		}
		ps = append(ps, r.Replaced...)
		parts = append(parts, "写した "+strings.Join(ps, "・"))
	} else {
		parts = append(parts, fmt.Sprintf("写した %s（%d ファイル）", strings.Join(r.Copied, "・"), len(all)))
	}
	if len(r.Replaced) > 0 {
		parts = append(parts, fmt.Sprintf("元へ戻した %d ファイル", len(r.Replaced)))
	}
	if r.PluginFlixDiffers {
		parts = append(parts, "src/Plugin.flix は engine の物と違います（触りません）")
	}
	if len(r.EngineChain) > 0 {
		parts = append(parts, "engine 同梱で宣言だけ "+strings.Join(r.EngineChain, "・")+"（src は写しません）")
	}
	if len(r.Declared) > 0 {
		parts = append(parts, "project.json の plugins へ宣言: "+strings.Join(r.Declared, "・"))
	}
	out := []string{fmt.Sprintf("[plugin] %s を足しました: %s", name, strings.Join(parts, "／"))}
	n := 1
	next := func(s string) {
		out = append(out, fmt.Sprintf("次: %d %s", n, s))
		n++
	}
	next("bin/fge check → make test（写したテストは単体で緑になる形）")
	if u := strings.TrimSpace(r.Asked.Usage); u != "" {
		next("呼ぶ所に 1 行足す → " + u)
	}
	next("値（体力・無敵秒数など）は Doc から引数で渡す。Plugin へ直に書かない（/wire-doc）")
	if r.Mod != "" {
		next(fmt.Sprintf("型・引数は bin/fge api Plugin.%s・宣言の一覧は bin/fge refactor outline src/Plugin/%s.flix。写した物は直さない（直すなら先に engine の plugins/ を）", r.Mod, r.Mod))
	}
	return out
}

// ExampleName はゲーム側で編集するファイルの名前。例のない Plugin なら空。
func ExampleName(d Decl) string {
	if d.Code != CodeCopy || d.Root == "" {
		return ""
	}
	info, err := os.Lstat(filepath.Join(d.Root, "example.flix"))
	if err != nil || !info.Mode().IsRegular() {
		return ""
	}
	parts := strings.Split(d.Name, "-")
	for i, part := range parts {
		if part == "" || strings.ContainsAny(part, "/\\.") {
			return ""
		}
		parts[i] = strings.ToUpper(part[:1]) + part[1:]
	}
	return strings.Join(parts, "") + "Example"
}

func exampleFile(d Decl) (srcFile, error) {
	mod := ExampleName(d)
	if mod == "" {
		return srcFile{}, fmt.Errorf("%s に例はありません。bin/fge plugin add %s で追加できます", d.Name, d.Name)
	}
	data, err := os.ReadFile(filepath.Join(d.Root, "example.flix"))
	if err != nil {
		return srcFile{}, err
	}
	names := modsOf(data)
	if len(names) != 1 || names[0] != mod {
		return srcFile{}, fmt.Errorf("%s/example.flix は mod %s を1つ宣言してください", d.Name, mod)
	}
	return srcFile{plugin: d.Name, rel: "src/" + mod + ".flix", data: data, mods: names}, nil
}
