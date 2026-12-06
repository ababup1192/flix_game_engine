package layers

import (
	"bytes"
	"encoding/json"
	"os"
	"path/filepath"
)

// Marshal は manifest を layers.json の書き方（1 字下げ・HTML の字をそのまま）で書き出す。
func (m *Manifest) Marshal() ([]byte, error) {
	var buf bytes.Buffer
	enc := json.NewEncoder(&buf)
	enc.SetIndent("", " ")
	enc.SetEscapeHTML(false)
	if err := enc.Encode(m); err != nil {
		return nil, err
	}
	return buf.Bytes(), nil
}

// Save は manifest を根の bin/lint-rules/layers.json へ書く。
func (m *Manifest) Save(root string) error {
	data, err := m.Marshal()
	if err != nil {
		return err
	}
	return os.WriteFile(filepath.Join(root, "bin", "lint-rules", Name+".json"), data, 0o644)
}
