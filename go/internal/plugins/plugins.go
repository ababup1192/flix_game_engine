// Package plugins は plugins/*/plugin.json（Plugin の宣言の 1 つの元）を読み、scopes の検査へつなぎ、
// copy 種類の Plugin をゲームへ写し、engine 種類の Plugin を project.json に宣言する（add.go）。
package plugins

import (
	"bytes"
	"encoding/json"
	"fmt"
	"io/fs"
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
	Brief    string   `json:"brief,omitempty"`
	Shared   []string `json:"shared,omitempty"`
	Name     string   `json:"name"`
	Summary  string   `json:"summary"`
	Code     string   `json:"code"`
	Uses     []string `json:"uses"`
	Requires []string `json:"requires"`
	Engine   string   `json:"engine"`
	// Usage は呼び方の 1 行の例（任意）。plugin add の出力の「次」に出す。
	Usage string `json:"usage"`
	// Root は plugin.json を置いたフォルダ（Check が中の置き方を見る）。
	Root string `json:"-"`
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
		d.Root = filepath.Dir(f)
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
		if d.Root != "" {
			out = append(out, checkLayout(d)...)
		}
		if strings.TrimSpace(d.Summary) == "" {
			out = append(out, fmt.Sprintf("プラグイン %s の summary が空です", d.Name))
		}
	}
	return append(out, cp.CheckPlugins()...)
}

// checkLayout は Plugin のフォルダの置き方を見る（直下の README.md を許可。その他の .flix 以外・隠しファイル・src/ 直下の Plugin.flix 以外は止める）。
// WhyNot: .DS_Store は止めない — mac が plugins/ に勝手に落とす物で、人が直せる物ではないため。
func checkLayout(d Decl) []string {
	var out []string
	_ = filepath.WalkDir(d.Root, func(path string, e fs.DirEntry, err error) error {
		if err != nil || e.IsDir() || e.Name() == ".DS_Store" {
			return nil
		}
		rel, _ := filepath.Rel(d.Root, path)
		rel = filepath.ToSlash(rel)
		switch {
		case rel == "plugin.json", rel == "README.md":
		case rel == "example.flix":
			if _, err := exampleFile(d); err != nil {
				out = append(out, err.Error())
			}
		case strings.HasPrefix(e.Name(), "."):
			out = append(out, fmt.Sprintf("プラグイン %s に隠しファイル %s があります", d.Name, rel))
		case !strings.HasSuffix(rel, ".flix"):
			out = append(out, fmt.Sprintf("プラグイン %s に .flix 以外のファイル %s があります（写すのは .flix だけ）", d.Name, rel))
		case strings.HasPrefix(rel, "src/") && !strings.Contains(strings.TrimPrefix(rel, "src/"), "/") && rel != "src/Plugin.flix":
			out = append(out, fmt.Sprintf("プラグイン %s の %s は src/ 直下に置けません（src/Plugin/ の下へ）", d.Name, rel))
		}
		return nil
	})
	return out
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

// CheckCopies は bench/*/ に写した Plugin のファイルが plugins/ の元とバイトで同じかを見る（違う所を返す）。
// WhyNot: 写していないファイルは止めない — bench の見本は使う Plugin だけを写すため。
func CheckCopies(engine string, decls []Decl) []string {
	games, _ := filepath.Glob(filepath.Join(engine, "bench", "*", "flix.toml"))
	sort.Strings(games)
	var out []string
	for _, d := range decls {
		if d.Code != CodeCopy {
			continue
		}
		files, err := collect(engine, d)
		if err != nil {
			out = append(out, fmt.Sprintf("プラグイン %s を読めません: %v", d.Name, err))
			continue
		}
		for _, toml := range games {
			game := filepath.Dir(toml)
			for _, f := range files {
				cur, err := os.ReadFile(filepath.Join(game, filepath.FromSlash(f.rel)))
				if err != nil {
					continue
				}
				if !bytes.Equal(lf(cur), lf(f.data)) {
					out = append(out, fmt.Sprintf("bench/%s/%s が plugins/%s の元と違います（元を直して bin/fge plugin add %s --force で写し直す）", filepath.Base(game), f.rel, d.Dir, d.Name))
				}
			}
		}
	}
	return out
}

// Categories は旧 CLI が未知の plugin.json の欄を拒むため、別ファイルから読む。
// 分類を持たない旧エンジンも一覧と検査を使える。
func Categories(engine string, decls []Decl) (map[string]string, error) {
	path := filepath.Join(engine, "plugins", "categories.json")
	b, err := os.ReadFile(path)
	if os.IsNotExist(err) {
		return nil, nil
	}
	if err != nil {
		return nil, err
	}
	var categories map[string]string
	if err := json.Unmarshal(b, &categories); err != nil {
		return nil, fmt.Errorf("%s: %w", path, err)
	}
	for _, d := range decls {
		switch categories[d.Name] {
		case "Core", "Feature", "Kit":
		default:
			return nil, fmt.Errorf("%s: %s の分類には Core、Feature、Kit のいずれかを指定してください", path, d.Name)
		}
	}
	for name := range categories {
		if _, ok := Find(decls, name); !ok {
			return nil, fmt.Errorf("%s: 未登録のプラグイン %s", path, name)
		}
	}
	return categories, nil
}
