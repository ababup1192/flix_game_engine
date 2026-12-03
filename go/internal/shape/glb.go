package shape

import (
	"bytes"
	"encoding/binary"
	"encoding/json"
	"errors"
	"fmt"
	"os"
)

const (
	glbMagic     = 0x46546C67 // "glTF"
	glbChunkJSON = 0x4E4F534A
)

// readGLBJSON は glb の頭の JSON の塊を取り出す。rest は JSON の塊の後ろ（BIN の塊）。
func readGLBJSON(raw []byte) (doc map[string]any, rest []byte, err error) {
	if len(raw) < 20 || binary.LittleEndian.Uint32(raw[0:4]) != glbMagic {
		return nil, nil, errors.New("glb でない（頭が glTF でない）")
	}
	n := binary.LittleEndian.Uint32(raw[12:16])
	if binary.LittleEndian.Uint32(raw[16:20]) != glbChunkJSON || int(20+n) > len(raw) {
		return nil, nil, errors.New("glb の最初の塊が JSON でない")
	}
	dec := json.NewDecoder(bytes.NewReader(raw[20 : 20+n]))
	dec.UseNumber()
	if err := dec.Decode(&doc); err != nil {
		return nil, nil, fmt.Errorf("glb の JSON が読めない: %w", err)
	}
	return doc, raw[20+n:], nil
}

func writeGLB(doc map[string]any, rest []byte) ([]byte, error) {
	js, err := json.Marshal(doc)
	if err != nil {
		return nil, err
	}
	for len(js)%4 != 0 {
		js = append(js, ' ')
	}
	var b bytes.Buffer
	total := 12 + 8 + len(js) + len(rest)
	for _, v := range []uint32{glbMagic, 2, uint32(total), uint32(len(js)), glbChunkJSON} {
		_ = binary.Write(&b, binary.LittleEndian, v)
	}
	b.Write(js)
	b.Write(rest)
	return b.Bytes(), nil
}

// SetAssetExtras は glb の asset.extras[key] を書き換える（ほかの中身はそのまま）。
func SetAssetExtras(path, key string, value any) error {
	raw, err := os.ReadFile(path)
	if err != nil {
		return err
	}
	doc, rest, err := readGLBJSON(raw)
	if err != nil {
		return fmt.Errorf("%s: %w", path, err)
	}
	asset, _ := doc["asset"].(map[string]any)
	if asset == nil {
		asset = map[string]any{"version": "2.0"}
		doc["asset"] = asset
	}
	extras, _ := asset["extras"].(map[string]any)
	if extras == nil {
		extras = map[string]any{}
		asset["extras"] = extras
	}
	extras[key] = value
	out, err := writeGLB(doc, rest)
	if err != nil {
		return err
	}
	return os.WriteFile(path, out, 0o644)
}

// AssetExtras は glb の asset.extras[key] を読む（無ければ nil）。
func AssetExtras(path, key string) (any, error) {
	raw, err := os.ReadFile(path)
	if err != nil {
		return nil, err
	}
	doc, _, err := readGLBJSON(raw)
	if err != nil {
		return nil, fmt.Errorf("%s: %w", path, err)
	}
	asset, _ := doc["asset"].(map[string]any)
	extras, _ := asset["extras"].(map[string]any)
	return extras[key], nil
}
