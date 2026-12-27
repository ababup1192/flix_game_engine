package fontcatalog

import (
	"bytes"
	"encoding/json"
	"fmt"
	"os"
	"path/filepath"
	"strings"
)

type field struct {
	Key string
	Val json.RawMessage
}

// Row は project.json の fonts の 1 行。欄の順を保つ。
type Row []field

func (r Row) Get(key string) json.RawMessage {
	for _, f := range r {
		if f.Key == key {
			return f.Val
		}
	}
	return nil
}

func (r Row) Text(key string) string {
	var s string
	json.Unmarshal(r.Get(key), &s)
	return s
}

func (r Row) Bool(key string) bool {
	var b bool
	json.Unmarshal(r.Get(key), &b)
	return b
}

func (r *Row) set(key string, v any) {
	var buf bytes.Buffer
	enc := json.NewEncoder(&buf)
	enc.SetEscapeHTML(false)
	enc.Encode(v)
	raw := json.RawMessage(bytes.TrimSpace(buf.Bytes()))
	for i, f := range *r {
		if f.Key == key {
			(*r)[i].Val = raw
			return
		}
	}
	*r = append(*r, field{key, raw})
}

func (r *Row) remove(key string) {
	for i, f := range *r {
		if f.Key == key {
			*r = append((*r)[:i], (*r)[i+1:]...)
			return
		}
	}
}

// Project は project.json のうち書体に要る欄と、fonts を差し替えるための位置。
type Project struct {
	Path          string
	Fonts         []Row
	DesignHeight  float64
	FontSelection string
	src           []byte
	start, end    int
}

func ReadProject(game string) (Project, error) {
	p := Project{Path: filepath.Join(game, "project.json"), start: -1}
	src, err := os.ReadFile(p.Path)
	if err != nil {
		return p, err
	}
	p.src = src
	dec := json.NewDecoder(bytes.NewReader(src))
	if t, err := dec.Token(); err != nil || t != json.Delim('{') {
		return p, fmt.Errorf("project.json がオブジェクトではありません")
	}
	for dec.More() {
		key, err := dec.Token()
		if err != nil {
			return p, fmt.Errorf("project.json: %v", err)
		}
		var raw json.RawMessage
		if err := dec.Decode(&raw); err != nil {
			return p, fmt.Errorf("project.json: %v", err)
		}
		switch key {
		case "designHeight":
			json.Unmarshal(raw, &p.DesignHeight)
		case "fontSelection":
			json.Unmarshal(raw, &p.FontSelection)
		case "fonts":
			p.end = int(dec.InputOffset())
			p.start = p.end - len(raw)
			if p.Fonts, err = readRows(raw); err != nil {
				return p, fmt.Errorf("project.json の fonts: %v", err)
			}
		}
	}
	return p, nil
}

func readRows(raw []byte) ([]Row, error) {
	var items []json.RawMessage
	if err := json.Unmarshal(raw, &items); err != nil {
		return nil, err
	}
	var out []Row
	for _, it := range items {
		dec := json.NewDecoder(bytes.NewReader(it))
		if t, err := dec.Token(); err != nil || t != json.Delim('{') {
			return nil, fmt.Errorf("行がオブジェクトではありません")
		}
		var row Row
		for dec.More() {
			key, err := dec.Token()
			if err != nil {
				return nil, err
			}
			var v json.RawMessage
			if err := dec.Decode(&v); err != nil {
				return nil, err
			}
			row = append(row, field{fmt.Sprint(key), v})
		}
		out = append(out, row)
	}
	return out, nil
}

// WhyNot: 全体を書き直さない — fonts 以外の字（コメント欄・字下げ）を 1 バイトも変えないため。
func (p Project) bytes() []byte {
	var lines []string
	for _, r := range p.Fonts {
		var parts []string
		for _, f := range r {
			k, _ := json.Marshal(f.Key)
			parts = append(parts, string(k)+": "+string(f.Val))
		}
		lines = append(lines, "    {"+strings.Join(parts, ", ")+"}")
	}
	out := append([]byte{}, p.src[:p.start]...)
	out = append(out, "[\n"+strings.Join(lines, ",\n")+"\n  ]"...)
	out = append(out, p.src[p.end:]...)
	return out
}
