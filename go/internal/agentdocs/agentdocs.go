// Package agentdocs はゲームの分野（topics）を決め、早見表（agents-pack/AGENTS.core.md）を分野の節に分ける。
//
// 分野の決め方は plans/agent-docs-by-game-kind.md の 2 節:
//  1. project.json の "agentDocs": {"topics": [...]}（["all"] は全部）
//  2. 無ければ素材の目印で自動に決める（Detect）
//  3. 描き方の目印（3d・2d-pixel・2d-smooth・novel）が 1 つも無ければ全部（読み過ぎは誤りにならず、見落としの方が高い）
//
// sync-agents（配る）・status（目印が増えた 1 行）・guide（外した節を引く）・agent-eval（お題を選ぶ）が同じ物を使う。
package agentdocs

import (
	"bytes"
	"fmt"
	"io/fs"
	"os"
	"path/filepath"
	"regexp"
	"sort"
	"strings"
)

// Section は早見表の節 1 つ。Always は分野によらず載せる節、OnRequest は topics に名前を書いた時だけ載せる節。
type Section struct {
	ID        string
	Heading   string
	Always    bool
	OnRequest bool
}

// Sections は早見表の節の決まった一覧（AGENTS.core.md の `### <Heading>` と同じ並び）。
var Sections = []Section{
	{ID: "core", Heading: "共通", Always: true},
	{ID: "3d", Heading: "3D"},
	// 3D の重さとヒントの行は毎日は引かないので、3d のゲームにも載せず guide 3d-perf で引く（計画の段 3）。
	{ID: "3d-perf", Heading: "3D の重さ（引いて使う）", OnRequest: true},
	{ID: "web", Heading: "ブラウザ版"},
	{ID: "novel", Heading: "ノベル"},
	{ID: "2d-pixel", Heading: "2D ドット絵"},
	{ID: "web-publish", Heading: "ブラウザ版の公開", OnRequest: true},
	{ID: "tools", Heading: "道具（引いて使う）", OnRequest: true},
}

// Names は project.json の topics に書ける名前（"all" のほか）。2d-smooth は節を持たない（描き方の目印だけ）。
var Names = []string{"3d", "3d-perf", "2d-pixel", "2d-smooth", "novel", "web", "web-publish", "tools"}

// drawing は「描き方の目印」。どれも当たらなければ自動の判定は全部に倒す。
var drawing = map[string]bool{"3d": true, "2d-pixel": true, "2d-smooth": true, "novel": true}

// All は topics の「全部」。
const All = "all"

// Choice は決まった分野。
type Choice struct {
	All    bool
	Topics []string // Names の並び。All の時は空
	// Source は何で決めたか（"project.json"・"自動の判定"・"目印が無いので全部"）。
	Source string
	// Unknown は project.json に書かれた知らない名前（読み飛ばす）。
	Unknown  []string
	Detected Detection
}

// Has は分野 id を載せるか。
func (c Choice) Has(id string) bool {
	if c.All {
		return true
	}
	for _, t := range c.Topics {
		if t == id {
			return true
		}
	}
	return false
}

// Includes は節を AGENTS.md に載せるか。
func (c Choice) Includes(s Section) bool {
	return s.Always || c.Has(s.ID)
}

// Stamp は AGENTS.md の見出しのコメントに書く字（全部の時は空・見出しを前と 1 字も変えない）。
func (c Choice) Stamp() string {
	if c.All {
		return ""
	}
	return "topics=" + strings.Join(c.Topics, ",")
}

// Label は人へ見せる分野の並び。
func (c Choice) Label() string {
	if c.All {
		return "全部"
	}
	if len(c.Topics) == 0 {
		return "共通だけ"
	}
	return strings.Join(c.Topics, "・")
}

var (
	agentDocsRe = regexp.MustCompile(`"agentDocs"\s*:\s*\{[^{}]*?"topics"\s*:\s*\[([^\]]*)\]`)
	quotedRe    = regexp.MustCompile(`"([^"]*)"`)
	stampRe     = regexp.MustCompile(`topics=([a-z0-9,\-]*)`)
)

// ProjectTopics は project.json の agentDocs.topics を返す。書いていなければ ok=false。
// WhyNot: encoding/json で読まない — game-starter の project.json は __W__ のような産む前の字を持ち、JSON として読めない。
func ProjectTopics(game string) (topics []string, ok bool) {
	b, err := os.ReadFile(filepath.Join(game, "project.json"))
	if err != nil {
		return nil, false
	}
	m := agentDocsRe.FindSubmatch(b)
	if m == nil {
		return nil, false
	}
	for _, q := range quotedRe.FindAllSubmatch(m[1], -1) {
		if s := strings.TrimSpace(string(q[1])); s != "" {
			topics = append(topics, s)
		}
	}
	return topics, true
}

// ParseTopicsFlag は `--topics 3d,web` の字を読む。知らない名前は誤り（産む時に気づけるように）。
func ParseTopicsFlag(s string) ([]string, error) {
	var out []string
	for _, t := range strings.Split(s, ",") {
		t = strings.TrimSpace(t)
		if t == "" {
			continue
		}
		if t != All && !isName(t) {
			return nil, fmt.Errorf("分野 %q は読めません（書けるのは %s・%s）", t, strings.Join(Names, " "), All)
		}
		out = append(out, t)
	}
	if len(out) == 0 {
		return nil, fmt.Errorf("分野が空です（例 --topics 3d,web）")
	}
	return out, nil
}

var versionLineRe = regexp.MustCompile(`(?m)^(\s*)"version"\s*:\s*[0-9]+\s*,\s*\n`)

// WithTopics は project.json の字の agentDocs.topics を topics に替える（無ければ "version" の行の次に 1 行足す）。
// WhyNot: JSON として読んで書き直さない — 産む前の字（__W__）を持ち、鍵の並びと // の注記を人が読む順で残したい。
func WithTopics(projectJSON string, topics []string) (string, error) {
	quoted := make([]string, len(topics))
	for i, t := range topics {
		quoted[i] = `"` + t + `"`
	}
	value := `"agentDocs": { "topics": [` + strings.Join(quoted, ", ") + `] }`
	if loc := agentDocsWholeRe.FindStringIndex(projectJSON); loc != nil {
		return projectJSON[:loc[0]] + value + projectJSON[loc[1]:], nil
	}
	m := versionLineRe.FindStringSubmatchIndex(projectJSON)
	if m == nil {
		return "", fmt.Errorf("project.json に \"version\" の行が無く、agentDocs を足す所が決まりません")
	}
	indent := projectJSON[m[2]:m[3]]
	return projectJSON[:m[1]] + indent + value + ",\n" + projectJSON[m[1]:], nil
}

var agentDocsWholeRe = regexp.MustCompile(`"agentDocs"\s*:\s*\{[^{}]*\}`)

// Choose は game の分野を決める。engine は雛形の残りを見分けるのに使う（空なら見分けない）。
func Choose(game, engine string) Choice {
	det := Detect(game, engine)
	if given, ok := ProjectTopics(game); ok {
		c := Choice{Source: "project.json", Detected: det}
		known := map[string]bool{}
		for _, t := range given {
			switch {
			case t == All:
				c.All = true
			case isName(t):
				known[t] = true
			default:
				c.Unknown = append(c.Unknown, t)
			}
		}
		if !c.All {
			c.Topics = ordered(known)
		}
		return c
	}
	hasDrawing := false
	for t := range det {
		if drawing[t] {
			hasDrawing = true
		}
	}
	if !hasDrawing {
		return Choice{All: true, Source: "目印が無いので全部", Detected: det}
	}
	set := map[string]bool{}
	for t := range det {
		set[t] = true
	}
	return Choice{Topics: ordered(set), Source: "自動の判定", Detected: det}
}

func isName(t string) bool {
	for _, n := range Names {
		if n == t {
			return true
		}
	}
	return false
}

func ordered(set map[string]bool) []string {
	var out []string
	for _, n := range Names {
		if set[n] {
			out = append(out, n)
		}
	}
	return out
}

// StampTopics は AGENTS.md の頭の字から topics= を読む。無ければ全部（Studio から産んだ・分野を分ける前の版で配った AGENTS.md）。
func StampTopics(head string) Choice {
	m := stampRe.FindStringSubmatch(head)
	if m == nil {
		return Choice{All: true}
	}
	set := map[string]bool{}
	for _, t := range strings.Split(m[1], ",") {
		if t != "" {
			set[t] = true
		}
	}
	return Choice{Topics: ordered(set)}
}

// Detection は分野 → 目印の種類 → 数。
type Detection map[string]map[string]int

// Count は分野の目印の数。
func (d Detection) Count(topic string) int {
	n := 0
	for _, c := range d[topic] {
		n += c
	}
	return n
}

// Counts は分野 → 目印の数（ledger に残す形）。
func (d Detection) Counts() map[string]int {
	out := map[string]int{}
	for t := range d {
		out[t] = d.Count(t)
	}
	return out
}

// Describe は「glb 3 個・Scene3d. の字 1 個」の形。
func (d Detection) Describe(topic string) string {
	var kinds []string
	for k := range d[topic] {
		kinds = append(kinds, k)
	}
	sort.Strings(kinds)
	var parts []string
	for _, k := range kinds {
		parts = append(parts, fmt.Sprintf("%s %d 個", k, d[topic][k]))
	}
	return strings.Join(parts, "・")
}

func (d Detection) add(topic, kind string) {
	if d[topic] == nil {
		d[topic] = map[string]int{}
	}
	d[topic][kind]++
}

// assetMarks は assets/ の下のファイル名の末尾 → 分野と表に出す種類。
var assetMarks = []struct{ suffix, topic, kind string }{
	{".glb", "3d", "glb"},
	{".gltf", "3d", "gltf"},
	{".bbmodel", "3d", "bbmodel"},
	{".look.json", "3d", "look.json"},
	{".post.json", "3d", "post.json"},
	{".sprite.json", "2d-pixel", "sprite.json"},
	{".pxsrc.json", "2d-pixel", "pxsrc.json"},
	{".anim.json", "2d-pixel", "anim.json"},
	{".shader.json", "2d-smooth", "shader.json"},
	{".fx.json", "2d-smooth", "fx.json"},
}

var novelJSONRe = regexp.MustCompile(`\.novel[^/]*\.json$`)

// Detect は game の素材から分野の目印を数える。
// WhyNot: *.yarn を目印にしない — RPG の会話や 3D の人物の台詞でも使い、ノベルだけの物ではない。
// WhyNot: Scene3d. の字を refactor の索引で引かない — SessionStart の中で、索引が古い・無い時の扱いが要らないように字があるかだけを見る。
func Detect(game, engine string) Detection {
	d := Detection{}
	assets := filepath.Join(game, "assets")
	residue := starterResidue(engine)
	_ = filepath.WalkDir(assets, func(p string, e fs.DirEntry, err error) error {
		if err != nil {
			return nil
		}
		rel, _ := filepath.Rel(assets, p)
		rel = filepath.ToSlash(rel)
		if rel == "." {
			return nil
		}
		top := !strings.Contains(rel, "/")
		if top && strings.HasPrefix(e.Name(), "novel") {
			d.add("novel", "assets/novel*")
			if e.IsDir() {
				return fs.SkipDir
			}
			return nil
		}
		if e.IsDir() {
			return nil
		}
		name := e.Name()
		if strings.HasPrefix(name, "__NAME__") || (top && residue.matches(p, name)) {
			return nil
		}
		if novelJSONRe.MatchString(name) {
			d.add("novel", "novel の json")
			return nil
		}
		for _, m := range assetMarks {
			if strings.HasSuffix(name, m.suffix) {
				d.add(m.topic, m.kind)
				break
			}
		}
		return nil
	})
	_ = filepath.WalkDir(filepath.Join(game, "src"), func(p string, e fs.DirEntry, err error) error {
		if err != nil || e.IsDir() || !strings.HasSuffix(e.Name(), ".flix") {
			return nil
		}
		if b, err := os.ReadFile(p); err == nil && bytes.Contains(b, []byte("Scene3d.")) {
			d.add("3d", "Scene3d. の字の .flix")
		}
		return nil
	})
	if st, err := os.Stat(filepath.Join(game, "web")); err == nil && st.IsDir() {
		d.add("web", "web/")
	}
	return d
}

// residueSet は engine の game-starter の assets/__NAME__.<残り> の中身（__NAME__ のまま）。
type residueSet map[string][]byte

// starterResidue は雛形の残りを見分ける表を作る。engine が空・読めなければ空（目印に数える側へ倒れる）。
func starterResidue(engine string) residueSet {
	set := residueSet{}
	if engine == "" {
		return set
	}
	dir := filepath.Join(engine, "templates", "game-starter", "assets")
	entries, err := os.ReadDir(dir)
	if err != nil {
		return set
	}
	for _, e := range entries {
		rest, ok := strings.CutPrefix(e.Name(), "__NAME__.")
		if !ok || e.IsDir() {
			continue
		}
		if b, err := os.ReadFile(filepath.Join(dir, e.Name())); err == nil {
			set[rest] = b
		}
	}
	return set
}

// matches は assets/<名前>.<残り> が、__NAME__ を <名前> に戻した雛形と中身が同じか。
func (r residueSet) matches(path, name string) bool {
	for rest, tpl := range r {
		stem, ok := strings.CutSuffix(name, "."+rest)
		if !ok || stem == "" {
			continue
		}
		b, err := os.ReadFile(path)
		if err != nil {
			return false
		}
		return bytes.Equal(b, bytes.ReplaceAll(tpl, []byte("__NAME__"), []byte(stem)))
	}
	return false
}
