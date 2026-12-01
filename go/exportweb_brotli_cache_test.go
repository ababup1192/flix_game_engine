package main

import (
	"bytes"
	"os"
	"path/filepath"
	"testing"
	"time"
)

// 同じ中身は 2 回目に cache から返り、結果は詰め直した物と同じバイトになる。
func TestBrotliCacheReturnsTheSameBytes(t *testing.T) {
	dir := t.TempDir()
	data := bytes.Repeat([]byte("wasm-ish "), 5000)
	want, err := brotliBytes(data)
	if err != nil {
		t.Fatal(err)
	}
	first, _ := brotliBytesCached(data, dir)
	second, _ := brotliBytesCached(data, dir)
	if !bytes.Equal(first, want) || !bytes.Equal(second, want) {
		t.Error("cache を通した結果が詰め直した物と違う")
	}
	if brotliLibVersion() != "" {
		if files, _ := filepath.Glob(filepath.Join(dir, "*.br")); len(files) != 1 {
			t.Errorf("cache のファイルが 1 つでない: %v", files)
		}
	}
}

// 鍵は中身・品質・ウィンドウ・ライブラリの版のどれが変わっても変わる。
func TestBrotliCacheKeyChangesWithEveryInput(t *testing.T) {
	base := brotliCacheKey([]byte("a"), 11, 20, "v1")
	for name, other := range map[string]string{
		"中身":      brotliCacheKey([]byte("b"), 11, 20, "v1"),
		"品質":      brotliCacheKey([]byte("a"), 9, 20, "v1"),
		"ウィンドウ":   brotliCacheKey([]byte("a"), 11, 22, "v1"),
		"ライブラリの版": brotliCacheKey([]byte("a"), 11, 20, "v2"),
	} {
		if other == base {
			t.Errorf("%s が変わっても鍵が同じ", name)
		}
	}
}

// 古い圧縮は keep 個を超えた分から消える。
func TestBrotliCachePrunesOldest(t *testing.T) {
	dir := t.TempDir()
	now := time.Now()
	for i := 0; i < 5; i++ {
		p := filepath.Join(dir, string(rune('a'+i))+".br")
		os.WriteFile(p, []byte("x"), 0o644)
		os.Chtimes(p, now, now.Add(time.Duration(i)*time.Minute))
	}
	pruneBrotliCache(dir, 2)
	files, _ := filepath.Glob(filepath.Join(dir, "*.br"))
	if len(files) != 2 {
		t.Errorf("残り %v", files)
	}
}
