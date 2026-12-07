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

const gameJSON = `{
  "version": 1,
  "agentDocs": { "topics": ["all"] },
  "title": "My Game",
  "// glyphs": "コメント欄",
  "tasks": {
    "a": {"entry": "X.y"}
  }
}
`

func addFixture(t *testing.T) ([]Decl, string) {
	game := t.TempDir()
	write(t, filepath.Join(game, "project.json"), gameJSON)
	decls := []Decl{
		{Name: "talk", Dir: "talk", Summary: "s", Code: "engine"},
		{Name: "dialog", Dir: "dialog", Summary: "s", Code: "engine", Requires: []string{"talk"}},
		{Name: "novel", Dir: "novel", Summary: "s", Code: "copy", Requires: []string{"talk"}},
	}
	return decls, game
}

func readProject(t *testing.T, game string) string {
	b, err := os.ReadFile(filepath.Join(game, "project.json"))
	if err != nil {
		t.Fatal(err)
	}
	return string(b)
}

func TestAddEngine_DeclaresPluginAndParentAfterAgentDocs(t *testing.T) {
	decls, game := addFixture(t)
	added, err := AddEngine(decls, game, "dialog")
	if err != nil || strings.Join(added, ",") != "talk,dialog" {
		t.Fatalf("親が先: %v %v", added, err)
	}
	want := strings.Replace(gameJSON, `"agentDocs": { "topics": ["all"] },`, `"agentDocs": { "topics": ["all"] },`+"\n  "+`"plugins": ["talk","dialog"],`, 1)
	if got := readProject(t, game); got != want {
		t.Errorf("plugins 1 欄だけの差になる:\n%s", got)
	}
}

func TestAddEngine_SecondCallChangesNothing(t *testing.T) {
	decls, game := addFixture(t)
	if _, err := AddEngine(decls, game, "talk"); err != nil {
		t.Fatal(err)
	}
	before := readProject(t, game)
	added, err := AddEngine(decls, game, "talk")
	if err != nil || len(added) != 0 || readProject(t, game) != before {
		t.Errorf("宣言済みは何も変えない: %v %v", added, err)
	}
}

func TestAddEngine_KeepsExistingPluginsAndAppends(t *testing.T) {
	decls, game := addFixture(t)
	write(t, filepath.Join(game, "project.json"), strings.Replace(gameJSON, `"title"`, `"plugins": ["x"],`+"\n  "+`"title"`, 1))
	if _, err := AddEngine(decls, game, "talk"); err != nil {
		t.Fatal(err)
	}
	if got := readProject(t, game); !strings.Contains(got, `"plugins": ["x","talk"]`) {
		t.Errorf("既存の宣言の後ろへ足す:\n%s", got)
	}
}

func TestAddEngine_CopyKindStopsWithGuidance(t *testing.T) {
	decls, game := addFixture(t)
	_, err := AddEngine(decls, game, "novel")
	if err == nil || !strings.Contains(err.Error(), "copy の add はまだ無い") || !strings.Contains(err.Error(), "plugins/novel/ を手で写す") {
		t.Errorf("copy は案内して止まる: %v", err)
	}
	if readProject(t, game) != gameJSON {
		t.Error("止まった時は project.json を変えない")
	}
}

func TestAddEngine_UnknownNameStops(t *testing.T) {
	decls, game := addFixture(t)
	if _, err := AddEngine(decls, game, "ghost"); err == nil {
		t.Error("知らない名前は止める")
	}
}
