// Package plugins は plugins/*/plugin.json（Plugin の宣言の 1 つの元）を読み、scopes の検査へつなぎ、
// engine 種類の Plugin をゲームの project.json に宣言する。
package plugins

import (
	"bytes"
	"encoding/json"
	"fmt"
	"os"
	"path/filepath"
	"sort"
	"strings"

	"github.com/ababup1192/flix_game_engine/go/internal/scopes"
)

// 種類（code の値）。
const (
	CodeEngine = "engine"
	CodeCopy   = "copy"
)

// Decl は plugin.json の 1 件。scopes が読むのは name・uses・requires だけで、残りはここだけが持つ。
type Decl struct {
	Name     string   `json:"name"`
	Summary  string   `json:"summary"`
	Code     string   `json:"code"`
	Uses     []string `json:"uses"`
	Requires []string `json:"requires"`
	Engine   string   `json:"engine"`
	// Dir は plugin.json を置いたフォルダ名（name と同じでなければ止める）。
	Dir string `json:"-"`
}

// Load は engine の根の plugins/*/plugin.json を名前順に全部読む。plugins/ が無ければ空。
func Load(engine string) ([]Decl, error) {
	files, err := filepath.Glob(filepath.Join(engine, "plugins", "*", "plugin.json"))
	if err != nil {
		return nil, err
	}
	sort.Strings(files)
	var out []Decl
	for _, f := range files {
		b, err := os.ReadFile(f)
		if err != nil {
			return nil, err
		}
		var d Decl
		dec := json.NewDecoder(bytes.NewReader(b))
		dec.DisallowUnknownFields()
		if err := dec.Decode(&d); err != nil {
			return nil, fmt.Errorf("%s: %v", f, err)
		}
		d.Dir = filepath.Base(filepath.Dir(f))
		out = append(out, d)
	}
	return out, nil
}

// Check は宣言を検査して直す所を返す（無ければ空）。
// scopes の PluginDecl へ name・uses・requires だけを詰めて CheckPlugins に渡し、loader だけが持つ欄（code・フォルダ名・summary）をここで見る。
// scopes.json の plugins 配列は読まない（plugin.json が 1 つの元）。
func Check(m *scopes.Manifest, decls []Decl) []string {
	var out []string
	cp := *m
	cp.Plugins = nil
	for _, d := range decls {
		cp.Plugins = append(cp.Plugins, scopes.PluginDecl{Name: d.Name, Uses: d.Uses, Requires: d.Requires})
		if d.Name == "" {
			out = append(out, fmt.Sprintf("plugins/%s/plugin.json の name が空です", d.Dir))
		} else if d.Name != d.Dir {
			out = append(out, fmt.Sprintf("plugins/%s/plugin.json の name %q がフォルダ名と違います", d.Dir, d.Name))
		}
		if d.Code != CodeEngine && d.Code != CodeCopy {
			out = append(out, fmt.Sprintf("プラグイン %s の code %q は %s か %s にしてください", d.Name, d.Code, CodeEngine, CodeCopy))
		}
		if strings.TrimSpace(d.Summary) == "" {
			out = append(out, fmt.Sprintf("プラグイン %s の summary が空です", d.Name))
		}
	}
	return append(out, cp.CheckPlugins()...)
}

// Find は名前の宣言を返す。
func Find(decls []Decl, name string) (Decl, bool) {
	for _, d := range decls {
		if d.Name == name {
			return d, true
		}
	}
	return Decl{}, false
}

// AddEngine は engine 種類の Plugin name をゲームの project.json の plugins へ宣言し、requires の親も足す。
// src は写さない（engine の fpkg に入っている）。足した名前（宣言済みは除く）を返す。
func AddEngine(decls []Decl, game, name string) ([]string, error) {
	d, ok := Find(decls, name)
	if !ok {
		return nil, fmt.Errorf("Plugin %s は plugins/ にありません（一覧は bin/fge plugin list）", name)
	}
	if d.Code != CodeEngine {
		return nil, fmt.Errorf("Plugin %s は %s の種類で、copy の add はまだ無い（T2b）。今は plugins/%s/ を手で写す", name, d.Code, name)
	}
	var want []string
	seen := map[string]bool{}
	var walk func(n string) error
	walk = func(n string) error {
		if seen[n] {
			return nil
		}
		seen[n] = true
		p, ok := Find(decls, n)
		if !ok {
			return fmt.Errorf("Plugin %s の requires %s は plugins/ にありません", name, n)
		}
		for _, r := range p.Requires {
			if err := walk(r); err != nil {
				return err
			}
		}
		want = append(want, n)
		return nil
	}
	if err := walk(name); err != nil {
		return nil, err
	}
	path := filepath.Join(game, "project.json")
	b, err := os.ReadFile(path)
	if err != nil {
		return nil, fmt.Errorf("ゲームの project.json が読めません: %v", err)
	}
	added, nb, err := withPlugins(b, want)
	if err != nil {
		return nil, fmt.Errorf("%s: %v", path, err)
	}
	if len(added) == 0 {
		return nil, nil
	}
	if err := os.WriteFile(path, nb, 0o644); err != nil {
		return nil, err
	}
	return added, nil
}
