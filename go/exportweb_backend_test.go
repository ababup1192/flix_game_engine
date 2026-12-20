package main

import (
	"archive/zip"
	"bytes"
	"encoding/json"
	"os"
	"path/filepath"
	"strings"
	"testing"
)

func TestWebBackend(t *testing.T) {
	for _, tc := range []struct {
		raw  string
		only bool
	}{
		{"", false},
		{`{}`, false},
		{`{"backend":"auto"}`, false},
		{`{"backend":"webgl2"}`, true},
	} {
		only, err := resolveWebGL2Only(json.RawMessage(tc.raw))
		if err != nil || only != tc.only {
			t.Fatalf("web=%s: %v, %v", tc.raw, only, err)
		}
		data, err := marshalWebBundle(webBundle{WebGL2Only: only})
		if err != nil {
			t.Fatal(err)
		}
		var page struct {
			WebGL2Only *bool `json:"webgl2Only"`
		}
		if err := json.Unmarshal(data, &page); err != nil {
			t.Fatal(err)
		}
		if (page.WebGL2Only != nil) != tc.only || (page.WebGL2Only != nil && !*page.WebGL2Only) {
			t.Fatalf("bundle.json: %s", data)
		}
	}
}

func TestWebBackendInvalid(t *testing.T) {
	for _, raw := range []string{`{"backend":true}`, `{"backend":"webgl"}`, `{"backend":""}`} {
		if _, err := resolveWebGL2Only(json.RawMessage(raw)); err == nil || !strings.Contains(err.Error(), "web.backend") {
			t.Errorf("web=%s: %v", raw, err)
		}
	}
}

func webTestPackage(t *testing.T, src []byte) string {
	t.Helper()
	var buf bytes.Buffer
	zw := zip.NewWriter(&buf)
	for path, data := range map[string][]byte{webLayerSource: src, "flix.toml": []byte("[package]")} {
		w, err := zw.Create(path)
		if err != nil {
			t.Fatal(err)
		}
		if _, err = w.Write(data); err != nil {
			t.Fatal(err)
		}
	}
	if err := zw.Close(); err != nil {
		t.Fatal(err)
	}
	file := filepath.Join(t.TempDir(), "package.fpkg")
	if err := os.WriteFile(file, buf.Bytes(), 0644); err != nil {
		t.Fatal(err)
	}
	return file
}

func TestWebGL2OnlySpecializesGameCopy(t *testing.T) {
	src, err := os.ReadFile(filepath.Join("..", "engine_web", "src", "WebLayer.flix"))
	if err != nil {
		t.Fatal(err)
	}
	original := webTestPackage(t, src)
	dst := filepath.Join(t.TempDir(), "out.fpkg")
	if err := copyWebPackage(original, dst, true); err != nil {
		t.Fatal(err)
	}
	got, err := readZipEntry(dst, webLayerSource)
	if err != nil || !bytes.Contains(got, []byte("def buildWebGpu(): Bool = false")) {
		t.Fatalf("WebGPU を除外できません: %v", err)
	}
	if data, err := readZipEntry(dst, "flix.toml"); err != nil || string(data) != "[package]" {
		t.Errorf("同梱ファイルが変わりました: %v", err)
	}
	if data, err := readZipEntry(original, webLayerSource); err != nil || !bytes.Equal(data, src) {
		t.Fatal("共有の fpkg が変わりました")
	}
}

func TestWebBackendOldPackage(t *testing.T) {
	src := webTestPackage(t, []byte("pub mod WebLayer {}"))
	dst := filepath.Join(t.TempDir(), "game.fpkg")
	if err := copyWebPackage(src, dst, false); err != nil {
		t.Fatal(err)
	}
	want, err := os.ReadFile(src)
	if err != nil {
		t.Fatal(err)
	}
	if got, err := os.ReadFile(dst); err != nil || !bytes.Equal(want, got) {
		t.Fatal("既定の設定で fpkg が変わりました")
	}
	if err := copyWebPackage(src, dst, true); err == nil || !strings.Contains(err.Error(), "web.backend") {
		t.Fatalf("旧版には案内が必要: %v", err)
	}
}
