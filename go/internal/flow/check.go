package flow

// flow（e2e/<名前>.flow）を JVM なしで読む check。決まりと文面は engine_world/src/Flow/Parse.flix と同じ
// （片方だけ直さない —— testdata/flow/ の例を両方のテストが読む）。名前の一覧はゲームが書き出した e2e/vocab.json。

import (
	"encoding/base64"
	"encoding/json"
	"fmt"
	"os"
	"strconv"
	"strings"

	"github.com/ababup1192/flix_game_engine/go/internal/suggest"
)

// Vocab は e2e/vocab.json（Flow.vocabJson が書く）。
type Vocab struct {
	Verbs    []string            `json:"verbs"`
	Settings []string            `json:"settings"`
	Options  map[string][]string `json:"options"`
	Roles    []string            `json:"roles"`
	Probes   []struct {
		Name string `json:"name"`
		Kind string `json:"kind"`
		Doc  string `json:"doc"`
	} `json:"probes"`
	Drives []struct {
		Name string `json:"name"`
	} `json:"drives"`
	Starts []struct {
		Name string `json:"name"`
	} `json:"starts"`
	Keys        []string `json:"keys"`
	Ready       bool     `json:"ready"`
	Replies     bool     `json:"replies"`
	Fingerprint bool     `json:"fingerprint"`
	SaveLoad    bool     `json:"saveLoad"`
	Walker      bool     `json:"walker"`
	Places      []string `json:"places"`
	Points      []string `json:"points"`
}

// LoadVocab は vocab.json を読む。
func LoadVocab(path string) (Vocab, error) {
	var v Vocab
	data, err := os.ReadFile(path)
	if err != nil {
		return v, err
	}
	if err := json.Unmarshal(data, &v); err != nil {
		return v, fmt.Errorf("%s を読めない: %w", path, err)
	}
	return v, nil
}

// Problem は読めない行（Number は 1 から。0 = ファイルそのもの）。
type Problem struct {
	File   string
	Number int
	Text   string
	Why    string
}

// ProblemsText は Flow.Parse.problemsText と同じ形。
func ProblemsText(ps []Problem) string {
	var b strings.Builder
	for i, p := range ps {
		if i > 0 {
			b.WriteString("\n")
		}
		fmt.Fprintf(&b, "%s:%d: %s", p.File, p.Number, p.Why)
		if p.Text != "" {
			b.WriteString("\n    " + p.Text)
		}
	}
	return b.String()
}

// CheckFile は path を読んで、読めない行を全部返す（run の先も同じフォルダから読む）。steps は読めた手の数。
// notes は止めない知らせ（walker を宣言したゲームで、長さつきの hold が続く推測航法の並び）。
func CheckFile(v Vocab, path string) (problems []Problem, steps int, notes []Problem) {
	data, err := os.ReadFile(path)
	if err != nil {
		return []Problem{{File: path, Why: fmt.Sprintf("%s を読めない（%v）", path, err)}}, 0, nil
	}
	c := &checker{vocab: v}
	for _, point := range v.Points {
		if why := pointNameProblem(v, point); why != "" {
			c.problems = append(c.problems, Problem{File: path,
				Why: fmt.Sprintf("表の点 '%s' は%s。App.withFlow の points の名前を替える", point, why)})
		}
	}
	c.lines(path, string(data), 0)
	c.problems = append(c.problems, c.lonelyMarks()...)
	if len(c.problems) == 0 && c.steps == 0 {
		c.problems = append(c.problems, Problem{Why: "手が 1 つも無い"})
	}
	return c.problems, c.steps, c.notes
}

// pointNameProblem は表の点の名前が台本で点として読めない・ほかの対象と取り違える理由（無ければ空）。
func pointNameProblem(v Vocab, point string) string {
	switch {
	case contains(v.Roles, point):
		return "役と同じ名前（どちらを押すか決まらない）"
	case containsFold(v.Keys, point):
		return "キーと同じ名前（どちらを押すか決まらない）"
	case strings.HasPrefix(point, "ui:"):
		return "ui: で始まる（画面の部品の指し方と重なる）"
	case strings.ContainsAny(point, ", \t"):
		return "カンマか空白入り（台本に 1 語で書けない）"
	}
	return ""
}

// deadReckoningRun は推測航法の知らせを出す、続いた長さつきの hold の行の数。
const deadReckoningRun = 3

type checker struct {
	vocab    Vocab
	problems []Problem
	notes    []Problem
	steps    int
	holds    int
	// marks は読んだ in_ / out_ の名前（in_ の @N は除く）。片割れを JVM の前に落とすために持つ。
	marks []markRef
}

type markRef struct {
	name   string
	opens  bool
	file   string
	number int
}

// noteHold は長さつきの hold の続きを数え、deadReckoningRun 行目で 1 度だけ知らせる。
func (c *checker) noteHold(file string, number int, words []string) {
	timed := len(words) >= 3 && words[0] == "hold" && isSpanWord(words[2])
	if !timed {
		c.holds = 0
		return
	}
	c.holds++
	if c.vocab.Walker && c.holds == deadReckoningRun {
		c.notes = append(c.notes, Problem{File: file, Number: number,
			Why: "長さつきの hold が続いている。歩く速さの Doc を直すとずれるので、場所へは walk <場所> で歩かせる"})
	}
}

func (c *checker) lines(file, text string, depth int) {
	for i, raw := range strings.Split(text, "\n") {
		body := trimASCII(stripComment(strings.TrimRight(raw, "\r")))
		if body == "" {
			continue
		}
		problem := func(why string) {
			c.problems = append(c.problems, Problem{File: file, Number: i + 1, Text: body, Why: why})
		}
		words := asciiFields(body)
		if words[0] == "run" {
			if len(words) != 2 {
				problem("run は 'run <名前>.flow'")
				continue
			}
			path := siblingOf(file, words[1])
			if depth >= 8 {
				problem("run が 8 段より深い（自分を呼んでいないか）")
				continue
			}
			inner, err := os.ReadFile(path)
			if err != nil {
				problem(fmt.Sprintf("run の先 %s を読めない: %s を読めない", path, path))
				continue
			}
			c.lines(path, string(inner), depth+1)
			continue
		}
		c.noteHold(file, i+1, words)
		isStep, why := c.line(depth, words)
		if why == "" && words[0] == "mark" && len(words) == 2 {
			c.noteMark(file, i+1, words[1])
		}
		if why != "" {
			problem(why)
		} else if isStep {
			c.steps++
		}
	}
}

func siblingOf(file, name string) string {
	if i := strings.LastIndex(file, "/"); i >= 0 {
		return file[:i] + "/" + name
	}
	return name
}

func stripComment(line string) string {
	if i := strings.Index(line, "#"); i >= 0 {
		return line[:i]
	}
	return line
}

func number(text string) (float64, string) {
	f, err := strconv.ParseFloat(text, 64)
	if err != nil {
		return 0, fmt.Sprintf("'%s' は数でない", text)
	}
	return f, ""
}

// line は 1 行を確かめる: 手なら true・設定なら false・読めなければ理由。
func (c *checker) line(depth int, w []string) (bool, string) {
	v := c.vocab
	verb := w[0]
	n := len(w)
	switch {
	case verb == "fps" && n == 2:
		_, why := number(w[1])
		return false, why
	case verb == "fps":
		return false, "fps は 'fps <数>'"
	case verb == "ready" && n == 2:
		switch w[1] {
		case "on":
			if v.Ready {
				return false, ""
			}
			return false, "ready on はゲームが ready を宣言していない（App.withFlow の ready）"
		case "off":
			return false, ""
		default:
			return false, fmt.Sprintf("ready は on か off（'%s'）", w[1])
		}
	case verb == "start" && n >= 2:
		if depth > 0 {
			return true, "run の先では start を書かない（始まりは呼ぶ側で）"
		}
		if why := nameIn("始まり", w[1], v.startNames()); why != "" {
			return true, why
		}
		return true, argsAndFiles(w[2:])
	case verb == "tap" && n >= 2, verb == "release" && n >= 2:
		if why := c.target(w[1]); why != "" {
			return true, why
		}
		return true, opts(v, w[2:])
	case verb == "hold" && n >= 2:
		if why := c.target(w[1]); why != "" {
			return true, why
		}
		rest := w[2:]
		if len(rest) > 0 && isSpanWord(rest[0]) {
			rest = rest[1:]
		}
		return true, opts(v, rest)
	case verb == "drag" && n >= 4 && w[2] == "to":
		rest := w[4:]
		pace := ""
		if len(rest) >= 2 && rest[0] == "over" {
			pace, rest = span(rest[1]), rest[2:]
		} else if len(rest) >= 2 && rest[0] == "speed" {
			speed, why := number(rest[1])
			if why == "" && speed <= 0 {
				why = "speed は正の数（px/秒）"
			}
			pace, rest = why, rest[2:]
		}
		if pace == "" && (contains(rest, "over") || contains(rest, "speed")) {
			pace = "over と speed はどちらか一方"
		}
		for _, why := range []string{c.pointTarget(w[1]), c.pointTarget(w[3]), pace} {
			if why != "" {
				return true, why
			}
		}
		return true, opts(v, rest)
	case verb == "drag":
		return true, "drag は 'drag <点> to <点> [over <長さ>|speed <px/秒>] [mouse=…]'（点は x,y・ui:名前・表の点）"
	case verb == "move" && n >= 2:
		rest := w[2:]
		pace := ""
		if len(rest) >= 2 && rest[0] == "over" {
			pace, rest = span(rest[1]), rest[2:]
		}
		for _, why := range []string{c.pointTarget(w[1]), pace} {
			if why != "" {
				return true, why
			}
		}
		return true, opts(v, rest)
	case verb == "move":
		return true, "move は 'move <点> [over <長さ>]'（点は x,y・ui:名前・表の点）"
	case verb == "wait" && n >= 2:
		if why := span(w[1]); why != "" {
			return true, why
		}
		return true, opts(v, w[2:])
	case verb == "until" && n == 4 && w[2] == "max":
		if why := c.expr(w[1]); why != "" {
			return true, why
		}
		_, why := number(w[3])
		return true, why
	case verb == "until":
		return true, "until は 'until <問い> max <秒>'（max は必須）"
	case verb == "drive" && n == 6 && w[2] == "until" && w[4] == "max":
		if why := nameIn("操作", w[1], v.driveNames()); why != "" {
			return true, why
		}
		if why := c.expr(w[3]); why != "" {
			return true, why
		}
		_, why := number(w[5])
		return true, why
	case verb == "drive":
		return true, "drive は 'drive <操作> until <問い> max <秒>'（max は必須）"
	case verb == "expect" && n == 2:
		return true, c.expr(w[1])
	case verb == "expect":
		return true, "expect は 'expect <問い>'"
	case verb == "mark" && n == 2:
		return true, c.mark(w[1])
	case verb == "mark":
		return true, "mark は 'mark <名前>'"
	case verb == "reload" && n >= 2:
		for _, word := range w[2:] {
			if !strings.HasPrefix(word, "+") {
				return true, "reload の後ろはファイル（+パス=b64:…）だけ"
			}
		}
		return true, argsAndFiles(w[2:])
	case verb == "request" && n >= 2:
		return true, argsAndFiles(w[2:])
	case verb == "close" && n == 1:
		return true, ""
	case verb == "saveload" && n == 1:
		if v.SaveLoad {
			return true, ""
		}
		return true, "saveload はゲームの flow の表（App.withFlow）に saveRoundTrip が無い（宣言済みなら make flow-vocab）"
	case verb == "walk" && n >= 2, verb == "face" && n >= 2:
		return true, placeStep(v, verb, w[1], w[2:])
	case verb == "rewind" && n == 2:
		if k, err := strconv.Atoi(w[1]); err != nil || k < 0 {
			return true, "rewind は 'rewind <フレーム数>'"
		}
		return true, ""
	case verb == "idle" && n == 2:
		return true, fmt.Sprintf("idle は無い。'wait %sf' と書く（N フレーム何も触らない）", w[1])
	case verb == "press" && n == 2:
		return true, fmt.Sprintf("press は無い。'tap %s' と書く", w[1])
	}
	if allowed, ok := v.Options[verb]; ok && n == 2 {
		if len(allowed) == 0 || contains(allowed, w[1]) {
			return false, ""
		}
		return false, fmt.Sprintf("設定 %s の値 '%s' は無い%s", verb, w[1], suggest.Hint(w[1], allowed))
	}
	known := append(append(append([]string{}, v.Verbs...), v.Settings...), v.optionNames()...)
	if contains(known, verb) {
		return true, fmt.Sprintf("'%s' の書き方が違う", verb)
	}
	return true, fmt.Sprintf("手 '%s' は無い%s", verb, suggest.Hint(verb, known))
}

// placeStep は walk・face の場所と max（書かなくてよい）を確かめる（Flow.Parse.placeStep と同じ文面）。
func placeStep(v Vocab, verb, place string, rest []string) string {
	if !v.Walker {
		return fmt.Sprintf("%s はゲームの flow の表（App.withFlow）に walker が無い（宣言済みなら make flow-vocab）", verb)
	}
	switch {
	case len(rest) == 0:
		return nameIn("場所", place, v.Places)
	case len(rest) == 2 && rest[0] == "max":
		if why := nameIn("場所", place, v.Places); why != "" {
			return why
		}
		_, why := number(rest[1])
		return why
	}
	return fmt.Sprintf("%s は '%s <場所> [max <秒>]'", verb, verb)
}

func nameIn(kind, name string, known []string) string {
	if contains(known, name) {
		return ""
	}
	return fmt.Sprintf("%s '%s' は無い%s", kind, name, suggest.Hint(name, known))
}

func isSpanWord(word string) bool {
	return !strings.Contains(word, "=") && span(word) == ""
}

func span(text string) string {
	if strings.HasSuffix(text, "f") {
		if _, err := strconv.Atoi(strings.TrimSuffix(text, "f")); err != nil {
			return fmt.Sprintf("'%s' はフレーム数でない（30f のように）", text)
		}
		return ""
	}
	if _, why := number(text); why != "" {
		return fmt.Sprintf("長さ '%s' は秒（0.5）かフレーム数（30f）", text)
	}
	return ""
}

func (c *checker) target(text string) string {
	v := c.vocab
	if contains(v.Roles, text) {
		return ""
	}
	if strings.HasPrefix(text, "ui:") {
		if text == "ui:" {
			return "ui: の後ろに部品の名前を書く（ui:slot3・一覧の行は ui:名前/番号）"
		}
		return ""
	}
	if contains(v.Points, text) {
		return ""
	}
	parts := strings.Split(text, ",")
	if len(parts) == 2 {
		if _, err := strconv.ParseFloat(parts[0], 64); err == nil {
			if _, why := number(parts[1]); why != "" {
				return why
			}
			return ""
		}
	}
	if keySet(v, text) == "" {
		return ""
	}
	return fmt.Sprintf("役かキー '%s' は無い%s", text, suggest.Hint(text, append(append(append([]string{}, v.Roles...), v.Points...), v.Keys...)))
}

// pointTarget は drag と move の端を確かめる（Flow.Parse.pointTargetOf と同じ。キーと役は指せない）。
func (c *checker) pointTarget(text string) string {
	v := c.vocab
	isRole := contains(v.Roles, text)
	if !isRole && ((strings.HasPrefix(text, "ui:") && text != "ui:") || contains(v.Points, text)) {
		return ""
	}
	if parts := strings.Split(text, ","); !isRole && len(parts) == 2 {
		_, first := number(parts[0])
		_, second := number(parts[1])
		if first == "" && second == "" {
			return ""
		}
	}
	return fmt.Sprintf("点 '%s' は無い（x,y・ui:名前・表の点）%s", text, suggest.Hint(text, v.Points))
}

func keySet(v Vocab, text string) string {
	if text == "-" {
		return ""
	}
	for _, name := range strings.Split(text, ",") {
		if !containsFold(v.Keys, name) {
			return fmt.Sprintf("キー '%s' は無い", name)
		}
	}
	return ""
}

// mouseButtonSet は mouse= と click= の値（left,right,middle の列か -）を確かめる（engine の Flow.Parse.mouseButtonSet と同じ語）。
func mouseButtonSet(text string) string {
	if text == "-" {
		return ""
	}
	for _, name := range strings.Split(text, ",") {
		switch name {
		case "left", "right", "middle":
		default:
			return fmt.Sprintf("マウスのボタン '%s' は無い（left・right・middle）", name)
		}
	}
	return ""
}

func opts(v Vocab, words []string) string {
	known := []string{"ns=", "dt=", "at=", "look=", "mouse", "mouse=", "wheel=", "pad", "lstick=", "rstick=", "keys=", "new=", "click", "click=", "moved", "focus=", "padkind="}
	for _, word := range words {
		switch {
		case word == "mouse", word == "pad", word == "click", word == "noclick", word == "moved", word == "still":
		case strings.HasPrefix(word, "ns="):
			for _, part := range strings.Split(strings.TrimPrefix(word, "ns="), ",") {
				if _, err := strconv.ParseInt(part, 10, 64); err != nil {
					return fmt.Sprintf("ns= はナノ秒の整数の列（'%s'）", part)
				}
			}
		case strings.HasPrefix(word, "dt="):
			if _, why := number(strings.TrimPrefix(word, "dt=")); why != "" {
				return why
			}
		case strings.HasPrefix(word, "wheel="):
			if _, why := number(strings.TrimPrefix(word, "wheel=")); why != "" {
				return why
			}
		case strings.HasPrefix(word, "mouse="), strings.HasPrefix(word, "click="):
			if why := mouseButtonSet(word[strings.Index(word, "=")+1:]); why != "" {
				return why
			}
		case strings.HasPrefix(word, "keys="), strings.HasPrefix(word, "new="):
			value := word[strings.Index(word, "=")+1:]
			if why := keySet(v, value); why != "" {
				return why
			}
		case strings.HasPrefix(word, "focus="):
			if value := strings.TrimPrefix(word, "focus="); value != "0" && value != "1" {
				return fmt.Sprintf("focus は focus=1（フォーカスあり）か focus=0（'%s'）", value)
			}
		case strings.HasPrefix(word, "padkind="):
			switch value := strings.TrimPrefix(word, "padkind="); value {
			case "generic", "steam", "unknown":
			default:
				return fmt.Sprintf("padkind は generic・steam・unknown（'%s'）", value)
			}
		case strings.HasPrefix(word, "at="), strings.HasPrefix(word, "look="), strings.HasPrefix(word, "lstick="), strings.HasPrefix(word, "rstick="):
			name := word[:strings.Index(word, "=")]
			xy := strings.Split(word[len(name)+1:], ",")
			if len(xy) != 2 {
				switch name {
				case "look":
					return "look は look=dx,dy"
				case "lstick", "rstick":
					return name + " は " + name + "=x,y"
				}
				return "at は at=x,y"
			}
			for _, part := range xy {
				if _, why := number(part); why != "" {
					return why
				}
			}
		default:
			return fmt.Sprintf("付け足し '%s' は無い%s", word, suggest.Hint(word, known))
		}
	}
	return ""
}

// expr は問いの式を確かめる（Flow.Parse.exprOf と同じ順: & → ! → 比べ → 真偽の名前）。
func (c *checker) expr(text string) string {
	if i := strings.Index(text, "&"); i >= 0 {
		if why := c.expr(text[:i]); why != "" {
			return why
		}
		return c.expr(text[i+1:])
	}
	if strings.HasPrefix(text, "!") {
		return c.expr(text[1:])
	}
	if name, op, value, ok := splitCompare(text); ok {
		kind, why := c.kind(name)
		if why != "" {
			return why
		}
		switch kind {
		case "num":
			if _, why := number(value); why != "" {
				return fmt.Sprintf("数の問い %s と比べる値 '%s' が数でない", name, value)
			}
		case "text":
			if op != "=" && op != "!=" {
				return fmt.Sprintf("文字の問い %s は = か != で比べる", name)
			}
			if name == "near" && c.vocab.Walker && value != "-" {
				return nameIn("場所", value, c.vocab.Places)
			}
		case "flag":
			return fmt.Sprintf("真偽の問い %s は比べずに書く（%s か !%s）", name, name, name)
		}
		return ""
	}
	kind, why := c.kind(text)
	if why != "" {
		return why
	}
	if kind != "flag" {
		return fmt.Sprintf("問い %s は真偽でない。比べて書く（%s=… / %s>=…）", text, text, text)
	}
	return ""
}

func (c *checker) kind(name string) (string, string) {
	v := c.vocab
	if name == "fp" && v.Fingerprint {
		return "text", ""
	}
	if name == "world" {
		return "text", ""
	}
	if name == "near" && v.Walker {
		return "text", ""
	}
	var known []string
	for _, p := range v.Probes {
		if p.Name == name {
			return p.Kind, ""
		}
		known = append(known, p.Name)
	}
	if v.Fingerprint {
		known = append(known, "fp")
	}
	known = append(known, "world")
	if v.Walker {
		known = append(known, "near")
	}
	return "", fmt.Sprintf("問い '%s' は無い%s", name, suggest.Hint(name, known))
}

// splitCompare は "lines>=4" を (名前, 記号, 値) に分ける。一番前の記号（同じ位置なら長い方）。
func splitCompare(text string) (string, string, string, bool) {
	best, bestSymbol := -1, ""
	for _, symbol := range []string{"<=", ">=", "!=", "<", ">", "="} {
		if i := strings.Index(text, symbol); i >= 0 {
			if best < 0 || i*10-len(symbol) < best*10-len(bestSymbol) {
				best, bestSymbol = i, symbol
			}
		}
	}
	if best < 0 {
		return "", "", "", false
	}
	return text[:best], bestSymbol, text[best+len(bestSymbol):], true
}

func argsAndFiles(words []string) string {
	for _, word := range words {
		if strings.HasPrefix(word, "+") {
			body := word[1:]
			i := strings.Index(body, "=")
			if i <= 0 {
				return "ファイルは +パス=b64:中身 か +パス=missing"
			}
			if value := body[i+1:]; value != "missing" {
				if why := decoded(value); why != "" {
					return why
				}
			}
			continue
		}
		i := strings.Index(word, "=")
		if i <= 0 {
			return fmt.Sprintf("引数 '%s' は key=value で書く", word)
		}
		if why := decoded(word[i+1:]); why != "" {
			return why
		}
	}
	return ""
}

func decoded(value string) string {
	if strings.HasPrefix(value, "b64:") {
		body := strings.TrimPrefix(value, "b64:")
		// Java の Base64 の読み手は末尾の = を省いてもよい（Flow.base64Decode と同じに受ける）。
		_, err := base64.StdEncoding.DecodeString(body)
		if err != nil {
			_, err = base64.RawStdEncoding.DecodeString(strings.TrimRight(body, "="))
		}
		if err != nil {
			return "b64: の中身を戻せない"
		}
	}
	return ""
}

func (v Vocab) startNames() []string {
	var out []string
	for _, s := range v.Starts {
		out = append(out, s.Name)
	}
	return out
}

func (v Vocab) driveNames() []string {
	var out []string
	for _, d := range v.Drives {
		out = append(out, d.Name)
	}
	return out
}

func (v Vocab) optionNames() []string {
	var out []string
	for name := range v.Options {
		out = append(out, name)
	}
	return out
}

func contains(xs []string, x string) bool {
	for _, y := range xs {
		if y == x {
			return true
		}
	}
	return false
}

func containsFold(xs []string, x string) bool {
	for _, y := range xs {
		if strings.EqualFold(y, x) {
			return true
		}
	}
	return false
}

// asciiFields は ASCII の空白（空白・タブ）だけで語に分ける（Flix の String.words と同じ。全角の空白では分けない）。
func asciiFields(text string) []string {
	return strings.FieldsFunc(text, func(r rune) bool { return r == ' ' || r == '\t' || r == '\f' || r == '\v' })
}

// trimASCII は前後の ASCII の空白と制御文字を落とす（Flix の String.trim = Java の trim と同じ）。
func trimASCII(text string) string {
	return strings.TrimFunc(text, func(r rune) bool { return r <= ' ' })
}

// mark は in_<名前>@N の N（2 以上の整数）と、out_ に @ を書けないことを確かめる（Flow.Cut.segmentsOf と同じ文面）。
func (c *checker) mark(name string) string {
	if rest, ok := strings.CutPrefix(name, "in_"); ok {
		_, why := splitSpeed(rest)
		return why
	}
	if rest, ok := strings.CutPrefix(name, "out_"); ok && strings.Contains(rest, "@") {
		return fmt.Sprintf("out_%s に @ は書けない（倍速は in_ 側）", rest)
	}
	return ""
}

// splitSpeed は in_ の後ろ（walk か walk@4）を名前と理由に分ける。
func splitSpeed(rest string) (string, string) {
	parts := strings.Split(rest, "@")
	switch len(parts) {
	case 1:
		return rest, ""
	case 2:
		if k, err := strconv.Atoi(parts[1]); err == nil && k >= 2 {
			return parts[0], ""
		}
		return "", fmt.Sprintf("in_%s の倍速は 2 以上の整数", rest)
	}
	return "", fmt.Sprintf("in_%s の @ は 1 つだけ", rest)
}

// noteMark は読めた mark が in_ / out_ なら名前を覚える（組の確かめは lonelyMarks）。
func (c *checker) noteMark(file string, number int, name string) {
	if rest, ok := strings.CutPrefix(name, "in_"); ok {
		if base, why := splitSpeed(rest); why == "" {
			c.marks = append(c.marks, markRef{name: base, opens: true, file: file, number: number})
		}
	} else if rest, ok := strings.CutPrefix(name, "out_"); ok && !strings.Contains(rest, "@") {
		c.marks = append(c.marks, markRef{name: rest, file: file, number: number})
	}
}

// lonelyMarks は in_ と out_ の片割れだけの mark を返す（組が 0 は全体 1 区間なので問題にしない）。
func (c *checker) lonelyMarks() []Problem {
	opened, closed := map[string]bool{}, map[string]bool{}
	for _, m := range c.marks {
		if m.opens {
			opened[m.name] = true
		} else {
			closed[m.name] = true
		}
	}
	var out []Problem
	for _, m := range c.marks {
		if m.opens && !closed[m.name] {
			out = append(out, Problem{File: m.file, Number: m.number, Text: "mark in_" + m.name, Why: "対の無い印 in_" + m.name + "（out_" + m.name + " が無い）"})
		}
		if !m.opens && !opened[m.name] {
			out = append(out, Problem{File: m.file, Number: m.number, Text: "mark out_" + m.name, Why: "対の無い印 out_" + m.name + "（in_" + m.name + " が無い）"})
		}
	}
	return out
}
