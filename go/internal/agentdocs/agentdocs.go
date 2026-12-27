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
// Split は共通の節を分けて出来た節（agents-pack/guide/ の中）で、全部の形（ModeFull）では共通と同じに必ず載せる。
// Topic は節を持つ分野の名前（空なら ID）。3d-material のように 1 つの分野を複数の節に分けた時に使う。
type Section struct {
	ID        string
	Heading   string
	Always    bool
	OnRequest bool
	Split     bool
	Topic     string
}

// Owner は節を持つ分野（topics の名前）。
func (s Section) Owner() string {
	if s.Topic != "" {
		return s.Topic
	}
	return s.ID
}

// Sections は早見表の節の決まった一覧（AGENTS.core.md の `### <Heading>` と同じ並び）。
var Sections = []Section{
	{ID: "core", Heading: "共通", Always: true},
	// 共通を分けて出来た節（plans/agent-docs-diet.md の 2.3）。共通の核には毎回の 10 行ほどだけが残る。
	{ID: "ui", Heading: "重なり・UI・字の窓", Split: true},
	{ID: "look2d", Heading: "2D の絵の道具・後がけ", Split: true},
	{ID: "time-audio", Heading: "時刻表・時計・音", Split: true},
	{ID: "input-platform", Heading: "入力・窓・機種", Split: true},
	{ID: "test-flow", Heading: "テスト・flow・記録と再生・セーブ", Split: true},
	{ID: "perf2d", Heading: "2D の重さ・物理", Split: true},
	{ID: "talk", Heading: "会話（Yarn）", Split: true},
	{ID: "check", Heading: "確かめの道具", Split: true},
	{ID: "plugin", Heading: "部品（Plugin）を足す", Split: true},
	{ID: "procgen", Heading: "自動生成（プロシージャル）", OnRequest: true},
	{ID: "3d", Heading: "3D"},
	{ID: "3d-material", Heading: "3D の材質・水・glb の絵", Topic: "3d"},
	{ID: "3d-walk", Heading: "3D の一人称・当たり・Ray", Topic: "3d"},
	{ID: "3d-shape", Heading: "3D の形を JSON で作る", Topic: "3d"},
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
	// Mode は AGENTS.md に載せる早見表の形（ModeIndex・ModeTopic・ModeFull。空は full と同じ）。
	Mode string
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

// AGENTS.md に載せる早見表の形（agentDocs.mode・環境変数 FGE_AGENTS_DOC_MODE）。
//
//	index … 共通の核だけ載せ、ほかの節は目次（1 節 1 行）にして bin/fge guide で引かせる（既定）
//	topic … index に、そのゲームの分野の節の行も載せる
//	full  … 共通を分けた節も含め、前と同じに共通とそのゲームの分野の節を全部載せる
//
// 空の Mode は full と同じ（Choose が決めた時だけ index が入る）。guide/ の無い古い engine の core は常に full。
const (
	ModeIndex = "index"
	ModeTopic = "topic"
	ModeFull  = "full"
)

// Includes は節を AGENTS.md に本文として載せるか。載せない節は目次の 1 行になる。
func (c Choice) Includes(s Section) bool {
	switch c.Mode {
	case ModeIndex:
		return s.Always
	case ModeTopic:
		return s.Always || c.Has(s.Owner())
	}
	return s.Always || s.Split || c.Has(s.Owner())
}

// Stamp は AGENTS.md の見出しのコメントに書く字（全部の分野で full の時は空・見出しを前と 1 字も変えない）。
func (c Choice) Stamp() string {
	var parts []string
	if !c.All {
		parts = append(parts, "topics="+strings.Join(c.Topics, ","))
	}
	if c.Mode == ModeIndex || c.Mode == ModeTopic {
		parts = append(parts, "mode="+c.Mode)
	}
	return strings.Join(parts, " ")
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
// WhyNot: encoding/json で読まない — 古い版のテンプレートの project.json は __W__ のような産む前の字を持ち、JSON として読めない。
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

var (
	agentDocsBlockRe = regexp.MustCompile(`"agentDocs"\s*:\s*\{([^{}]*)\}`)
	modeRe           = regexp.MustCompile(`"mode"\s*:\s*"([a-z]*)"`)
)

// ProjectMode は project.json の agentDocs.mode（無ければ空）。
func ProjectMode(game string) string {
	b, err := os.ReadFile(filepath.Join(game, "project.json"))
	if err != nil {
		return ""
	}
	m := agentDocsBlockRe.FindSubmatch(b)
	if m == nil {
		return ""
	}
	if mm := modeRe.FindSubmatch(m[1]); mm != nil {
		return string(mm[1])
	}
	return ""
}

var versionLineRe = regexp.MustCompile(`(?m)^(\s*)"version"\s*:\s*[0-9]+\s*,\s*\n`)

// WithTopics は project.json の字の agentDocs.topics を topics に替える（無ければ "version" の行の次に 1 行足す）。
// WhyNot: JSON として読んで書き直さない — 古い版は産む前の字（__W__）を持ち、鍵の並びと // の注記を人が読む順で残したい。
func WithTopics(projectJSON string, topics []string) (string, error) {
	quoted := make([]string, len(topics))
	for i, t := range topics {
		quoted[i] = `"` + t + `"`
	}
	mode := ""
	if loc := agentDocsWholeRe.FindStringIndex(projectJSON); loc != nil {
		// 前から書いてある mode は消さない（topics だけを替える）。
		if mm := modeRe.FindStringSubmatch(projectJSON[loc[0]:loc[1]]); mm != nil {
			mode = `, "mode": "` + mm[1] + `"`
		}
	}
	value := `"agentDocs": { "topics": [` + strings.Join(quoted, ", ") + `]` + mode + ` }`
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
	c := chooseTopics(game, engine)
	c.Mode = ChooseMode(game)
	return c
}

// ChooseMode は早見表の形を決める。環境変数 FGE_AGENTS_DOC_MODE（agent-eval の比べ用）→ project.json の agentDocs.mode → index。
// 知らない名前は読み飛ばす。
func ChooseMode(game string) string {
	for _, v := range []string{os.Getenv("FGE_AGENTS_DOC_MODE"), ProjectMode(game)} {
		switch v {
		case ModeIndex, ModeTopic, ModeFull:
			return v
		}
	}
	return ModeIndex
}

func chooseTopics(game, engine string) Choice {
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
	{".shape.json", "3d", "shape.json"},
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
		if strings.HasPrefix(name, "__NAME__") || strings.HasPrefix(name, starterName+".") || (top && residue.matches(p, name)) {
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

// starterName は engine の game-starter が持つ既定の名前（古い版は __NAME__ の字）。make new-game が新しい名前へ置き換える。
const starterName = "mygame"

// residueSet は engine の game-starter の assets/<既定の名前>.<残り> の中身（既定の名前のまま）。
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
		if !ok {
			rest, ok = strings.CutPrefix(e.Name(), starterName+".")
		}
		if !ok || e.IsDir() {
			continue
		}
		if b, err := os.ReadFile(filepath.Join(dir, e.Name())); err == nil {
			set[rest] = b
		}
	}
	return set
}

// matches は assets/<名前>.<残り> が、既定の名前（古い版は __NAME__）を <名前> に戻した雛形と中身が同じか。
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
		want := bytes.ReplaceAll(bytes.ReplaceAll(tpl, []byte("__NAME__"), []byte(stem)), []byte(starterName), []byte(stem))
		return bytes.Equal(b, want)
	}
	return false
}
