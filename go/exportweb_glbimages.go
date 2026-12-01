package main

import (
	"bytes"
	"crypto/sha256"
	"encoding/binary"
	"encoding/hex"
	"encoding/json"
	"fmt"
	"os"
	"path"
	"strings"
)

// webGlbImageID は glb の中の絵 1 枚の内容の id（頁では "fgeimg:" を頭に付けて使う）。SHA-256 の頭 16 桁 + バイト長。
func webGlbImageID(part []byte) string {
	sum := sha256.Sum256(part)
	return fmt.Sprintf("%s-%d", hex.EncodeToString(sum[:8]), len(part))
}

// glbImageParts は glb の images[] のうち bufferView を持つ物のバイト列（k 番目が無い・外部 URI の物は nil）。
// 頁の fgePreholdGlbImages の切り出しと同じ読み方にする。
func glbImageParts(raw []byte) ([][]byte, error) {
	if len(raw) < 20 || binary.LittleEndian.Uint32(raw[0:4]) != 0x46546C67 {
		return nil, fmt.Errorf("glb の頭でない")
	}
	jsonLen := int(binary.LittleEndian.Uint32(raw[12:16]))
	if 20+jsonLen > len(raw) {
		return nil, fmt.Errorf("glb の JSON が途中で切れている")
	}
	var doc struct {
		Images []struct {
			BufferView *int `json:"bufferView"`
		} `json:"images"`
		BufferViews []struct {
			ByteOffset int `json:"byteOffset"`
			ByteLength int `json:"byteLength"`
		} `json:"bufferViews"`
	}
	if err := json.Unmarshal(raw[20:20+jsonLen], &doc); err != nil {
		return nil, err
	}
	binStart := 20 + jsonLen + 8
	parts := make([][]byte, len(doc.Images))
	for k, im := range doc.Images {
		if im.BufferView == nil || *im.BufferView < 0 || *im.BufferView >= len(doc.BufferViews) {
			continue
		}
		bv := doc.BufferViews[*im.BufferView]
		start, end := binStart+bv.ByteOffset, binStart+bv.ByteOffset+bv.ByteLength
		if start < 0 || end > len(raw) || start > end {
			continue
		}
		parts[k] = raw[start:end]
	}
	return parts, nil
}

// buildWebGlbImages は書き出す glb の絵に内容の id を振る（glb の道 → k 番目の id・無い所は ""）。
// 頁は同じ id の絵を 1 枚の ImageBitmap・1 枚の GPU テクスチャにまとめる。
// WhyNot: ハッシュが同じでバイトが違う絵は id を付けない — 頁が別の絵を貼り替えるのを書き出しで止める（別の id のまま残る）。
// WhyNot: 読めない glb は黙って飛ばす — 頁は道の id のまま動く（束を作る時に壊れていれば読み込みが知らせる）。
func buildWebGlbImages(out string, b *webBundle) map[string][]string {
	byGlb := map[string][]string{}
	first := map[string][]byte{}
	collided := map[string]bool{}
	for _, rel := range b.Files {
		if !strings.EqualFold(path.Ext(rel), ".glb") {
			continue
		}
		if _, packed := b.Transcoded[rel]; packed {
			continue
		}
		raw, err := os.ReadFile(exportAssetPath(out, rel))
		if err != nil {
			continue
		}
		parts, err := glbImageParts(raw)
		if err != nil {
			continue
		}
		ids := make([]string, len(parts))
		for k, part := range parts {
			if part == nil {
				continue
			}
			id := webGlbImageID(part)
			ids[k] = id
			if seen, ok := first[id]; !ok {
				first[id] = part
			} else if !bytes.Equal(seen, part) {
				collided[id] = true
			}
		}
		byGlb[rel] = ids
	}
	for rel, ids := range byGlb {
		used := false
		for k, id := range ids {
			if collided[id] {
				ids[k] = ""
			}
			used = used || ids[k] != ""
		}
		if !used {
			delete(byGlb, rel)
		}
	}
	if len(byGlb) == 0 {
		return nil
	}
	return byGlb
}
