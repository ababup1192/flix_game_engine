package shape

import (
	"encoding/json"
	"fmt"
	"math"
	"reflect"
	"regexp"
	"sort"
	"strings"

	"github.com/ababup1192/flix_game_engine/go/internal/suggest"
)

// Issue は誤りか注意の 1 件。Path は parts[3].radius のような場所。
type Issue struct {
	Path string `json:"path"`
	Msg  string `json:"msg"`
}

func (i Issue) String() string { return i.Path + ": " + i.Msg }

// Checked は検査の結果。Doc は既定値を埋め、誤りのある部品を除いた後の物。
type Checked struct {
	Doc      map[string]any
	Errors   []Issue
	Warnings []Issue
}

// Schema は docs/shape.schema.json を読んだ物。検査と既定値の埋めに使う JSON Schema の一部だけを解く
// （type・properties・required・allOf・oneOf・$ref・enum・const・minimum・maximum・exclusiveMinimum・
// pattern・items・minItems・maxItems・additionalProperties・default）。
type Schema struct {
	root map[string]any
	defs map[string]any
}

// LoadSchema は schema の JSON を読む。
func LoadSchema(raw []byte) (*Schema, error) {
	var root map[string]any
	if err := json.Unmarshal(raw, &root); err != nil {
		return nil, fmt.Errorf("shape.schema.json が読めない: %w", err)
	}
	defs, _ := root["definitions"].(map[string]any)
	return &Schema{root: root, defs: defs}, nil
}

type checker struct {
	s        *Schema
	errors   []Issue
	warnings []Issue
}

// Check は doc を検査し、既定値を埋めた写しを返す（doc は変えない）。
// 誤りのある部品は列から除く（残りの部品は組める）。
func (s *Schema) Check(doc any) Checked {
	c := &checker{s: s}
	out, _ := c.walk(s.root, deepCopy(doc), "")
	m, _ := out.(map[string]any)
	if m == nil {
		m = map[string]any{}
	}
	return Checked{Doc: m, Errors: c.errors, Warnings: c.warnings}
}

func (c *checker) fail(path, msg string) { c.errors = append(c.errors, Issue{pathOr(path), msg}) }

func (c *checker) note(path, msg string) { c.warnings = append(c.warnings, Issue{pathOr(path), msg}) }

func pathOr(p string) string {
	if p == "" {
		return "doc"
	}
	return p
}

// resolve は $ref を辿り、$ref の隣に書いた欄（default・description）を上に重ねる。
func (c *checker) resolve(node map[string]any) map[string]any {
	ref, ok := node["$ref"].(string)
	if !ok {
		return node
	}
	target, _ := c.s.defs[strings.TrimPrefix(ref, "#/definitions/")].(map[string]any)
	out := map[string]any{}
	for k, v := range c.resolve(target) {
		out[k] = v
	}
	for k, v := range node {
		if k != "$ref" {
			out[k] = v
		}
	}
	return out
}

// isPart は誤りがあった時に列から除く単位（部品）か。
func isPart(node map[string]any) bool {
	ref, _ := node["$ref"].(string)
	return ref == "#/definitions/part"
}

func (c *checker) walk(raw map[string]any, v any, path string) (any, bool) {
	node := c.resolve(raw)
	if branches, ok := node["oneOf"].([]any); ok {
		b := c.pick(branches, v)
		if b == nil {
			c.fail(path, c.noBranchMsg(node, branches, v))
			return v, false
		}
		return c.walk(b, v, path)
	}
	if !c.checkType(node, v, path) || !c.checkValue(node, v, path) {
		return v, false
	}
	switch x := v.(type) {
	case []any:
		return c.walkArray(node, x, path)
	case map[string]any:
		return c.walkObject(node, x, path)
	}
	return v, true
}

// pick は oneOf の枝のうち、型・要る欄・const が合う最初の物（順に意味がある: repeat の along と count など）。
func (c *checker) pick(branches []any, v any) map[string]any {
	for _, b := range branches {
		raw, _ := b.(map[string]any)
		if c.matches(c.resolve(raw), v) {
			return raw
		}
	}
	return nil
}

func (c *checker) matches(node map[string]any, v any) bool {
	if sub, ok := node["oneOf"].([]any); ok {
		return c.pick(sub, v) != nil
	}
	if !typeOK(node["type"], v) {
		return false
	}
	m, isObj := v.(map[string]any)
	if !isObj {
		return true
	}
	// const の欄（type・kind）を持つ枝はそれだけで選ぶ。ほかの要る欄が欠けていても、その枝の中で「要る」と言うため
	consts := 0
	for k, p := range c.props(node) {
		pm, _ := p.(map[string]any)
		if want, ok := pm["const"]; ok {
			consts++
			if !reflect.DeepEqual(m[k], want) {
				return false
			}
		}
	}
	if consts > 0 {
		return true
	}
	for _, r := range asStrings(node["required"]) {
		if _, has := m[r]; !has {
			return false
		}
	}
	return true
}

// noBranchMsg は oneOf のどれにも合わない時の文。type や kind のような const で分かれる時は名前を挙げる。
func (c *checker) noBranchMsg(node map[string]any, branches []any, v any) string {
	if m, ok := v.(map[string]any); ok {
		for _, key := range []string{"type", "kind"} {
			names := c.constNames(branches, key)
			if len(names) == 0 {
				continue
			}
			got, has := m[key]
			if !has {
				return fmt.Sprintf("'%s' が要る（%s）", key, strings.Join(names, " / "))
			}
			s := fmt.Sprint(got)
			return fmt.Sprintf("%s '%s' は無い%s", key, s, suggest.Hint(s, names))
		}
	}
	desc, _ := node["description"].(string)
	return "形が違う: " + desc
}

func (c *checker) constNames(branches []any, key string) []string {
	var names []string
	for _, b := range branches {
		raw, _ := b.(map[string]any)
		pm, _ := c.props(c.resolve(raw))[key].(map[string]any)
		if s, ok := pm["const"].(string); ok {
			names = append(names, s)
		}
	}
	return names
}

// props は properties を allOf の分まで重ねた物（自分の欄が後で勝つ）。
func (c *checker) props(node map[string]any) map[string]any {
	out := map[string]any{}
	for _, sub := range asList(node["allOf"]) {
		raw, _ := sub.(map[string]any)
		for k, v := range c.props(c.resolve(raw)) {
			out[k] = v
		}
	}
	if own, ok := node["properties"].(map[string]any); ok {
		for k, v := range own {
			out[k] = v
		}
	}
	return out
}

func (c *checker) required(node map[string]any) []string {
	req := asStrings(node["required"])
	for _, sub := range asList(node["allOf"]) {
		raw, _ := sub.(map[string]any)
		req = append(req, c.required(c.resolve(raw))...)
	}
	return req
}

func (c *checker) checkType(node map[string]any, v any, path string) bool {
	t, has := node["type"]
	if !has || typeOK(t, v) {
		return true
	}
	c.fail(path, fmt.Sprintf("%s にする: %s", typeWord(t), short(v)))
	return false
}

func (c *checker) checkValue(node map[string]any, v any, path string) bool {
	if want, ok := node["const"]; ok && !reflect.DeepEqual(v, want) {
		c.fail(path, fmt.Sprintf("%v にする", want))
		return false
	}
	if enum, ok := node["enum"].([]any); ok && !contains(enum, v) {
		c.fail(path, fmt.Sprintf("'%v' は選べない（%s）", v, joinAny(enum)))
		return false
	}
	if s, ok := v.(string); ok {
		if pat, ok := node["pattern"].(string); ok && !regexp.MustCompile(pat).MatchString(s) {
			c.fail(path, fmt.Sprintf("'%s' は形が違う（%s）", s, pat))
			return false
		}
	}
	f, isNum := v.(float64)
	if !isNum {
		return true
	}
	if lo, ok := node["minimum"].(float64); ok && f < lo {
		c.fail(path, fmt.Sprintf("%v は %v 以上にする", f, lo))
		return false
	}
	if lo, ok := node["exclusiveMinimum"].(float64); ok && f <= lo {
		c.fail(path, fmt.Sprintf("%v は %v より大きくする", f, lo))
		return false
	}
	if hi, ok := node["maximum"].(float64); ok && f > hi {
		c.fail(path, fmt.Sprintf("%v は %v 以下にする", f, hi))
		return false
	}
	return true
}

func (c *checker) walkArray(node map[string]any, x []any, path string) (any, bool) {
	if n, ok := node["minItems"].(float64); ok && float64(len(x)) < n {
		c.fail(path, fmt.Sprintf("%v 個以上並べる（今 %d 個）", n, len(x)))
		return x, false
	}
	if n, ok := node["maxItems"].(float64); ok && float64(len(x)) > n {
		c.fail(path, fmt.Sprintf("%v 個まで（今 %d 個）", n, len(x)))
		return x, false
	}
	item, _ := node["items"].(map[string]any)
	if item == nil {
		return x, true
	}
	out := make([]any, 0, len(x))
	ok := true
	for i, e := range x {
		got, good := c.walk(item, e, fmt.Sprintf("%s[%d]", path, i))
		switch {
		case good:
			out = append(out, got)
		case isPart(item):
			// 誤りのある部品は除き、ほかの部品は組む
		default:
			ok = false
			out = append(out, got)
		}
	}
	return out, ok
}

func (c *checker) walkObject(node map[string]any, x map[string]any, path string) (any, bool) {
	props := c.props(node)
	ok := true
	for _, r := range c.required(node) {
		if _, has := x[r]; !has {
			c.fail(join(path, r), "要る")
			ok = false
		}
	}
	addl, _ := node["additionalProperties"].(map[string]any)
	for _, k := range sortedKeys(x) {
		if k == "note" {
			continue
		}
		p, known := props[k].(map[string]any)
		switch {
		case known:
			got, good := c.walk(p, x[k], join(path, k))
			x[k] = got
			ok = ok && good
		case addl != nil:
			got, good := c.walk(addl, x[k], join(path, k))
			if !good && isPart(addl) {
				delete(x, k)
				continue
			}
			x[k] = got
			ok = ok && good
		case len(props) > 0:
			c.note(join(path, k), "知らない欄を読み飛ばした"+suggest.Hint(k, sortedKeys(props)))
		}
	}
	if ok {
		c.fillDefaults(props, x, path)
	}
	return x, ok
}

// fillDefaults は書いていない欄へ default を入れ、入れた値の中の default も埋める（tower.roof の {} など）。
func (c *checker) fillDefaults(props map[string]any, x map[string]any, path string) {
	for _, k := range sortedKeys(props) {
		if _, has := x[k]; has {
			continue
		}
		p, _ := props[k].(map[string]any)
		def, ok := c.resolve(p)["default"]
		if !ok {
			continue
		}
		got, _ := c.walk(p, deepCopy(def), join(path, k))
		x[k] = got
	}
}

func join(path, k string) string {
	if path == "" {
		return k
	}
	return path + "." + k
}

func typeOK(t any, v any) bool {
	switch tt := t.(type) {
	case nil:
		return true
	case string:
		return typeIs(tt, v)
	case []any:
		for _, e := range tt {
			if s, ok := e.(string); ok && typeIs(s, v) {
				return true
			}
		}
	}
	return false
}

func typeIs(t string, v any) bool {
	switch t {
	case "object":
		_, ok := v.(map[string]any)
		return ok
	case "array":
		_, ok := v.([]any)
		return ok
	case "string":
		_, ok := v.(string)
		return ok
	case "boolean":
		_, ok := v.(bool)
		return ok
	case "number":
		_, ok := v.(float64)
		return ok
	case "integer":
		f, ok := v.(float64)
		return ok && f == math.Trunc(f)
	}
	return false
}

var typeWords = map[string]string{"object": "{…}", "array": "列", "string": "文字", "boolean": "true か false", "number": "数", "integer": "整数"}

func typeWord(t any) string {
	if s, ok := t.(string); ok {
		return typeWords[s]
	}
	var ws []string
	for _, e := range asList(t) {
		if s, ok := e.(string); ok {
			ws = append(ws, typeWords[s])
		}
	}
	return strings.Join(ws, " か ")
}

func short(v any) string {
	b, _ := json.Marshal(v)
	s := string(b)
	if len(s) > 40 {
		s = s[:40] + "…"
	}
	return s
}

func contains(xs []any, v any) bool {
	for _, x := range xs {
		if reflect.DeepEqual(x, v) {
			return true
		}
	}
	return false
}

func joinAny(xs []any) string {
	var ss []string
	for _, x := range xs {
		ss = append(ss, fmt.Sprint(x))
	}
	return strings.Join(ss, " / ")
}

func asList(v any) []any {
	l, _ := v.([]any)
	return l
}

func asStrings(v any) []string {
	var out []string
	for _, e := range asList(v) {
		if s, ok := e.(string); ok {
			out = append(out, s)
		}
	}
	return out
}

func sortedKeys(m map[string]any) []string {
	keys := make([]string, 0, len(m))
	for k := range m {
		keys = append(keys, k)
	}
	sort.Strings(keys)
	return keys
}

func deepCopy(v any) any {
	switch x := v.(type) {
	case map[string]any:
		m := make(map[string]any, len(x))
		for k, e := range x {
			m[k] = deepCopy(e)
		}
		return m
	case []any:
		l := make([]any, len(x))
		for i, e := range x {
			l[i] = deepCopy(e)
		}
		return l
	}
	return v
}
