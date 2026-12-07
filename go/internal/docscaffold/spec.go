// Package docscaffold は bin/fge doc new の本体。欄の表から Doc の .flix（src/doc/<Name>Doc.flix）を 1 回だけ書き、
// Res へ足す 3 行を差し込む。JSON と schema は書かない（それは DocSpec.writeMissingDocs と writeSchemas の仕事で、Go は java を起こさない）。
package docscaffold

import (
	"fmt"
	"math"
	"regexp"
	"strconv"
	"strings"
)

// Field は表の 1 行（key:type=default[min,max]@label）。Default は Flix の式に直した後の字。
type Field struct {
	Key      string
	Type     string
	Default  string
	HasRange bool
	Min, Max float64
	Label    string
}

// 型名は DocField の関数名と同じ。choice・record・group は enum や nameOf が要るので手書き。
var fieldTypes = map[string]string{
	"text":     "String",
	"textList": "List[String]",
	"int":      "Int32",
	"float":    "Float64",
	"bool":     "Bool",
	"hex":      "Color",
	"rgb":      "Color",
	"vec2":     "Vec2.Vec2",
}

var rangeTypes = map[string]bool{"int": true, "float": true, "rgb": true, "vec2": true}

var (
	identPat = regexp.MustCompile(`^[a-z][A-Za-z0-9]*$`)
	namePat  = regexp.MustCompile(`^[A-Za-z][A-Za-z0-9]*$`)
	hexPat   = regexp.MustCompile(`^#?[0-9a-fA-F]{6}$`)
)

// reserved は bin/lint-rules/flix-reserved.json の words の写し。踏むと Flix は型検査が終わらなくなるので、
// ゲームの側（その JSON を配らない）でも止める。食い違いは reserved_test.go が engine の木で見る。
var reserved = toSet("alias and as case catch checked_cast checked_ecast choose def discard eff else ematch enum false fix forA forM forall force foreach from handler if import inject instance into lazy let match mod mut new not null open_variant open_variant_as or par pquery project psolve pub query redef region restrictable run rvadd rvand rvnot rvsub sealed select solve spawn static struct throw trait true try type unchecked_cast unsafe use where with xor xvar yield")

func toSet(words string) map[string]bool {
	m := map[string]bool{}
	for _, w := range strings.Fields(words) {
		m[w] = true
	}
	return m
}

// ParseFields は欄の表を読む。重複 key・default の型違い・範囲外はここで止める。
func ParseFields(args []string) ([]Field, error) {
	if len(args) == 0 {
		return nil, fmt.Errorf("欄が 1 つもありません")
	}
	var out []Field
	seen := map[string]bool{}
	for _, a := range args {
		f, err := parseField(a)
		if err != nil {
			return nil, fmt.Errorf("%q: %v", a, err)
		}
		if seen[f.Key] {
			return nil, fmt.Errorf("%q: key %s が重複しています", a, f.Key)
		}
		seen[f.Key] = true
		out = append(out, f)
	}
	return out, nil
}

func parseField(arg string) (Field, error) {
	key, rest, ok := strings.Cut(arg, ":")
	if !ok {
		return Field{}, fmt.Errorf("形は key:型[=default][[min,max]][@label]")
	}
	if !identPat.MatchString(key) {
		return Field{}, fmt.Errorf("key %q は小文字で始まる英数字（lowerCamel）にしてください", key)
	}
	if reserved[key] {
		return Field{}, fmt.Errorf("key %q は Flix の予約語です（型検査が終わらなくなる）。別の名前に", key)
	}
	typ := leadingWord(rest)
	if _, ok := fieldTypes[typ]; !ok {
		return Field{}, fmt.Errorf("型 %q は使えません（text・textList・int・float・bool・hex・rgb・vec2。choice・record・group は手書き）", typ)
	}
	f := Field{Key: key, Type: typ}
	rest = rest[len(typ):]
	raw, hasDefault := "", false
	if strings.HasPrefix(rest, "=") {
		hasDefault = true
		var err error
		if raw, rest, err = readDefault(rest[1:]); err != nil {
			return Field{}, err
		}
	}
	var err error
	if rest, err = f.readRange(rest); err != nil {
		return Field{}, err
	}
	if strings.HasPrefix(rest, "@") {
		f.Label, rest = rest[1:], ""
	}
	if rest != "" {
		return Field{}, fmt.Errorf("%q を読めません（default の後は [min,max] と @label だけ）", rest)
	}
	if f.Default, err = f.normalizeDefault(raw, hasDefault); err != nil {
		return Field{}, err
	}
	return f, f.checkRange(raw, hasDefault)
}

func leadingWord(s string) string {
	i := 0
	for i < len(s) && (s[i] >= 'a' && s[i] <= 'z' || s[i] >= 'A' && s[i] <= 'Z' || s[i] >= '0' && s[i] <= '9') {
		i++
	}
	return s[:i]
}

// readDefault は "…"（\" と \\ が使える）か、[ と @ の手前までの字を読む。
func readDefault(s string) (string, string, error) {
	if !strings.HasPrefix(s, `"`) {
		i := strings.IndexAny(s, "[@")
		if i < 0 {
			return s, "", nil
		}
		return s[:i], s[i:], nil
	}
	var b strings.Builder
	for i := 1; i < len(s); i++ {
		switch {
		case s[i] == '\\' && i+1 < len(s):
			i++
			b.WriteByte(s[i])
		case s[i] == '"':
			return b.String(), s[i+1:], nil
		default:
			b.WriteByte(s[i])
		}
	}
	return "", "", fmt.Errorf("default の \" が閉じていません")
}

func (f *Field) readRange(s string) (string, error) {
	if !strings.HasPrefix(s, "[") {
		return s, nil
	}
	end := strings.Index(s, "]")
	if end < 0 {
		return "", fmt.Errorf("範囲の ] が閉じていません")
	}
	if !rangeTypes[f.Type] {
		return "", fmt.Errorf("型 %s に範囲 [min,max] は付けられません（数のある欄だけ）", f.Type)
	}
	lo, hi, ok := strings.Cut(s[1:end], ",")
	if !ok {
		return "", fmt.Errorf("範囲は [min,max]")
	}
	var err1, err2 error
	f.Min, err1 = parseNumber(lo)
	f.Max, err2 = parseNumber(hi)
	if err1 != nil || err2 != nil {
		return "", fmt.Errorf("範囲 [%s] は数で書いてください", s[1:end])
	}
	if f.Min > f.Max {
		return "", fmt.Errorf("範囲の min %s が max %s より大きい", lo, hi)
	}
	f.HasRange = true
	return s[end+1:], nil
}

func parseNumber(s string) (float64, error) {
	v, err := strconv.ParseFloat(strings.TrimSpace(s), 64)
	if err != nil || math.IsNaN(v) || math.IsInf(v, 0) {
		return 0, fmt.Errorf("数ではありません: %q", s)
	}
	return v, nil
}

// numbers は default の数値（int は小数なし・float 系は実数）。範囲の照らしに使う。
func (f Field) numbers(raw string) ([]float64, error) {
	switch f.Type {
	case "int":
		n, err := strconv.ParseInt(strings.TrimSpace(raw), 10, 32)
		if err != nil {
			return nil, fmt.Errorf("int の default %q は整数（Int32）で書いてください", raw)
		}
		return []float64{float64(n)}, nil
	case "float":
		v, err := parseNumber(raw)
		return []float64{v}, wrapNum(f.Type, raw, err)
	}
	want := map[string]int{"rgb": 3, "vec2": 2}[f.Type]
	parts := strings.Split(raw, ",")
	if len(parts) != want {
		return nil, fmt.Errorf("%s の default %q は %d つの数をカンマで区切ってください", f.Type, raw, want)
	}
	var vs []float64
	for _, p := range parts {
		v, err := parseNumber(p)
		if err != nil {
			return nil, wrapNum(f.Type, raw, err)
		}
		vs = append(vs, v)
	}
	return vs, nil
}

func wrapNum(typ, raw string, err error) error {
	if err != nil {
		return fmt.Errorf("%s の default %q は数で書いてください", typ, raw)
	}
	return nil
}

func (f Field) checkRange(raw string, hasDefault bool) error {
	if !f.HasRange || !hasDefault {
		return nil
	}
	vs, err := f.numbers(raw)
	if err != nil {
		return err
	}
	for _, v := range vs {
		if v < f.Min || v > f.Max {
			return fmt.Errorf("default %s が範囲 [%s,%s] の外です", raw, num(f.Min), num(f.Max))
		}
	}
	return nil
}

// normalizeDefault は default を Flix の式にする。省いた時は型ごとの空の値。
func (f Field) normalizeDefault(raw string, has bool) (string, error) {
	switch f.Type {
	case "text":
		return quote(raw), nil
	case "textList":
		return listExpr(raw), nil
	case "bool":
		if !has {
			return "false", nil
		}
		if raw != "true" && raw != "false" {
			return "", fmt.Errorf("bool の default %q は true か false", raw)
		}
		return raw, nil
	case "hex":
		if !has {
			return `hex("#ffffff")`, nil
		}
		if !hexPat.MatchString(raw) {
			return "", fmt.Errorf("hex の default %q は #rrggbb の形で", raw)
		}
		return "hex(" + quote("#"+strings.ToLower(strings.TrimPrefix(raw, "#"))) + ")", nil
	}
	if !has {
		raw = map[string]string{"int": "0", "float": "0", "rgb": "1,1,1", "vec2": "0,0"}[f.Type]
	}
	vs, err := f.numbers(raw)
	if err != nil {
		return "", err
	}
	switch f.Type {
	case "int":
		return strconv.Itoa(int(vs[0])), nil
	case "float":
		return num(vs[0]), nil
	case "rgb":
		return fmt.Sprintf("Color.rgb(%s, %s, %s)", num(vs[0]), num(vs[1]), num(vs[2])), nil
	}
	return fmt.Sprintf("Vec2.v2(%s, %s)", num(vs[0]), num(vs[1])), nil
}

// num は Flix の Float64 リテラル（小数点が要る）。
func num(v float64) string {
	s := strconv.FormatFloat(v, 'f', -1, 64)
	if !strings.Contains(s, ".") {
		s += ".0"
	}
	return s
}

// quote は Flix の文字列リテラル。$ は補間の始まりなので外す。
func quote(s string) string {
	r := strings.NewReplacer(`\`, `\\`, `"`, `\"`, "$", `\$`, "\n", `\n`, "\t", `\t`)
	return `"` + r.Replace(s) + `"`
}

// listExpr は ; で区切った字を Flix の List 式にする。
func listExpr(raw string) string {
	var items []string
	for _, p := range strings.Split(raw, ";") {
		if p = strings.TrimSpace(p); p != "" {
			items = append(items, quote(p))
		}
	}
	if len(items) == 0 {
		return "Nil"
	}
	return strings.Join(items, " :: ") + " :: Nil"
}
