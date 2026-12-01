package main

import (
	"encoding/binary"
	"fmt"
	"os"
	"path/filepath"
	"strings"
	"testing"
)

// testGlbWithImages は images を bin に順に詰めた glb（絵の中身は parts・nil は bufferView の無い外部 URI の絵）。
func testGlbWithImages(parts [][]byte) []byte {
	var bin []byte
	var images, views []string
	for _, p := range parts {
		if p == nil {
			images = append(images, `{"uri":"x.png"}`)
			continue
		}
		images = append(images, fmt.Sprintf(`{"bufferView":%d}`, len(views)))
		views = append(views, fmt.Sprintf(`{"byteOffset":%d,"byteLength":%d}`, len(bin), len(p)))
		bin = append(bin, p...)
	}
	js := fmt.Sprintf(`{"images":[%s],"bufferViews":[%s]}`, strings.Join(images, ","), strings.Join(views, ","))
	for len(js)%4 != 0 {
		js += " "
	}
	for len(bin)%4 != 0 {
		bin = append(bin, 0)
	}
	out := make([]byte, 12)
	binary.LittleEndian.PutUint32(out[0:], 0x46546C67)
	binary.LittleEndian.PutUint32(out[4:], 2)
	chunk := func(kind uint32, body []byte) {
		h := make([]byte, 8)
		binary.LittleEndian.PutUint32(h[0:], uint32(len(body)))
		binary.LittleEndian.PutUint32(h[4:], kind)
		out = append(append(out, h...), body...)
	}
	chunk(0x4E4F534A, []byte(js))
	chunk(0x004E4942, bin)
	binary.LittleEndian.PutUint32(out[8:], uint32(len(out)))
	return out
}

func TestWebGlbImageIDIsStable(t *testing.T) {
	// 頁（fge-web.js）は書き出しが書いた表を引くだけなので、id の形はここで固定する。
	if got, want := webGlbImageID([]byte("abc")), "ba7816bf8f01cfea-3"; got != want {
		t.Fatalf("id = %s, want %s", got, want)
	}
}

func TestBuildWebGlbImagesMergesSameBytesAcrossGlbs(t *testing.T) {
	out := t.TempDir()
	same := []byte("same-image-bytes")
	other := []byte("other-image-bytes")
	for rel, parts := range map[string][][]byte{
		"models/a.glb": {same, other},
		"models/b.glb": {nil, same},
	} {
		file := exportAssetPath(out, rel)
		if err := os.MkdirAll(filepath.Dir(file), 0o755); err != nil {
			t.Fatal(err)
		}
		if err := os.WriteFile(file, testGlbWithImages(parts), 0o644); err != nil {
			t.Fatal(err)
		}
	}
	b := &webBundle{Files: []string{"models/a.glb", "models/b.glb", "project.json"}}
	got := buildWebGlbImages(out, b)
	if got["models/a.glb"][0] != got["models/b.glb"][1] || got["models/a.glb"][0] == "" {
		t.Fatalf("同じバイトは同じ id: %v", got)
	}
	if got["models/a.glb"][1] == got["models/a.glb"][0] {
		t.Fatalf("違うバイトは別の id: %v", got)
	}
	if got["models/b.glb"][0] != "" {
		t.Fatalf("外部 URI の絵に id は付けない: %v", got)
	}
}

func TestBuildWebGlbImagesSkipsUnreadableAndPacked(t *testing.T) {
	out := t.TempDir()
	if err := os.MkdirAll(filepath.Join(out, "assets"), 0o755); err != nil {
		t.Fatal(err)
	}
	if err := os.WriteFile(exportAssetPath(out, "bad.glb"), []byte("not a glb"), 0o644); err != nil {
		t.Fatal(err)
	}
	b := &webBundle{Files: []string{"bad.glb", "missing.glb", "packed.glb"}, Transcoded: map[string]string{"packed.glb": "packed.glb.gz"}}
	if got := buildWebGlbImages(out, b); got != nil {
		t.Fatalf("表は空: %v", got)
	}
}
