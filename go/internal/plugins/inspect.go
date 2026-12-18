package plugins

import (
	"bufio"
	"fmt"
	"os"
	"path/filepath"
	"strings"

	"github.com/ababup1192/flix_game_engine/go/internal/flixdecl"
)

// API reads public declarations directly from the distributable copy.
func API(engine string, d Decl, filter string) (string, error) {
	files, e := collect(engine, d)
	if e != nil {
		return "", e
	}
	var b strings.Builder
	for _, f := range files {
		if !strings.HasPrefix(f.rel, "src/Plugin/") {
			continue
		}
		for _, m := range flixdecl.ScanTextWith(string(f.data), flixdecl.ScanOptions{NestedMods: true, Types: true}) {
			header := true
			for _, item := range m.Decls {
				if item.Private || !strings.Contains(strings.ToLower(item.Text), strings.ToLower(filter)) {
					continue
				}
				if header {
					fmt.Fprintln(&b, m.Mod)
					header = false
				}
				fmt.Fprintln(&b, " ", item.Text)
			}
		}
	}
	if b.Len() == 0 {
		return "", fmt.Errorf("%s の公開宣言に該当なし", d.Name)
	}
	return b.String(), nil
}

func HasInstalled(game string) (bool, error) { names, e := installed(game); return len(names) > 0, e }

// Audit counts distinct resolved references from game code, not runtime calls.
func Audit(game, engine string, ds []Decl, record bool) (string, error) {
	current, e := installed(game)
	if e != nil {
		return "", e
	}
	used := map[string]map[string]bool{}
	owner := map[string]string{}
	for _, name := range current {
		d, ok := Find(ds, name)
		if !ok {
			return "", fmt.Errorf("未知のプラグイン %s", name)
		}
		files, e := collect(engine, d)
		if e != nil {
			return "", e
		}
		used[name] = map[string]bool{}
		for _, f := range files {
			if strings.HasPrefix(f.rel, "src/Plugin/") {
				for _, mod := range f.mods {
					owner[mod] = name
				}
			}
		}
	}
	if len(current) > 0 {
		f, e := os.Open(filepath.Join(game, "build/refactor/spans-resolved.refs.tsv"))
		if e != nil {
			return "", e
		}
		defer f.Close()
		s := bufio.NewScanner(f)
		for s.Scan() {
			a := strings.Split(s.Text(), "\t")
			if len(a) < 5 || !strings.HasPrefix(a[1], "src/") || strings.HasPrefix(a[1], "src/Plugin/") || a[1] == "src/Plugin.flix" {
				continue
			}
			for mod := a[4]; strings.Contains(mod, "."); {
				mod = mod[:strings.LastIndex(mod, ".")]
				if name, ok := owner[mod]; ok {
					used[name][a[4]] = true
					break
				}
			}
		}
		if e = s.Err(); e != nil {
			return "", e
		}
	}
	var b strings.Builder
	if len(current) == 0 {
		b.WriteString("導入なし\n")
	}
	for _, name := range current {
		if len(used[name]) == 0 {
			fmt.Fprintln(&b, name, "直接参照なし（間接利用・依存も確認）")
		} else {
			fmt.Fprintln(&b, name, "参照シンボル", len(used[name]))
		}
	}
	var p decision
	if e := readJSON(filepath.Join(game, planFile), &p); e != nil && !os.IsNotExist(e) {
		return "", e
	}
	for name := range p.Roles {
		if name != "none" && used[name] == nil {
			fmt.Fprintln(&b, name, "計画のみ・未導入")
		}
	}
	if record {
		references := map[string]int{}
		for n, symbols := range used {
			references[n] = len(symbols)
		}
		report := struct {
			Catalog    string
			Roles      map[string]string
			References map[string]int
		}{CatalogID(ds), p.Roles, references}
		if e := writeJSON(filepath.Join(game, "plugin-audit.json"), report); e != nil {
			return "", e
		}
		fmt.Fprintln(&b, "plugin-audit.json に記録")
	}
	return b.String(), nil
}
