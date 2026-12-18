package main

// 何を守るか: plugin add の入口 — 古い engine と engine が無い時の文言を分け、ゲームの根でなければ 2 で止まり、
// 足せた時は 1 行目が結果で「次」が続くこと。

import (
	"os"
	"path/filepath"
	"strings"
	"testing"
)

func writeCmdFile(t *testing.T, path, body string) {
	t.Helper()
	if err := os.MkdirAll(filepath.Dir(path), 0o755); err != nil {
		t.Fatal(err)
	}
	if err := os.WriteFile(path, []byte(body), 0o644); err != nil {
		t.Fatal(err)
	}
}

func runPluginIn(t *testing.T, dir string, args ...string) (int, string, string) {
	t.Helper()
	old, _ := os.Getwd()
	if err := os.Chdir(dir); err != nil {
		t.Fatal(err)
	}
	defer os.Chdir(old)
	var out, errOut strings.Builder
	code := cmdPlugin(&out, &errOut, args, false)
	return code, out.String(), errOut.String()
}

func TestAddOldEngineMessage(t *testing.T) {
	game := t.TempDir()
	old := t.TempDir()
	writeCmdFile(t, filepath.Join(old, "mk", "common.mk"), "")
	writeCmdFile(t, filepath.Join(old, "Makefile"), "VERSION := 0.1.2\n")
	code, _, errOut := runPluginIn(t, game, "add", "vitals", "--engine", old)
	if code != 1 || !strings.Contains(errOut, "この engine（0.1.2）には plugins/ がありません") || !strings.Contains(errOut, "engine-upgrade") {
		t.Errorf("版つきの文言: %d %q", code, errOut)
	}
	code, _, errOut = runPluginIn(t, game, "add", "vitals", "--engine", t.TempDir())
	if code != 1 || !strings.Contains(errOut, "engine が見つかりません") {
		t.Errorf("根が無い時の文言: %d %q", code, errOut)
	}
}

func TestAddCommandWritesAndNeedsGameRoot(t *testing.T) {
	e := t.TempDir()
	writeCmdFile(t, filepath.Join(e, "mk", "common.mk"), "")
	writeCmdFile(t, filepath.Join(e, "plugins", "vitals", "plugin.json"),
		`{"name":"vitals","summary":"s","code":"copy","uses":["core"],"requires":[],"engine":"","usage":"Plugin.Vitals.hurt(1)"}`)
	writeCmdFile(t, filepath.Join(e, "plugins", "vitals", "src", "Plugin.flix"), "pub mod Plugin {}\n")
	writeCmdFile(t, filepath.Join(e, "plugins", "vitals", "src", "Plugin", "Vitals.flix"), "pub mod Plugin.Vitals {}\n")
	writeCmdFile(t, filepath.Join(e, "plugins", "vitals", "test", "TestPluginVitals.flix"), "mod TestPluginVitals {}\n")

	if code, _, errOut := runPluginIn(t, t.TempDir(), "add", "vitals", "--engine", e); code != 2 || !strings.Contains(errOut, "ゲームのフォルダで流してください") {
		t.Errorf("根でなければ 2: %d %q", code, errOut)
	}
	game := t.TempDir()
	writeCmdFile(t, filepath.Join(game, "project.json"), "{\n  \"version\": 1\n}\n")
	writeCmdFile(t, filepath.Join(game, "flix.toml"), "")
	writeCmdFile(t, filepath.Join(game, "src", "Main.flix"), "mod Main {}\n")
	code, out, errOut := runPluginIn(t, game, "add", "vitals", "--engine", e)
	lines := strings.Split(strings.TrimRight(out, "\n"), "\n")
	if code != 0 || len(lines) != 5 || !strings.HasPrefix(lines[0], "[plugin] vitals を足しました") || errOut != "" {
		t.Errorf("足せる: %d %q %q", code, out, errOut)
	}
}

// 写した Plugin（src/Plugin/・test/TestPlugin*）は元で直すので、ゲームの lint の pub-no-caller とテストの形の検査の外に置く。
// どのテンプレートから作ったゲームも plugin add の直後から precommit が通るよう、規則の表に isPluginFile が要る。
func TestStarterLintRulesExemptCopiedPlugins(t *testing.T) {
	files, err := filepath.Glob("../templates/*/lint/rules.flix")
	if err != nil || len(files) == 0 {
		t.Fatalf("テンプレートの lint/rules.flix が見つからない: %v", err)
	}
	files = append(files, "../bench/dialogue_sample/lint/rules.flix")
	for _, f := range files {
		b, err := os.ReadFile(f)
		if err != nil {
			t.Fatal(err)
		}
		for _, want := range []string{
			`def isPluginFile(file: String): Bool`,
			`"src/Plugin/"`,
			`"test/TestPlugin"`,
			`and d#file != "src/Main.flix" and not isPluginFile(d#file)`,
			`"test/", d#file) and not isPluginFile(d#file)`,
		} {
			if !strings.Contains(string(b), want) {
				t.Errorf("%s に %q が無い", f, want)
			}
		}
	}
}

func TestPluginBrowse(t *testing.T) {
	e := t.TempDir()
	writeCmdFile(t, filepath.Join(e, "mk", "common.mk"), "")
	root := filepath.Join(e, "plugins")
	writeCmdFile(t, filepath.Join(root, "categories.json"), `{"dash":"Core","jump":"Core","run":"Feature","sky":"Kit"}`)
	for _, name := range []string{"dash", "jump", "run", "sky"} {
		writeCmdFile(t, filepath.Join(root, name, "plugin.json"), `{"name":"`+name+`","summary":"移動 `+name+`","code":"copy","requires":["base"],"usage":"use it"}`)
	}
	writeCmdFile(t, filepath.Join(root, "dash", "example.flix"), "")
	game := t.TempDir()
	for _, tc := range []struct {
		args string
		want string
		code int
	}{
		{"list brief", "[Kit]\nsky  移動 sky\n[Feature]\nrun  移動 run\n[Core]\ndash  移動 dash\njump  移動 jump\n", 0},
		{"list brief sky", "[Kit]\nsky  移動 sky\n", 0},
		{"list kit", "sky  移動 sky\n", 0}, {"list Feature 移動", "run  移動 run\n", 0}, {"list core DASH", "dash  移動 dash\n", 0}, {"list core run", "", 0}, {"list unknown", "", 2}, {"info", "", 2}, {"info missing", "", 1},
	} {
		code, out, msg := runPluginIn(t, game, append(strings.Fields(tc.args), "--engine", e)...)
		if code != tc.code || out != tc.want {
			t.Errorf("%s: %d %q %s", tc.args, code, out, msg)
		}
	}
	code, out, msg := runPluginIn(t, game, "info", "dash", "--engine", e)
	if code != 0 || !strings.Contains(out, "requires: [base]") || !strings.Contains(out, "usage: use it") || !strings.Contains(out, filepath.Join("dash", "example.flix")) {
		t.Fatalf("%d %q %s", code, out, msg)
	}
}

func TestPluginBrief(t *testing.T) {
	long := strings.Repeat("技", 61)
	for input, want := range map[string]string{
		"回転。" + long: "回転。",
		long:         strings.Repeat("技", 59) + "…",
		"移動\n 入力":    "移動 入力",
	} {
		if got := pluginBrief(input); got != want {
			t.Errorf("got %q, want %q", got, want)
		}
	}
}

func TestRelatedInfoOnly(t *testing.T) {
	engine, game := t.TempDir(), t.TempDir()
	writeCmdFile(t, filepath.Join(engine, "mk", "common.mk"), "")
	root := filepath.Join(engine, "plugins")
	writeCmdFile(t, filepath.Join(root, "categories.json"), `{"first":"Feature","second":"Core"}`)
	writeCmdFile(t, filepath.Join(root, "related.json"), `{"first":[{"name":"second","when":"追加条件"}]}`)
	for _, name := range []string{"first", "second"} {
		writeCmdFile(t, filepath.Join(root, name, "plugin.json"), `{"name":"`+name+`","summary":"用途","code":"copy","uses":["core"]}`)
		writeCmdFile(t, filepath.Join(root, name, "src", "Plugin", name+".flix"), "mod Sample {}")
	}
	writeCmdFile(t, filepath.Join(game, "project.json"), `{"plugins":[]}`)
	writeCmdFile(t, filepath.Join(game, "flix.toml"), "")
	writeCmdFile(t, filepath.Join(game, "src", "Main.flix"), "mod Main {}\n")
	for _, args := range []string{"list brief", "info first", "add first"} {
		code, out, msg := runPluginIn(t, game, append(strings.Fields(args), "--engine", engine)...)
		if code != 0 || strings.Contains(out, "追加条件") != (args == "info first") {
			t.Fatalf("%s: %d %s %s", args, code, out, msg)
		}
	}
	b, err := os.ReadFile(filepath.Join(game, "project.json"))
	if err != nil || !strings.Contains(string(b), "first") || strings.Contains(string(b), "second") {
		t.Fatalf("%s %v", b, err)
	}
}

func TestSelectionLifecycle(t *testing.T) {
	root, e := filepath.Abs("..")
	if e != nil {
		t.Fatal(e)
	}
	game := t.TempDir()
	writeCmdFile(t, filepath.Join(game, "project.json"), "{}")
	writeCmdFile(t, filepath.Join(game, "flix.toml"), "[package]\n")
	writeCmdFile(t, filepath.Join(game, "src", "Main.flix"), "mod Main {}\n")
	run := func(args ...string) string {
		t.Helper()
		code, out, errOut := runPluginIn(t, game, append(args, "--engine", root)...)
		if code != 0 {
			t.Fatalf("%v %s", args, errOut)
		}
		return out
	}
	list := run("list", "brief")
	_, tail, ok := strings.Cut(list, "\nID ")
	if !ok || strings.Contains(run("list", "brief", "trade"), "\nID ") {
		t.Fatal("full list must supply the catalog id")
	}
	id := strings.Fields(tail)[0]
	run("plan", id, "none=描画のみ")
	if out := run("audit", "--record"); !strings.Contains(out, "導入なし") {
		t.Fatal(out)
	}
	if code, _, _ := runPluginIn(t, game, "add", "trade", "--engine", root); code == 0 {
		t.Fatal("unplanned plugin")
	}
	if out := run("api", "action-graph", "enter"); !strings.Contains(out, "enter(") {
		t.Fatal(out)
	}
	run("plan", id, "trade=在庫更新")
	run("add", "trade")
}
