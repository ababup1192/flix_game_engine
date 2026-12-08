package plugins

// 何を守るか: plugin.json が 1 つの元として読まれ、scopes の検査（知らない scope・循環・知らない requires）に載ること。
// engine 種類だけが project.json の plugins へ宣言され、他の欄の字は 1 字も変わらないこと。

import (
	"os"
	"path/filepath"
	"strings"
	"testing"

	"github.com/ababup1192/flix_game_engine/go/internal/scopes"
)

func manifest() *scopes.Manifest {
	return &scopes.Manifest{Scopes: []string{"core", "3d", "2d-pixel", "web", "tools"}}
}

func write(t *testing.T, path, body string) {
	t.Helper()
	if err := os.MkdirAll(filepath.Dir(path), 0o755); err != nil {
		t.Fatal(err)
	}
	if err := os.WriteFile(path, []byte(body), 0o644); err != nil {
		t.Fatal(err)
	}
}

func pluginJSON(name, code, uses, requires string) string {
	return `{"name":"` + name + `","summary":"s","code":"` + code + `","uses":[` + uses + `],"requires":[` + requires + `],"engine":""}`
}

func TestCheck_SyntheticDecls(t *testing.T) {
	ok := []Decl{
		{Name: "talk", Dir: "talk", Summary: "s", Code: "engine", Uses: []string{"core"}},
		{Name: "novel", Dir: "novel", Summary: "s", Code: "copy", Uses: []string{"2d-pixel", "web"}, Requires: []string{"talk"}},
	}
	if p := Check(manifest(), ok); len(p) != 0 {
		t.Fatalf("正しい宣言が止まった: %v", p)
	}
	tests := []struct {
		name  string
		decls []Decl
		want  string
	}{
		{"知らない scope", []Decl{{Name: "a", Dir: "a", Summary: "s", Code: "copy", Uses: []string{"zzz"}}}, "知らない scope"},
		{"循環", []Decl{
			{Name: "a", Dir: "a", Summary: "s", Code: "copy", Requires: []string{"b"}},
			{Name: "b", Dir: "b", Summary: "s", Code: "copy", Requires: []string{"a"}},
		}, "循環"},
		{"知らない requires", []Decl{{Name: "a", Dir: "a", Summary: "s", Code: "copy", Requires: []string{"ghost"}}}, "宣言の無い"},
		{"code が違う", []Decl{{Name: "a", Dir: "a", Summary: "s", Code: "fpkg"}}, "code"},
		{"フォルダ名と違う", []Decl{{Name: "a", Dir: "b", Summary: "s", Code: "copy"}}, "フォルダ名"},
		{"summary が空", []Decl{{Name: "a", Dir: "a", Code: "copy"}}, "summary"},
	}
	for _, tc := range tests {
		got := strings.Join(Check(manifest(), tc.decls), "\n")
		if !strings.Contains(got, tc.want) {
			t.Errorf("%s: %q に %q が無い", tc.name, got, tc.want)
		}
	}
}

func TestCheck_IgnoresScopesJSONPlugins(t *testing.T) {
	m := manifest()
	m.Plugins = []scopes.PluginDecl{{Name: "ghost", Requires: []string{"nowhere"}}}
	if p := Check(m, nil); len(p) != 0 {
		t.Errorf("scopes.json の plugins 配列は読まない: %v", p)
	}
}

func TestLoad_ReadsEveryPluginJSON(t *testing.T) {
	root := t.TempDir()
	write(t, filepath.Join(root, "plugins", "b", "plugin.json"), pluginJSON("b", "copy", `"core"`, ""))
	write(t, filepath.Join(root, "plugins", "a", "plugin.json"), pluginJSON("a", "engine", "", `"b"`))
	got, err := Load(root)
	if err != nil || len(got) != 2 || got[0].Name != "a" || got[1].Name != "b" || got[0].Dir != "a" {
		t.Fatalf("名前順に 2 件: %v %v", got, err)
	}
}

func TestLoad_RejectsUnknownField(t *testing.T) {
	root := t.TempDir()
	write(t, filepath.Join(root, "plugins", "a", "plugin.json"), `{"name":"a","files":[]}`)
	if _, err := Load(root); err == nil {
		t.Error("知らない欄は止める")
	}
}

func TestLoad_NoPluginsDirIsEmpty(t *testing.T) {
	if got, err := Load(t.TempDir()); err != nil || len(got) != 0 {
		t.Errorf("plugins/ が無ければ空: %v %v", got, err)
	}
}

// 今の plugins/ の 4 本が検査を通る（engine の根は go/internal/plugins から 3 つ上）。
func TestCheck_RealPlugins(t *testing.T) {
	root := filepath.Join("..", "..", "..")
	decls, err := Load(root)
	if err != nil {
		t.Fatal(err)
	}
	if len(decls) < 4 {
		t.Fatalf("サンプル 4 本が読めない: %d", len(decls))
	}
	m, err := scopes.LoadEngine(root)
	if err != nil {
		t.Fatal(err)
	}
	if p := Check(m, decls); len(p) != 0 {
		t.Errorf("今の plugins/ が止まった: %v", p)
	}
}

func TestCheckCopiesFlagsABenchCopyThatDrifted(t *testing.T) {
	eng := t.TempDir()
	write(t, filepath.Join(eng, "plugins", "talk", "plugin.json"), `{"name":"talk","summary":"s","code":"copy","uses":["core"]}`)
	write(t, filepath.Join(eng, "plugins", "talk", "src", "Plugin", "Talk.flix"), "mod Plugin.Talk {}\n")
	write(t, filepath.Join(eng, "bench", "demo", "flix.toml"), "")
	write(t, filepath.Join(eng, "bench", "demo", "src", "Plugin", "Talk.flix"), "mod Plugin.Talk { }\n")
	decls, err := Load(eng)
	if err != nil {
		t.Fatal(err)
	}
	if got := CheckCopies(eng, decls); len(got) != 1 {
		t.Fatalf("want 1 problem, got %v", got)
	}
}

func TestCheckCopiesPassesWhenTheCopyMatchesOrIsAbsent(t *testing.T) {
	eng := t.TempDir()
	write(t, filepath.Join(eng, "plugins", "talk", "plugin.json"), `{"name":"talk","summary":"s","code":"copy","uses":["core"]}`)
	write(t, filepath.Join(eng, "plugins", "talk", "src", "Plugin", "Talk.flix"), "mod Plugin.Talk {}\n")
	write(t, filepath.Join(eng, "bench", "same", "flix.toml"), "")
	write(t, filepath.Join(eng, "bench", "same", "src", "Plugin", "Talk.flix"), "mod Plugin.Talk {}\r\n")
	write(t, filepath.Join(eng, "bench", "none", "flix.toml"), "")
	decls, err := Load(eng)
	if err != nil {
		t.Fatal(err)
	}
	if got := CheckCopies(eng, decls); len(got) != 0 {
		t.Fatalf("want no problem, got %v", got)
	}
}
