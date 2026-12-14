package plugins

// 何を守るか: copy 種類の Plugin が src/Plugin/・test/ へ元のバイトのまま写り、
// 止める物（違う写し・二重 mod・壊れた project.json・templates の下）が 1 つでもあれば何も書かないこと。

import (
	"errors"
	"os"
	"path/filepath"
	"strings"
	"testing"
)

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

const withPluginsJSON = `"agentDocs": { "topics": ["all"] },` + "\n  "

const (
	parentFlix = "// Plugin\npub mod Plugin {}\n"
	vitalsSrc  = "pub mod Plugin.Vitals {\n    pub def hurt(): Int32 = 1\n}\n"
	vitalsTest = "mod TestPluginVitals {\n    @Test\n    def t01(): Bool = true\n}\n"
)

func newGame(t *testing.T) string {
	t.Helper()
	game := t.TempDir()
	write(t, filepath.Join(game, "project.json"), gameJSON)
	write(t, filepath.Join(game, "flix.toml"), "[package]\n")
	write(t, filepath.Join(game, "src", "Main.flix"), "mod Main {}\n")
	return game
}

// newEngine は plugins/vitals（copy）・plugins/novel（talk と vitals を requires）・talk（engine）を置く。
func newEngine(t *testing.T) (string, []Decl) {
	t.Helper()
	e := t.TempDir()
	p := filepath.Join(e, "plugins")
	write(t, filepath.Join(p, "vitals", "src", "Plugin.flix"), parentFlix)
	write(t, filepath.Join(p, "vitals", "src", "Plugin", "Vitals.flix"), vitalsSrc)
	write(t, filepath.Join(p, "vitals", "test", "TestPluginVitals.flix"), vitalsTest)
	write(t, filepath.Join(p, "vitals", "plugin.json"), "{}")
	write(t, filepath.Join(p, "vitals", ".DS_Store"), "x")
	write(t, filepath.Join(p, "novel", "src", "Plugin.flix"), parentFlix)
	write(t, filepath.Join(p, "novel", "src", "Plugin", "Novel", "Page.flix"), "pub mod Plugin.Novel.Page {}\n")
	write(t, filepath.Join(p, "novel", "src", "Plugin", "Novel.flix"), "pub mod Plugin.Novel {}\n")
	write(t, filepath.Join(p, "novel", "test", "TestPluginNovel.flix"), "mod TestPluginNovel {}\n")
	decls := []Decl{
		{Name: "talk", Dir: "talk", Code: CodeEngine},
		{Name: "vitals", Dir: "vitals", Code: CodeCopy, Usage: "Plugin.Vitals.hurt(1)"},
		{Name: "novel", Dir: "novel", Code: CodeCopy, Requires: []string{"talk", "vitals"}},
	}
	return e, decls
}

func read(t *testing.T, path string) string {
	t.Helper()
	b, err := os.ReadFile(path)
	if err != nil {
		t.Fatal(err)
	}
	return string(b)
}

func exists(path string) bool { _, err := os.Stat(path); return err == nil }

func gameWithPlugins(list string) string {
	return strings.Replace(gameJSON, withPluginsJSON, withPluginsJSON+`"plugins": [`+list+`],`+"\n  ", 1)
}

func TestAddCopyWritesSrcAndTest(t *testing.T) {
	e, decls := newEngine(t)
	game := newGame(t)
	res, err := Add(decls, e, game, "vitals", false)
	if err != nil {
		t.Fatal(err)
	}
	for rel, want := range map[string]string{
		"src/Plugin.flix": parentFlix, "src/Plugin/Vitals.flix": vitalsSrc, "test/TestPluginVitals.flix": vitalsTest,
	} {
		if got := read(t, filepath.Join(game, filepath.FromSlash(rel))); got != want {
			t.Errorf("%s が元と違う: %q", rel, got)
		}
	}
	if len(res.Written) != 3 || !strings.Contains(read(t, filepath.Join(game, "project.json")), `"plugins": ["vitals"]`) {
		t.Errorf("3 ファイルと宣言: %v", res.Written)
	}
}

func TestAddCopyKeepsExistingPluginFlix(t *testing.T) {
	e, decls := newEngine(t)
	game := newGame(t)
	write(t, filepath.Join(game, "src", "Plugin.flix"), parentFlix)
	res, err := Add(decls, e, game, "vitals", false)
	if err != nil || len(res.Written) != 2 || res.PluginFlixDiffers {
		t.Errorf("Plugin.flix は触らず 2 つだけ: %v %v", res, err)
	}
}

func TestAddPluginFlixDiffers(t *testing.T) {
	e, decls := newEngine(t)
	game := newGame(t)
	write(t, filepath.Join(game, "src", "Plugin.flix"), "pub mod Plugin {}\n// mine\n")
	res, err := Add(decls, e, game, "vitals", false)
	if err != nil || !res.PluginFlixDiffers || !strings.Contains(strings.Join(res.Lines(), "\n"), "src/Plugin.flix は engine の物と違います（触りません）") {
		t.Fatalf("違っても止めず 1 行知らせる: %v", err)
	}
	if !strings.Contains(read(t, filepath.Join(game, "src", "Plugin.flix")), "// mine") {
		t.Error("触らない")
	}
}

func TestAddCopyWritesNestedDirs(t *testing.T) {
	e, decls := newEngine(t)
	game := newGame(t)
	if _, err := Add(decls, e, game, "novel", false); err != nil {
		t.Fatal(err)
	}
	if !exists(filepath.Join(game, "src", "Plugin", "Novel", "Page.flix")) {
		t.Error("入れ子を同じ相対パスで写す")
	}
}

func TestAddSkipsNonFlixFiles(t *testing.T) {
	e, decls := newEngine(t)
	game := newGame(t)
	if _, err := Add(decls, e, game, "vitals", false); err != nil {
		t.Fatal(err)
	}
	for _, rel := range []string{".DS_Store", "plugin.json", "src/.DS_Store"} {
		if exists(filepath.Join(game, filepath.FromSlash(rel))) {
			t.Errorf("%s は写さない", rel)
		}
	}
}

func TestAddIsIdempotent(t *testing.T) {
	e, decls := newEngine(t)
	game := newGame(t)
	if _, err := Add(decls, e, game, "vitals", false); err != nil {
		t.Fatal(err)
	}
	before := read(t, filepath.Join(game, "project.json"))
	res, err := Add(decls, e, game, "vitals", false)
	if err != nil || len(res.Written)+len(res.Declared) != 0 || read(t, filepath.Join(game, "project.json")) != before {
		t.Fatalf("2 回目は何も変えない: %v %v", res, err)
	}
	if l := res.Lines(); len(l) != 1 || l[0] != "[plugin] vitals は写し済み・元と同じです" {
		t.Errorf("済み: %v", l)
	}
}

func TestAddMatchesIgnoringCRLF(t *testing.T) {
	e, decls := newEngine(t)
	game := newGame(t)
	crlf := strings.ReplaceAll(vitalsSrc, "\n", "\r\n")
	write(t, filepath.Join(game, "src", "Plugin", "Vitals.flix"), crlf)
	res, err := Add(decls, e, game, "vitals", false)
	if err != nil || len(res.Replaced) != 0 || read(t, filepath.Join(game, "src", "Plugin", "Vitals.flix")) != crlf {
		t.Errorf("CRLF の写しは一致とみなし上書きしない: %v %v", res, err)
	}
}

func TestAddDeclaresWhenFilesAlreadyMatch(t *testing.T) {
	e, decls := newEngine(t)
	game := newGame(t)
	write(t, filepath.Join(game, "src", "Plugin.flix"), parentFlix)
	write(t, filepath.Join(game, "src", "Plugin", "Vitals.flix"), vitalsSrc)
	write(t, filepath.Join(game, "test", "TestPluginVitals.flix"), vitalsTest)
	res, err := Add(decls, e, game, "vitals", false)
	if err != nil {
		t.Fatal(err)
	}
	l := res.Lines()
	if len(l) != 1 || l[0] != "[plugin] vitals は写し済み（元と同じ）。project.json の plugins へ宣言しました" {
		t.Errorf("宣言だけ: %v", l)
	}
	if !strings.Contains(read(t, filepath.Join(game, "project.json")), `"vitals"`) {
		t.Error("project.json へ宣言")
	}
}

func TestAddStopsOnDifferingFile(t *testing.T) {
	e, decls := newEngine(t)
	game := newGame(t)
	write(t, filepath.Join(game, "src", "Plugin", "Vitals.flix"), "pub mod Plugin.Vitals { // mine\n}\n")
	_, err := Add(decls, e, game, "vitals", false)
	if err == nil || !strings.Contains(err.Error(), "src/Plugin/Vitals.flix") || !strings.Contains(err.Error(), "--force") {
		t.Fatalf("差のあるファイル名と --force を出す: %v", err)
	}
	if exists(filepath.Join(game, "test", "TestPluginVitals.flix")) || exists(filepath.Join(game, "src", "Plugin.flix")) {
		t.Error("他のファイルも書かない")
	}
	if read(t, filepath.Join(game, "project.json")) != gameJSON {
		t.Error("project.json も変えない")
	}
}

func TestAddForceOverwritesOnlyDiffering(t *testing.T) {
	e, decls := newEngine(t)
	game := newGame(t)
	write(t, filepath.Join(game, "src", "Plugin", "Vitals.flix"), "pub mod Plugin.Vitals { // mine\n}\n")
	write(t, filepath.Join(game, "src", "Plugin.flix"), "pub mod Plugin {}\n// mine\n")
	res, err := Add(decls, e, game, "vitals", true)
	if err != nil || len(res.Replaced) != 1 || len(res.Written) != 1 {
		t.Fatalf("差のある 1 つを戻し、無い 1 つを写す: %v %v", res, err)
	}
	if read(t, filepath.Join(game, "src", "Plugin", "Vitals.flix")) != vitalsSrc || !strings.Contains(read(t, filepath.Join(game, "src", "Plugin.flix")), "// mine") {
		t.Error("Plugin.flix は --force でも触らない")
	}
	if strings.Count(read(t, filepath.Join(game, "project.json")), `"vitals"`) != 1 {
		t.Error("宣言は 1 回だけ")
	}
}

func TestAddForceDoesNotCrossOtherStops(t *testing.T) {
	e, decls := newEngine(t)
	game := newGame(t)
	write(t, filepath.Join(game, "src", "Mine.flix"), "pub mod Plugin.Vitals {}\n")
	if _, err := Add(decls, e, game, "vitals", true); err == nil {
		t.Error("二重 mod は --force でも止まる")
	}
	game2 := newGame(t)
	write(t, filepath.Join(game2, "project.json"), "{ broken")
	if _, err := Add(decls, e, game2, "vitals", true); err == nil || exists(filepath.Join(game2, "src", "Plugin", "Vitals.flix")) {
		t.Error("壊れた project.json は --force でも止まり何も書かない")
	}
	tmpl := filepath.Join(e, "templates", "game-starter")
	write(t, filepath.Join(tmpl, "project.json"), gameJSON)
	write(t, filepath.Join(tmpl, "flix.toml"), "x")
	write(t, filepath.Join(tmpl, "src", "Main.flix"), "mod Main {}\n")
	if _, err := Add(decls, e, tmpl, "vitals", true); err == nil {
		t.Error("templates の下は --force でも止まる")
	}
}

func TestAddStopsOnDuplicateMod(t *testing.T) {
	e, decls := newEngine(t)
	game := newGame(t)
	write(t, filepath.Join(game, "test", "Other.flix"), "mod TestPluginVitals {}\n")
	if _, err := Add(decls, e, game, "vitals", false); err == nil || !strings.Contains(err.Error(), "TestPluginVitals") {
		t.Fatalf("test/ の mod も見て止まる: %v", err)
	}
	game2 := newGame(t)
	if _, err := Add(decls, e, game2, "vitals", false); err != nil {
		t.Fatal(err)
	}
	if _, err := Add(decls, e, game2, "vitals", false); err != nil {
		t.Errorf("写し先自身は数えない（2 回目で止まらない）: %v", err)
	}
}

func TestAddDuplicateModUsesModLineName(t *testing.T) {
	e, _ := newEngine(t)
	write(t, filepath.Join(e, "plugins", "grid-move", "src", "Plugin", "GridMove.flix"), "pub mod Plugin.GridMove {}\n")
	decls := []Decl{{Name: "grid-move", Dir: "grid-move", Code: CodeCopy}}
	game := newGame(t)
	write(t, filepath.Join(game, "src", "G.flix"), "pub mod Plugin.GridMove {}\n")
	if _, err := Add(decls, e, game, "grid-move", false); err == nil || !strings.Contains(err.Error(), "Plugin.GridMove") {
		t.Errorf("plugin 名でなく mod 行の名前で止まる: %v", err)
	}
}

func TestAddRequiresChainMixed(t *testing.T) {
	e, decls := newEngine(t)
	game := newGame(t)
	res, err := Add(decls, e, game, "novel", false)
	if err != nil {
		t.Fatal(err)
	}
	l := res.Lines()
	if !strings.Contains(l[0], "写した vitals・novel（") || !strings.Contains(l[0], "engine 同梱で宣言だけ talk（src は写しません）") ||
		!strings.Contains(l[0], "宣言: talk・vitals・novel") {
		t.Errorf("1 行目: %s", l[0])
	}
	d2 := append([]Decl{}, decls...)
	d2[1].Requires = []string{"talk"}
	game2 := newGame(t)
	if _, err := Add(d2, e, game2, "vitals", false); err != nil || !strings.Contains(read(t, filepath.Join(game2, "project.json")), `"plugins": ["talk","vitals"]`) {
		t.Errorf("copy→engine の親: %v", err)
	}
}

func TestAddRequiresErrorNamesOwner(t *testing.T) {
	e, decls := newEngine(t)
	decls[1].Requires = []string{"ghost"}
	if _, err := Add(decls, e, newGame(t), "novel", false); err == nil || !strings.Contains(err.Error(), "Plugin vitals の requires ghost") {
		t.Errorf("持ち主の名前: %v", err)
	}
}

func TestAddEngineKindDeclaresOnly(t *testing.T) {
	e, decls := newEngine(t)
	game := newGame(t)
	res, err := Add(decls, e, game, "talk", false)
	if err != nil {
		t.Fatal(err)
	}
	if read(t, filepath.Join(game, "project.json")) != gameWithPlugins(`"talk"`) {
		t.Error("plugins 1 欄だけの差")
	}
	if l := res.Lines(); len(l) != 1 || !strings.Contains(l[0], "talk（src は写しません。engine に入っています）") {
		t.Errorf("engine 種類の 1 行: %v", l)
	}
	res, _ = Add(decls, e, game, "talk", false)
	if l := res.Lines(); l[0] != "[plugin] talk は宣言済みです" {
		t.Errorf("宣言済み: %v", l)
	}
}

func TestAddWritesNothingWhenProjectJsonBroken(t *testing.T) {
	e, decls := newEngine(t)
	game := newGame(t)
	write(t, filepath.Join(game, "project.json"), `{"plugins": "x"}`)
	if _, err := Add(decls, e, game, "novel", false); err == nil {
		t.Fatal("止める")
	}
	if exists(filepath.Join(game, "src", "Plugin.flix")) {
		t.Error("何も書かない")
	}
}

func TestAddRefusesUnderTemplates(t *testing.T) {
	e, decls := newEngine(t)
	tmpl := filepath.Join(e, "templates", "game-starter")
	write(t, filepath.Join(tmpl, "project.json"), gameJSON)
	write(t, filepath.Join(tmpl, "flix.toml"), "x")
	write(t, filepath.Join(tmpl, "src", "Main.flix"), "mod Main {}\n")
	if _, err := Add(decls, e, tmpl, "vitals", false); err == nil || !strings.Contains(err.Error(), "templates") {
		t.Errorf("templates の下で止まる: %v", err)
	}
	if exists(filepath.Join(tmpl, "src", "Plugin")) {
		t.Error("書かない")
	}
}

func TestAddNeedsGameRoot(t *testing.T) {
	e, decls := newEngine(t)
	if _, err := Add(decls, e, t.TempDir(), "vitals", false); !errors.Is(err, ErrNotGame) {
		t.Errorf("ゲームの根でない: %v", err)
	}
}

func TestAddKeepsProjectJsonFormat(t *testing.T) {
	e, decls := newEngine(t)
	game := newGame(t)
	if _, err := Add(decls, e, game, "vitals", false); err != nil {
		t.Fatal(err)
	}
	if got := read(t, filepath.Join(game, "project.json")); got != gameWithPlugins(`"vitals"`) {
		t.Errorf("plugins 1 欄だけの差:\n%s", got)
	}
}

func TestAddOutputIsFiveLinesOrLess(t *testing.T) {
	e, decls := newEngine(t)
	res, err := Add(decls, e, newGame(t), "vitals", false)
	if err != nil {
		t.Fatal(err)
	}
	l := res.Lines()
	if len(l) != 5 || !strings.Contains(l[2], "Plugin.Vitals.hurt(1)") || !strings.Contains(l[4], "bin/fge api Plugin.Vitals") {
		t.Errorf("5 行・usage は頼んだ物: %v", l)
	}
	decls[1].Usage = ""
	res, _ = Add(decls, e, newGame(t), "vitals", false)
	if l := res.Lines(); len(l) != 4 {
		t.Errorf("usage が空なら 4 行: %v", l)
	}
	res, _ = Add(decls, e, newGame(t), "novel", false)
	if l := res.Lines(); len(l) > 5 || strings.Contains(strings.Join(l, "\n"), "hurt") {
		t.Errorf("連鎖でも 5 行以内・親の usage は出さない: %v", l)
	}
}

func TestAddOutputUsesToSlash(t *testing.T) {
	e, decls := newEngine(t)
	res, _ := Add(decls, e, newGame(t), "vitals", false)
	if strings.Contains(strings.Join(res.Lines(), "\n"), `\`) {
		t.Error("パスは / 区切り")
	}
}

func TestAddUnknownNameStops(t *testing.T) {
	e, decls := newEngine(t)
	if _, err := Add(decls, e, newGame(t), "ghost", false); err == nil {
		t.Error("知らない名前は止める")
	}
}

func TestExampleIsOptionalAndOwnedByGame(t *testing.T) {
	engine, decls := newEngine(t)
	decls[1].Root = filepath.Join(engine, "plugins/vitals")
	game := newGame(t)
	src := filepath.Join(engine, "plugins/vitals/example.flix")
	dst := filepath.Join(game, "src/VitalsExample.flix")
	if _, err := AddWithExample(decls, engine, game, "vitals", false); err == nil || exists(filepath.Join(game, "src/Plugin.flix")) {
		t.Fatal("missing example changed the game")
	}
	write(t, src, "// call build\nmod VitalsExample {}\n")
	if _, err := Add(decls, engine, game, "vitals", false); err != nil || exists(dst) {
		t.Fatalf("ordinary add: %v", err)
	}
	for i := 0; i < 2; i++ {
		result, err := AddWithExample(decls, engine, game, "vitals", false)
		if err != nil || result.ExampleUsage != "call build\n" || len(result.Written) != 1-i {
			t.Fatalf("add %d: %v %v", i, result, err)
		}
	}
	write(t, dst, "mod VitalsExample { // my work\n}\n")
	if _, err := AddWithExample(decls, engine, game, "vitals", true); err == nil {
		t.Fatal("force must not overwrite edited game code")
	}
	if b, err := os.ReadFile(dst); err != nil || !strings.Contains(string(b), "my work") {
		t.Fatal("lost edits")
	}
	if _, err := Add(decls, engine, game, "vitals", true); err != nil {
		t.Fatal(err)
	}
}

func TestExampleConflictBeforeAnyWrites(t *testing.T) {
	engine, decls := newEngine(t)
	decls[1].Root = filepath.Join(engine, "plugins/vitals")
	game := newGame(t)
	write(t, filepath.Join(engine, "plugins/vitals/example.flix"), "mod VitalsExample {}\n")
	write(t, filepath.Join(game, "src/Other.flix"), "mod VitalsExample {}\n")
	if _, err := AddWithExample(decls, engine, game, "vitals", true); err == nil || exists(filepath.Join(game, "src/Plugin.flix")) {
		t.Fatal("module collision")
	}
	if b, err := os.ReadFile(filepath.Join(game, "project.json")); err != nil || string(b) != gameJSON {
		t.Fatal("project changed")
	}
}

func TestExampleRejectsDanglingLink(t *testing.T) {
	engine, decls := newEngine(t)
	decls[1].Root = filepath.Join(engine, "plugins/vitals")
	game := newGame(t)
	write(t, filepath.Join(engine, "plugins/vitals/example.flix"), "mod VitalsExample {}\n")
	target := filepath.Join(t.TempDir(), "outside.flix")
	if err := os.Symlink(target, filepath.Join(game, "src/VitalsExample.flix")); err != nil {
		t.Skip(err)
	}
	if _, err := AddWithExample(decls, engine, game, "vitals", true); err == nil || exists(target) {
		t.Fatal("example followed symlink")
	}
}
