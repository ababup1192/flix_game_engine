package doclookup

// 規約データ (bin/lint-rules/docsearch.json と docsearch-synonyms.json) の読み込み。

import (
	"encoding/json"
	"fmt"
	"os"
	"path/filepath"
	"reflect"
	"regexp"
	"strings"
)

var (
	// RulesPath は索引と並べ方の規約の置き場（engine の根からの相対）。
	RulesPath = filepath.Join("bin", "lint-rules", "docsearch.json")
	// SynonymsPath は synonym の表の置き場（engine の根からの相対）。
	SynonymsPath = filepath.Join("bin", "lint-rules", "docsearch-synonyms.json")
)

// Kind は索引の 1 件の種類。JSON の sources[].kind はこの 7 つだけ。
type Kind string

const (
	KindGuide  Kind = "guide"
	KindModule Kind = "module"
	KindAPI    Kind = "api"
	KindDoc    Kind = "doc"
	KindSkill  Kind = "skill"
	KindSrc    Kind = "src"
	KindStdlib Kind = "stdlib"
)

var knownKinds = map[Kind]bool{KindGuide: true, KindModule: true, KindAPI: true, KindDoc: true, KindSkill: true, KindSrc: true, KindStdlib: true}

// Source は索引に入れる物 1 つ（glob・walk・jar のちょうど 1 つで場所を言う）。
type Source struct {
	Kind        Kind     `json:"kind"`
	Glob        string   `json:"glob"`
	Walk        string   `json:"walk"`
	Jar         string   `json:"jar"`
	Prefix      string   `json:"prefix"`
	Skip        []string `json:"skip"`
	Suffix      string   `json:"suffix"`
	Root        string   `json:"root"`
	Boost       float64  `json:"boost"`
	ShippedOnly bool     `json:"shippedOnly"`
}

// Messages は出力の字。{名前} は呼ぶ側が埋める。
type Messages struct {
	Usage       *string `json:"usage"`
	Weak        *string `json:"weak"`
	None        *string `json:"none"`
	SeeAlso     *string `json:"seeAlso"`
	SkillHint   *string `json:"skillHint"`
	SectionHint *string `json:"sectionHint"`
	More        *string `json:"more"`
	NoShipList  *string `json:"noShipList"`
	APIGroup    *string `json:"apiGroup"`
	LegacyMark  *string `json:"legacyMark"`
	APIFooter   *string `json:"apiFooter"`

	NameHit             *string `json:"nameHit"`
	NameHitStdlib       *string `json:"nameHitStdlib"`
	NameDoc             *string `json:"nameDoc"`
	NameSig             *string `json:"nameSig"`
	NameMissing         *string `json:"nameMissing"`
	NameMissingNoStdlib *string `json:"nameMissingNoStdlib"`
	NearNames           *string `json:"nearNames"`
	StdlibNote          *string `json:"stdlibNote"`
	BodyHint            *string `json:"bodyHint"`
	OutlineHint         *string `json:"outlineHint"`
	ListHead            *string `json:"listHead"`
	ListRow             *string `json:"listRow"`
	ListRowBare         *string `json:"listRowBare"`
	ListTruncated       *string `json:"listTruncated"`
	NoStdlib            *string `json:"noStdlib"`
}

// messageVars は各々の字が使ってよい {名前}。
var messageVars = map[string][]string{
	"usage":       nil,
	"weak":        {"q"},
	"none":        {"q", "items"},
	"seeAlso":     nil,
	"skillHint":   {"skill"},
	"sectionHint": {"sections"},
	"more":        {"n"},
	"noShipList":  nil,
	"apiGroup":    {"mod", "n", "names", "legacy"},
	"legacyMark":  {"to"},
	"apiFooter":   {"kind", "mods"},

	"nameHit":             {"kind", "name", "where"},
	"nameHitStdlib":       {"name", "note"},
	"nameDoc":             {"doc"},
	"nameSig":             {"sig"},
	"nameMissing":         {"name", "flix"},
	"nameMissingNoStdlib": {"name"},
	"nearNames":           {"names"},
	"stdlibNote":          {"flix"},
	"bodyHint":            {"name"},
	"outlineHint":         {"file"},
	"listHead":            {"kind", "mod", "where", "n"},
	"listRow":             {"sig", "doc"},
	"listRowBare":         {"sig"},
	"listTruncated":       {"n", "mod"},
	"noStdlib":            nil,
}

type rulesFile struct {
	Sources []Source `json:"sources"`
	BM25    *struct {
		K1          *float64 `json:"k1"`
		B           *float64 `json:"b"`
		RerankDepth *int     `json:"rerankDepth"`
	} `json:"bm25"`
	Query *struct {
		TermWeight          *float64  `json:"termWeight"`
		SynonymWeight       *float64  `json:"synonymWeight"`
		SynonymMaxWords     *int      `json:"synonymMaxWords"`
		SynonymCountBy      *string   `json:"synonymCountBy"`
		SingleRuneWeight    *float64  `json:"singleRuneWeight"`
		SplitAtHiragana     *bool     `json:"splitAtHiragana"`
		SplitAtScriptChange *bool     `json:"splitAtScriptChange"`
		RegexChars          *string   `json:"regexChars"`
		FileSuffixes        *[]string `json:"fileSuffixes"`
	} `json:"query"`
	Names *struct {
		MaxDistance    *int `json:"maxDistance"`
		MaxNear        *int `json:"maxNear"`
		MinPrefix      *int `json:"minPrefix"`
		SearchFallback *int `json:"searchFallback"`
	} `json:"names"`
	FlixVersion *struct {
		File *string `json:"file"`
		Key  *string `json:"key"`
	} `json:"flixVersion"`
	Output *struct {
		MaxHits      *int     `json:"maxHits"`
		MaxLines     *int     `json:"maxLines"`
		MaxLinesAll  *int     `json:"maxLinesAll"`
		MaxChars     *int     `json:"maxChars"`
		WeakCoverage *float64 `json:"weakCoverage"`
		LegacyFactor *float64 `json:"legacyFactor"`
	} `json:"output"`
	Messages *Messages `json:"messages"`
}

type synonymsFile struct {
	Groups      [][]string `json:"groups"`
	Identifiers []struct {
		Words []string `json:"words"`
		From  string   `json:"from"`
	} `json:"identifiers"`
}

// 数え方（synonymCountBy）: ひらがなで切っただけの語の数か、字の種類の境まで切った語の数か。
const (
	countByHiraganaSplit = "hiraganaSplit"
	countByFullSplit     = "fullSplit"
)

// Rules は guide の検索が使う規約。すべて JSON から来る。
type Rules struct {
	Sources []Source
	// BM25 の k1・b と、boost を掛ける上位の件数（0 なら全件）。
	K1, B       float64
	RerankDepth int
	// 問いの切り方と重み。
	TermWeight, SynonymWeight, SingleRuneWeight float64
	SynonymMaxWords                             int
	SynonymCountBy                              string
	SplitAtHiragana, SplitAtScriptChange        bool
	// 正規表現らしい字と、ファイル名の語尾（README.md は名前ではない）。
	RegexChars   string
	FileSuffixes []string
	// 近い名前の決め（編集距離・件数・前方一致の最小の長さ・近い名前が足りない時に BM25 で足す件数）。
	MaxDistance, MaxNear, MinPrefix, SearchFallback int
	// Flix の版を読む場所（engine の根からのファイルと鍵）。
	FlixVersionFile, FlixVersionKey string
	// 出力の量。
	MaxHits, MaxLines, MaxLinesAll, MaxChars int
	WeakCoverage                             float64
	// LegacyFactor は古い口（scopes.json の legacy）の点に掛ける数（同じ点なら新しい口が先に並ぶ）。
	LegacyFactor float64
	Messages     Messages
	// synonyms は小文字の語 → その語の組（小文字）。
	synonyms map[string][]string
	// identifiers は小文字の名前 → 同じ働きの呼び名の組（小文字）。
	identifiers map[string][]string
}

// LoadRules は engine の根 root の規約データ 2 つを読む。
// WhyNot: 読めないときや鍵が欠けたときに既定値へ倒さないのは、JSON の鍵を 1 つ消しただけで
// 重みや上限が黙って 0 に化け、当たりが静かに落ちる穴を作らないため。呼ぶ側は必ずエラーで止める。
func LoadRules(root string) (*Rules, error) {
	path := filepath.Join(root, RulesPath)
	var f rulesFile
	if err := readRulesJSON(path, &f); err != nil {
		return nil, err
	}
	if len(f.Sources) == 0 {
		return nil, fmt.Errorf("規約ファイルに sources がありません (%s)", path)
	}
	if key := missingKey(reflect.ValueOf(f), ""); key != "" {
		return nil, fmt.Errorf("規約ファイルに %s がありません (%s)", key, path)
	}
	for i, s := range f.Sources {
		if err := checkSource(s); err != nil {
			return nil, fmt.Errorf("sources[%d]: %v (%s)", i, err, path)
		}
		if f.Sources[i].Root == "" {
			f.Sources[i].Root = "engine"
		}
	}
	q, o := f.Query, f.Output
	if c := *q.SynonymCountBy; c != countByHiraganaSplit && c != countByFullSplit {
		return nil, fmt.Errorf("query.synonymCountBy の %q は %s か %s にしてください (%s)", c, countByHiraganaSplit, countByFullSplit, path)
	}
	if err := checkMessages(*f.Messages); err != nil {
		return nil, fmt.Errorf("%v (%s)", err, path)
	}
	syn, idents, err := loadSynonyms(filepath.Join(root, SynonymsPath))
	if err != nil {
		return nil, err
	}
	return &Rules{
		Sources: f.Sources,
		K1:      *f.BM25.K1, B: *f.BM25.B, RerankDepth: *f.BM25.RerankDepth,
		TermWeight: *q.TermWeight, SynonymWeight: *q.SynonymWeight, SingleRuneWeight: *q.SingleRuneWeight,
		SynonymMaxWords: *q.SynonymMaxWords, SynonymCountBy: *q.SynonymCountBy,
		SplitAtHiragana: *q.SplitAtHiragana, SplitAtScriptChange: *q.SplitAtScriptChange,
		RegexChars: *q.RegexChars, FileSuffixes: *q.FileSuffixes,
		MaxDistance: *f.Names.MaxDistance, MaxNear: *f.Names.MaxNear, MinPrefix: *f.Names.MinPrefix, SearchFallback: *f.Names.SearchFallback,
		FlixVersionFile: *f.FlixVersion.File, FlixVersionKey: *f.FlixVersion.Key,
		MaxHits: *o.MaxHits, MaxLines: *o.MaxLines, MaxLinesAll: *o.MaxLinesAll, MaxChars: *o.MaxChars,
		WeakCoverage: *o.WeakCoverage, LegacyFactor: *o.LegacyFactor,
		Messages:    *f.Messages,
		synonyms:    syn,
		identifiers: idents,
	}, nil
}

func readRulesJSON(path string, v any) error {
	data, err := os.ReadFile(path)
	if err != nil {
		return fmt.Errorf("規約ファイルを読めません（engine を上げると入ります: bin/fge use-engine か make engine-update）: %v", err)
	}
	if err := json.Unmarshal(data, v); err != nil {
		return fmt.Errorf("規約ファイルが JSON として壊れています (%s): %v", path, err)
	}
	return nil
}

// missingKey は v の中で nil のままの pointer の欄を、JSON の鍵の道（bm25.k1 など）で返す。全部あれば空。
func missingKey(v reflect.Value, prefix string) string {
	if v.Kind() == reflect.Pointer {
		if v.IsNil() {
			return strings.TrimPrefix(prefix, ".")
		}
		v = v.Elem()
	}
	if v.Kind() != reflect.Struct {
		return ""
	}
	t := v.Type()
	for i := 0; i < t.NumField(); i++ {
		f := t.Field(i)
		tag := strings.Split(f.Tag.Get("json"), ",")[0]
		if tag == "" || f.Type.Kind() != reflect.Pointer {
			continue
		}
		if key := missingKey(v.Field(i), prefix+"."+tag); key != "" {
			return key
		}
	}
	return ""
}

func checkSource(s Source) error {
	if !knownKinds[s.Kind] {
		return fmt.Errorf("kind %q は知らない種類です（guide・module・api・doc・skill・src・stdlib）", s.Kind)
	}
	n := 0
	for _, x := range []string{s.Glob, s.Walk, s.Jar} {
		if x != "" {
			n++
		}
	}
	if n != 1 {
		return fmt.Errorf("glob・walk・jar のちょうど 1 つを書いてください（今 %d 個）", n)
	}
	if s.Root != "" && s.Root != "engine" && s.Root != "game" {
		return fmt.Errorf("root %q は engine か game にしてください", s.Root)
	}
	if s.Boost < 0 {
		return fmt.Errorf("boost %v は負にできません", s.Boost)
	}
	return nil
}

var messageVarRe = regexp.MustCompile(`\{([A-Za-z]+)\}`)

func checkMessages(m Messages) error {
	v := reflect.ValueOf(m)
	t := v.Type()
	for i := 0; i < t.NumField(); i++ {
		key := strings.Split(t.Field(i).Tag.Get("json"), ",")[0]
		allowed, ok := messageVars[key]
		if !ok {
			return fmt.Errorf("messages.%s の使ってよい {名前} が決まっていません", key)
		}
		for _, sub := range messageVarRe.FindAllStringSubmatch(*v.Field(i).Interface().(*string), -1) {
			if !contains(allowed, sub[1]) {
				return fmt.Errorf("messages.%s の {%s} は埋められません（使えるのは %v）", key, sub[1], allowed)
			}
		}
	}
	return nil
}

func contains(xs []string, x string) bool {
	for _, y := range xs {
		if y == x {
			return true
		}
	}
	return false
}

// loadSynonyms は synonym の表を読む。1 つの語（大小を問わず）が 2 つの組か 1 つの組に 2 回出れば止める。
// identifiers は名前の言い換え（Godot・Unity・Bevy・Flix で同じ働きの API の呼び名）で、組ごとに出どころ from が要る。
func loadSynonyms(path string) (groups, identifiers map[string][]string, err error) {
	var f synonymsFile
	if err := readRulesJSON(path, &f); err != nil {
		return nil, nil, err
	}
	if len(f.Groups) == 0 {
		return nil, nil, fmt.Errorf("規約ファイルに groups がありません (%s)", path)
	}
	raw := make([][]string, len(f.Groups))
	copy(raw, f.Groups)
	groups, err = indexGroups(raw, "groups", path)
	if err != nil {
		return nil, nil, err
	}
	if len(f.Identifiers) == 0 {
		return nil, nil, fmt.Errorf("規約ファイルに identifiers がありません (%s)", path)
	}
	var idRaw [][]string
	for i, g := range f.Identifiers {
		if strings.TrimSpace(g.From) == "" {
			return nil, nil, fmt.Errorf("identifiers[%d] に from（出どころ）がありません (%s)", i, path)
		}
		if len(g.Words) < 2 {
			return nil, nil, fmt.Errorf("identifiers[%d] の words は 2 つ以上にしてください (%s)", i, path)
		}
		idRaw = append(idRaw, g.Words)
	}
	identifiers, err = indexGroups(idRaw, "identifiers", path)
	if err != nil {
		return nil, nil, err
	}
	return groups, identifiers, nil
}

// indexGroups は組の並びを 小文字の語 → 組 の表にする。同じ語が 2 回出れば止める。
func indexGroups(groups [][]string, what, path string) (map[string][]string, error) {
	out := map[string][]string{}
	where := map[string]int{}
	for i, g := range groups {
		var lower []string
		for _, w := range g {
			lower = append(lower, strings.ToLower(w))
		}
		for _, w := range lower {
			if j, dup := where[w]; dup {
				if j == i {
					return nil, fmt.Errorf("%s[%d] に %q が 2 回あります (%s)", what, i, w, path)
				}
				return nil, fmt.Errorf("%q が %s[%d] と %s[%d] の 2 つの組にあります。1 つの組にだけ置いてください (%s)", w, what, j, what, i, path)
			}
			where[w] = i
			out[w] = lower
		}
	}
	return out, nil
}

// format は msg の {名前} を vars で埋める。
func format(msg string, vars map[string]string) string {
	return messageVarRe.ReplaceAllStringFunc(msg, func(m string) string {
		if v, ok := vars[m[1:len(m)-1]]; ok {
			return v
		}
		return m
	})
}
