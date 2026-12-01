package main

import (
	"crypto/sha256"
	"encoding/hex"
	"fmt"
	"os"
	"path/filepath"
	"runtime/debug"
	"sort"
)

// brotliCacheKeep は残す古い圧縮の数。置き場が際限なく太らないよう、書く時に新しい順でこれだけ残す。
const brotliCacheKeep = 6

// brotliCacheDir は engine の根の build/br-cache（jsDir は <engine>/engine_web/js）。
// WhyNot: ~/Library/Caches のような回をまたぐ共有の置き場にしない — 同じリリースの回の中で使い回せれば足り、古い物は make clean で消える。
func brotliCacheDir(jsDir string) string {
	return filepath.Join(filepath.Dir(filepath.Dir(jsDir)), "build", "br-cache")
}

// brotliLibVersion は brotli のライブラリの版（読めなければ空で、その時は cache を使わない）。
func brotliLibVersion() string {
	info, ok := debug.ReadBuildInfo()
	if !ok {
		return ""
	}
	for _, d := range info.Deps {
		if d.Path == "github.com/andybalholm/brotli" {
			return d.Version
		}
	}
	return ""
}

// brotliCacheKey は wasm の中身・品質・ウィンドウ・ライブラリの版で決まる鍵。
func brotliCacheKey(data []byte, quality, lgwin int, lib string) string {
	h := sha256.New()
	fmt.Fprintf(h, "q%d\x00w%d\x00lib\x00%s\x00", quality, lgwin, lib)
	h.Write(data)
	return hex.EncodeToString(h.Sum(nil))
}

// brotliBytesCached は同じ中身を q11 で詰め直さない（約 35 秒）。cache が読めない・書けない時は黙って詰める。
func brotliBytesCached(data []byte, cacheDir string) ([]byte, error) {
	lib := brotliLibVersion()
	if lib == "" || cacheDir == "" {
		return brotliBytes(data)
	}
	path := filepath.Join(cacheDir, brotliCacheKey(data, 11, brotliWindowBits(len(data)), lib)+".br")
	if br, err := os.ReadFile(path); err == nil && len(br) > 0 {
		return br, nil
	}
	br, err := brotliBytes(data)
	if err != nil {
		return nil, err
	}
	if os.MkdirAll(cacheDir, 0o755) == nil {
		tmp := path + ".tmp"
		if os.WriteFile(tmp, br, 0o644) == nil && os.Rename(tmp, path) == nil {
			pruneBrotliCache(cacheDir, brotliCacheKeep)
		}
	}
	return br, nil
}

// pruneBrotliCache は更新の新しい順に keep 個だけ残す。
func pruneBrotliCache(dir string, keep int) {
	entries, err := os.ReadDir(dir)
	if err != nil {
		return
	}
	type f struct {
		name string
		mod  int64
	}
	var files []f
	for _, e := range entries {
		if info, err := e.Info(); err == nil && !e.IsDir() {
			files = append(files, f{e.Name(), info.ModTime().UnixNano()})
		}
	}
	sort.Slice(files, func(i, j int) bool { return files[i].mod > files[j].mod })
	for i := keep; i < len(files); i++ {
		os.Remove(filepath.Join(dir, files[i].name))
	}
}
