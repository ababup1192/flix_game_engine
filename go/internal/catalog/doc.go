package catalog

import (
	"encoding/json"
	"fmt"
	"os"
	"path"
	"path/filepath"
	"strconv"
	"strings"
)

// node は JSON の値 1 つ。鍵の順と、ファイルの中の位置を残す。
type node struct {
	keys   []string
	kids   map[string]*node // 配列は "0"・"1"… を鍵にする
	scalar any              // string・json.Number・bool・nil
	leaf   bool
	line   int
}

func parseNode(b []byte) (*node, error) {
	dec := json.NewDecoder(strings.NewReader(string(b)))
	dec.UseNumber()
	line, seen := 1, 0
	here := func() int {
		at := int(dec.InputOffset())
		line += strings.Count(string(b[seen:at]), "\n")
		seen = at
		return line
	}
	var value func() (*node, error)
	value = func() (*node, error) {
		t, err := dec.Token()
		if err != nil {
			return nil, err
		}
		n := &node{line: here()}
		open, ok := t.(json.Delim)
		if !ok {
			n.scalar, n.leaf = t, true
			return n, nil
		}
		n.kids = map[string]*node{}
		for i := 0; dec.More(); i++ {
			key, at := strconv.Itoa(i), 0
			if open == '{' {
				k, err := dec.Token()
				if err != nil {
					return nil, err
				}
				key, at = k.(string), here()
			}
			kid, err := value()
			if err != nil {
				return nil, err
			}
			if at > 0 {
				kid.line = at
			}
			n.keys = append(n.keys, key)
			n.kids[key] = kid
		}
		_, err = dec.Token()
		return n, err
	}
	return value()
}

func (n *node) kid(key string) *node {
	if n == nil {
		return nil
	}
	return n.kids[key]
}

// nearKeys は n の鍵のうち key に近い物の 1 句。
func (n *node) nearKeys(key string) string {
	if n == nil {
		return ""
	}
	return nearHint(key, n.keys)
}

func (n *node) text(key string) string {
	k := n.kid(key)
	if k == nil {
		return ""
	}
	s, _ := k.scalar.(string)
	return s
}

func (n *node) number(key string) (float64, bool) {
	k := n.kid(key)
	if k == nil {
		return 0, false
	}
	return k.asNumber()
}

func (n *node) asNumber() (float64, bool) {
	v, ok := n.scalar.(json.Number)
	if !ok {
		return 0, false
	}
	f, err := v.Float64()
	return f, err == nil
}

// show は JSON の字のまま（文字列は引用符なし・配列と色と vec2 は要素を並べる）。
func (n *node) show() string {
	if n.leaf {
		if n.scalar == nil {
			return "null"
		}
		return fmt.Sprint(n.scalar)
	}
	parts := make([]string, len(n.keys))
	for i, k := range n.keys {
		parts[i] = n.kids[k].show()
	}
	return strings.Join(parts, ", ")
}

// resource は project.json の editor.resources の 1 つ。
type resource struct {
	Pattern string `json:"pattern"`
	Schema  string `json:"schema"`
	Role    string `json:"role"`
}

// Docs はゲームの Doc と schema を引く口。
type Docs struct {
	root      string
	resources []resource
	cache     map[string]*node
	errs      map[string]error
}

// LoadDocs は root の project.json を読む。
func LoadDocs(root string) (*Docs, error) {
	b, err := os.ReadFile(filepath.Join(root, "project.json"))
	if err != nil {
		return nil, err
	}
	var p struct {
		Editor struct {
			Resources []resource `json:"resources"`
		} `json:"editor"`
	}
	if err := json.Unmarshal(b, &p); err != nil {
		return nil, fmt.Errorf("project.json を読めない: %w", err)
	}
	return &Docs{root: root, resources: p.Editor.Resources, cache: map[string]*node{}, errs: map[string]error{}}, nil
}

func (d *Docs) load(rel string) (*node, error) {
	if n, ok := d.cache[rel]; ok {
		return n, d.errs[rel]
	}
	var n *node
	b, err := os.ReadFile(filepath.Join(d.root, filepath.FromSlash(rel)))
	if err == nil {
		n, err = parseNode(b)
	}
	d.cache[rel], d.errs[rel] = n, err
	return n, err
}

// schemaOf は Doc の道に当たる登録の schema。
func (d *Docs) schemaOf(doc string) string {
	for _, r := range d.resources {
		if ok, _ := path.Match(r.Pattern, doc); ok && r.Schema != "" {
			return r.Schema
		}
	}
	return ""
}

// field は Doc の欄 1 つの、今の値と見出し。
type field struct {
	label, value string
	line         int  // Doc の中の行。書いていない欄は 0
	isDefault    bool // Doc に無く、schema の default を出した
}

// lookup は Doc の欄を引く。err は人に見せる 1 句。
func (d *Docs) lookup(doc, key string) (field, error) {
	schemaPath := d.schemaOf(doc)
	if schemaPath == "" {
		return field{}, fmt.Errorf("%s は project.json の editor.resources に無い（pattern と schema の組を足す）", doc)
	}
	schema, err := d.load(schemaPath)
	if err != nil {
		return field{}, fmt.Errorf("schema を読めない: %v", err)
	}
	body, err := d.load(doc)
	if err != nil {
		return field{}, fmt.Errorf("Doc を読めない: %v", err)
	}
	decl := &node{kids: map[string]*node{"kind": {scalar: "record", leaf: true}, "fields": schema.kid("sections")}}
	at := body
	for _, seg := range strings.Split(key, ".") {
		row := at
		at = at.kid(seg)
		// list の行と catalog・map の鍵は、schema では 1 段に数えない。
		if k := decl.text("kind"); k == "list" || k == "catalog" || k == "map" {
			if at == nil {
				return field{}, fmt.Errorf("%s の %s に行 %s が無い%s", doc, key, seg, row.nearKeys(seg))
			}
			decl = &node{kids: map[string]*node{"fields": decl.kid("fields"), "label": decl.kid("label")}}
			continue
		}
		next := decl.kid("fields").kid(seg)
		if next == nil {
			return field{}, fmt.Errorf("%s に欄 %s が無い", schemaPath, key)
		}
		decl = next
	}
	f := field{label: decl.text("label")}
	if f.label == "" {
		f.label = key
	}
	if at == nil {
		def := decl.kid("default")
		if def == nil {
			return field{}, fmt.Errorf("%s に欄 %s が無く、%s にも default が無い", doc, key, schemaPath)
		}
		f.value, f.isDefault = def.show(), true
		return f, nil
	}
	f.value, f.line = at.show(), at.line
	return f, checkValue(decl, at, key)
}

// checkValue は、ゲームが捨てて既定値で続ける値（型の違い・範囲の外）を断る。
func checkValue(decl, v *node, key string) error {
	want := ""
	switch decl.text("type") {
	case "text", "string":
		if _, ok := v.scalar.(string); !ok {
			want = "字"
		}
	case "bool":
		if _, ok := v.scalar.(bool); !ok {
			want = "true か false"
		}
	case "float":
		if _, ok := v.asNumber(); !ok {
			want = "数"
		}
	case "int":
		if _, ok := v.asNumber(); !ok || strings.ContainsAny(v.show(), ".eE") {
			want = "整数"
		}
	}
	if want != "" {
		return fmt.Errorf("%s の値 %s が%sでない（ゲームは既定値で動く）", key, v.show(), want)
	}
	x, ok := v.asNumber()
	if !ok {
		return nil
	}
	if lo, ok := decl.number("min"); ok && x < lo {
		return fmt.Errorf("%s の値 %s が schema の min %v より小さい（ゲームは既定値で動く）", key, v.show(), lo)
	}
	if hi, ok := decl.number("max"); ok && x > hi {
		return fmt.Errorf("%s の値 %s が schema の max %v より大きい（ゲームは既定値で動く）", key, v.show(), hi)
	}
	return nil
}

// fieldKeys は登録された schema ごとの欄（record の中は a.b・list と catalog は 1 つの欄に数える）。
func (d *Docs) fieldKeys(schemaPath string) []string {
	schema, err := d.load(schemaPath)
	if err != nil {
		return nil
	}
	var out []string
	var walk func(prefix string, fields *node)
	walk = func(prefix string, fields *node) {
		if fields == nil {
			return
		}
		for _, k := range fields.keys {
			if f := fields.kids[k]; f.text("kind") == "record" {
				walk(prefix+k+".", f.kid("fields"))
			} else {
				out = append(out, prefix+k)
			}
		}
	}
	walk("", schema.kid("sections"))
	return out
}
