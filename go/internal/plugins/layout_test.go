package plugins

// 何を守るか: Plugin のフォルダの置き方（直下の README.md と .DS_Store を許す）と usage 欄、本物の plugins/ が空のゲームへ足せること。

import (
	"os"
	"path/filepath"
	"strings"
	"testing"
)

func TestCheck_LayoutIgnoresDSStoreButStopsOthers(t *testing.T) {
	root := t.TempDir()
	write(t, filepath.Join(root, "plugins", "a", "plugin.json"), pluginJSON("a", "copy", `"core"`, ""))
	write(t, filepath.Join(root, "plugins", "a", "src", "Plugin.flix"), "pub mod Plugin {}\n")
	write(t, filepath.Join(root, "plugins", "a", ".DS_Store"), "x")
	decls, err := Load(root)
	if err != nil {
		t.Fatal(err)
	}
	if p := Check(manifest(), decls); len(p) != 0 {
		t.Fatalf(".DS_Store は赤にしない: %v", p)
	}
	write(t, filepath.Join(root, "plugins", "a", ".secret"), "x")
	write(t, filepath.Join(root, "plugins", "a", "notes.txt"), "x")
	write(t, filepath.Join(root, "plugins", "a", "src", "Other.flix"), "x")
	got := strings.Join(Check(manifest(), decls), "\n")
	for _, w := range []string{".secret", "notes.txt", "src/Other.flix"} {
		if !strings.Contains(got, w) {
			t.Errorf("%s を止める: %s", w, got)
		}
	}
}

func TestPluginJsonUsage(t *testing.T) {
	root := t.TempDir()
	write(t, filepath.Join(root, "plugins", "a", "plugin.json"),
		`{"name":"a","summary":"s","code":"copy","uses":["core"],"requires":[],"engine":"","usage":"Plugin.A.f(x)"}`)
	write(t, filepath.Join(root, "plugins", "b", "plugin.json"), pluginJSON("b", "copy", `"core"`, ""))
	decls, err := Load(root)
	if err != nil || decls[0].Usage != "Plugin.A.f(x)" || decls[1].Usage != "" {
		t.Fatalf("usage が読める: %v %v", decls, err)
	}
	if p := Check(manifest(), decls); len(p) != 0 {
		t.Errorf("usage が空でも通る: %v", p)
	}
}

// 本物の plugins/* の copy 種類を空のゲームの形へ足し、requires の親を含めた元と同じ数のファイルが写る（型検査は段 4）。
func TestRealPluginsCopyIntoFreshGame(t *testing.T) {
	root := filepath.Join("..", "..", "..")
	decls, err := Load(root)
	if err != nil {
		t.Fatal(err)
	}
	n := 0
	for _, d := range decls {
		if d.Code != CodeCopy {
			continue
		}
		n++
		game := newGame(t)
		res, err := Add(decls, root, game, d.Name, false)
		if err != nil {
			t.Fatalf("%s: %v", d.Name, err)
		}
		chain, _ := chainOf(decls, d.Name)
		rels := map[string]bool{}
		for _, c := range chain {
			if c.Code == CodeCopy {
				fs, _ := collect(root, c)
				for _, f := range fs {
					rels[f.rel] = true
				}
			}
		}
		files := len(rels)
		if len(res.Written) != files || res.Mod == "" || strings.TrimSpace(d.Usage) == "" {
			t.Errorf("%s: 写した %d 件・元 %d 件・Mod %q・usage %q", d.Name, len(res.Written), files, res.Mod, d.Usage)
		}
	}
	if n < 4 {
		t.Errorf("copy 4 本: %d", n)
	}
}

func TestCatalogExamples(t *testing.T) {
	root := filepath.Join("..", "..", "..")
	decls, err := Load(root)
	if err != nil {
		t.Fatal(err)
	}
	categories, err := Categories(root, decls)
	if err != nil || len(categories) == 0 {
		t.Fatalf("分類: %v", err)
	}
	combined := newGame(t)
	for _, d := range decls {
		if d.Code != CodeCopy {
			continue
		}
		t.Run(d.Name, func(t *testing.T) {
			docs, err := os.ReadFile(filepath.Join(d.Root, "README.md"))
			if err != nil || !strings.Contains(string(docs), "plugin add "+d.Name+" --example") {
				t.Fatalf("README に導入例が必要です: %v", err)
			}
			tests, err := filepath.Glob(filepath.Join(d.Root, "test", "*.flix"))
			if err != nil || len(tests) == 0 {
				t.Fatalf("テストが必要です: %v", err)
			}
			for _, game := range []string{newGame(t), combined} {
				res, err := AddWithExample(decls, root, game, d.Name, false)
				if err != nil {
					t.Fatal(err)
				}
				if res.ExampleUsage == "" {
					t.Error("接続方法が空です")
				}
				again, err := AddWithExample(decls, root, game, d.Name, false)
				if err != nil {
					t.Fatal(err)
				}
				if len(again.Written) != 0 {
					t.Errorf("再導入で書き換えたファイル %v", again.Written)
				}
			}
		})
	}
}

func TestCategoriesAcceptLegacyButRejectInvalidCatalog(t *testing.T) {
	root := t.TempDir()
	decls := []Decl{{Name: "a"}}
	if _, err := Categories(root, decls); err != nil {
		t.Fatal(err)
	}
	for _, raw := range []string{`{}`, `{"a":"other"}`, `{"a":"Core","b":"Kit"}`} {
		write(t, filepath.Join(root, "plugins", "categories.json"), raw)
		if _, err := Categories(root, decls); err == nil {
			t.Errorf("分類の誤りを見落としました %s", raw)
		}
	}
}
