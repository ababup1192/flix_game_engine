package main

import (
	"encoding/json"
	"fmt"
	"os"
	"path/filepath"
	"strings"

	"github.com/ababup1192/flix_game_engine/go/internal/launcher"
)

// recordWebShaders は --record-shaders の時だけ、ゲームを写す前に場面の一覧から記録を補う。
func recordWebShaders(p exportWebPaths, entry string, run func(exportWebPaths, string) error) error {
	if !usesScene3dEntry(entry) || !fileExists(filepath.Join(p.Game, "test", "TestShaderVariants.flix")) {
		return fmt.Errorf("--record-shaders には 3D の入口と test/TestShaderVariants.flix が必要です")
	}
	path := filepath.Join(p.Game, "web", "shader-variants.json")
	ewLogf("ゲームのテストを流し、%s に不足分を追記します", path)
	if err := run(p, path); err != nil {
		return err
	}
	data, err := os.ReadFile(path)
	if err != nil {
		return fmt.Errorf("テスト後にシェーダーの記録を読めません: %w", err)
	}
	var record struct {
		Variants []string
	}
	if json.Unmarshal(data, &record) != nil || len(record.Variants) == 0 {
		return fmt.Errorf("web/shader-variants.json の variants が空か不正です。TestShaderVariants の場面を確認してください")
	}
	return nil
}

func runShaderTests(p exportWebPaths, path string) error {
	self, err := os.Executable()
	if err != nil {
		return err
	}
	l := launcher.Launcher{Root: p.Game, Engine: p.Engine, Self: self, Stdout: os.Stderr, Stderr: os.Stderr}
	if l.Test(map[string]string{"FLIX_GE_SHADER_VARIANTS": path, "ENGINE": p.Engine}) != 0 {
		return fmt.Errorf("ゲームのテストが失敗しました。.test-logs/test.log と web/shader-variants.json の差分を確認してください")
	}
	return nil
}

// embedShaderLibrary は記録（web/shader-variants.json）から 3D のシェーダーの字の表を作り（shader-bake）、
// 空の版の fge.web.ShaderLibraryData を表入りの class に差し替えた jar を dst に書く（fge.teavmfix.ShaderEmbed）。
// WhyNot: ブラウザで字を作らない — 字を作るコード（ShaderAst の木と printer・光の式の Codegen）が wasm に載り、表より大きい。
func embedShaderLibrary(c exportConfig, asmJar, src, dst string) *exportFailure {
	p, java := c.Paths, c.Java
	table := filepath.Join(p.Work, "shader-library.json")
	bakeLog := filepath.Join(p.Work, "shader-bake.log")
	// WhyNot: 前の回の表を残したまま流さない — 道具が書けずに終わっても、残った表で成否を見誤る。
	os.Remove(table)
	cmdEnv := append(os.Environ(), "FGE_SHADER_BAKE_VARIANTS="+c.Shaders.Variants, "FGE_SHADER_BAKE_OUT="+table)
	if code := runLoggedWith(p.Work, bakeLog, false, cmdEnv, java, "-jar", p.ShaderBakeJar); code != 0 || !fileExists(table) {
		return exportFailf(1, "%s\nfge export-web: シェーダーの表を作れない（shader-bake・ログ %s）。\n  次: 上の行を読む（記録が壊れているなら web/shader-variants.json を消して make run で 3D の場面を通し直す）\n",
			tailFile(bakeLog, 20), bakeLog)
	}
	reportShaderLine(bakeLog, "shader-bake", "  シェーダーの表 %s 本（%s 字）")
	embedLog := filepath.Join(p.Work, "shader-embed.log")
	cp := strings.Join([]string{asmJar, p.WebToolsJar}, string(os.PathListSeparator))
	if code := runLogged(p.Work, embedLog, false, java, "-cp", cp, "fge.teavmfix.ShaderEmbed", src, dst, table); code != 0 || !fileExists(dst) {
		return exportFailf(1, "%s\nfge export-web: シェーダーの表を埋め込めない（fge.teavmfix.ShaderEmbed・ログ %s）。\n  次: ShaderLibraryData が無いと言うなら engine の根で make sync-engine-full-web を流して fge-web と fge-web-tools を作り直す\n",
			tailFile(embedLog, 20), embedLog)
	}
	return nil
}

// reportShaderLine は log の `<head> <本数> <字の数>` の行を format で 1 行知らせる。
func reportShaderLine(log, head, format string) {
	text, _ := os.ReadFile(log)
	for _, line := range strings.Split(string(text), "\n") {
		f := strings.Fields(line)
		if len(f) == 3 && f[0] == head {
			ewLogf(format, f[1], f[2])
		}
	}
}
