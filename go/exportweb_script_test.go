package main

import (
	"bytes"
	"os"
	"path/filepath"
	"strings"
	"testing"
)

func TestWebScriptMinifiesEngineAndKeepsGlobalAPI(t *testing.T) {
	source, err := os.ReadFile(filepath.Join("..", "engine_web", "js", "fge-web.js"))
	if err != nil {
		t.Fatal(err)
	}
	dir := t.TempDir()
	if err := writeWebScript(dir, "fge-web.js", source); err != nil {
		t.Fatal(err)
	}
	got, err := os.ReadFile(filepath.Join(dir, "fge-web.js"))
	if err != nil {
		t.Fatal(err)
	}
	if len(got) >= len(source) {
		t.Errorf("JS の縮小前 %d・縮小後 %d", len(source), len(got))
	}
	for _, name := range []string{"fgeLoadWasm", "fgeFrameNo", "fgeBootTimes", "BrotliDecode"} {
		if !bytes.Contains(got, []byte(name)) {
			t.Errorf("縮小で %s が消えました", name)
		}
	}
}

func TestWebScriptReportsInvalidSource(t *testing.T) {
	dir := t.TempDir()
	const name = "wasm-gc-runtime.js"
	if err := writeWebScript(dir, name, []byte("function (")); err == nil || !strings.Contains(err.Error(), name) {
		t.Fatalf("構文エラーにファイル名が必要: %v", err)
	}
	if _, err := os.Stat(filepath.Join(dir, name)); !os.IsNotExist(err) {
		t.Fatal("不正な JS を書き出しました")
	}
}
