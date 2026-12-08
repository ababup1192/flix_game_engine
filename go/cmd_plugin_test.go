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
