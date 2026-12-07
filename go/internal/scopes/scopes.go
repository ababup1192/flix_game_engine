// Package scopes は engine の Mod を「分野（scope）」と「出どころ（origin）」に振り、guide の当たりを絞る土台。
//
//	scope  … engine 本体の「できること」で切る横の区切り（core・3d・2d-pixel・web・tools）。core は常に開く
//	origin … Mod の持ち主（engine か plugin:<名前>）。絞りは origin=engine の当たりにだけかける
//
// 振り分けの元は bin/lint-rules/scopes.json（置き場の規則と Mod 単位の例外）。計画は plans/scope-guide.md。
//
// WhyNot: 分野の決め方（topics）はここで持たない — agentdocs.Choose が早見表と同じ規則で決めた結果を、呼び手が渡す。
package scopes

import (
	"encoding/json"
	"fmt"
	"os"
	"path/filepath"
	"regexp"
	"sort"
	"strings"
)

// Name は規約ファイルの名前（bin/lint-rules/<Name>.json）。
const Name = "scopes"

// Core は常に開く scope。
const Core = "core"

// Engine は engine 本体の origin。
const Engine = "engine"

// Manifest は scopes.json の中身。
type Manifest struct {
	Note string `json:"note,omitempty"`
	// Scopes は使える scope 名（core を含む）。
	Scopes []string `json:"scopes"`
	// TopicScopes は topics の名前 → それが開く scope（無い・空は何も開かない）。
	TopicScopes map[string][]string `json:"topicScopes"`
	Origins     []OriginRule        `json:"origins"`
	Rules       []Rule              `json:"rules"`
	// Exceptions は Mod → scope、または Mod.名前 → scope（宣言単位は Render だけに使う）。
	Exceptions map[string]string `json:"exceptions"`
	// Legacy は古い口（Mod または Mod.名前）→ 新しい口の案内。
	Legacy map[string]string `json:"legacy"`
	// PlannedOrigin は「別の持ち主（プラグイン）へ出す予定」の Mod の束と、engine の他の Mod からの参照数の凍結。
	PlannedOrigin map[string]Planned `json:"plannedOrigin"`
	// Plugins は既知のプラグインの宣言（今は空。型と検査だけ先に持つ）。
	Plugins []PluginDecl `json:"plugins"`
}

// OriginRule は置き場の頭 → origin。
type OriginRule struct {
	Where  string `json:"where"`
	Origin string `json:"origin"`
}

// Rule は置き場（と頭の語）→ scope。上から見て最初に当たった物が勝つ。当たらなければ core。
type Rule struct {
	Where string   `json:"where"`
	Heads []string `json:"heads,omitempty"`
	Scope string   `json:"scope"`
}

// Planned は別の持ち主へ出す予定の Mod の束。
type Planned struct {
	Mods []string `json:"mods"`
	// FrozenRefs は engine の他の Mod からこの束への参照数（増えたら止める）。
	FrozenRefs int `json:"frozenRefs"`
}

// PluginDecl はプラグインの宣言（将来の plugin.json 相当）。
type PluginDecl struct {
	Name     string   `json:"name"`
	Uses     []string `json:"uses,omitempty"`
	Requires []string `json:"requires,omitempty"`
}

// Load は path の scopes.json を読む。
func Load(path string) (*Manifest, error) {
	b, err := os.ReadFile(path)
	if err != nil {
		return nil, err
	}
	var m Manifest
	if err := json.Unmarshal(b, &m); err != nil {
		return nil, fmt.Errorf("%s: %v", path, err)
	}
	return &m, nil
}

// LoadEngine は engine の根の bin/lint-rules/scopes.json を読む。
func LoadEngine(root string) (*Manifest, error) {
	return Load(filepath.Join(root, "bin", "lint-rules", Name+".json"))
}

// Assignment は 1 つの Mod（または宣言）の振り先。
type Assignment struct {
	Origin string
	Scope  string
	// Why は何で決まったか（"規則 3"・"例外"・"既定"）。
	Why string
}

// Entry は digest の Mod 1 つ。
type Entry struct {
	Mod  string
	Path string   // engine の根からの相対（/ 区切り）
	Pubs []string // pub の宣言名
}

var headRe = regexp.MustCompile(`^[A-Z][a-z]*`)

// headWord は where の下のパスの最初の部品から .flix を除いた名前の最初の英単語。
func headWord(below string) string {
	first := strings.SplitN(below, "/", 2)[0]
	first = strings.TrimSuffix(first, ".flix")
	return headRe.FindString(first)
}

func (r Rule) matches(path string) bool {
	below, ok := strings.CutPrefix(path, r.Where)
	if !ok {
		return false
	}
	if len(r.Heads) == 0 {
		return true
	}
	h := headWord(below)
	for _, x := range r.Heads {
		if x == h {
			return true
		}
	}
	return false
}

// origin は path の頭から origin を決める（当たらなければ空）。
func (m *Manifest) origin(path string) string {
	for _, o := range m.Origins {
		if strings.HasPrefix(path, o.Where) {
			return o.Origin
		}
	}
	return ""
}

// byRule は置き場の規則で scope を決める（当たった規則の番号。当たらなければ -1 と core）。
func (m *Manifest) byRule(path string) (string, int) {
	for i, r := range m.Rules {
		if r.matches(path) {
			return r.Scope, i
		}
	}
	return Core, -1
}

// Assign は Mod の振り先。例外（Mod 名）→ 置き場の規則 → 既定（core）の順。
func (m *Manifest) Assign(e Entry) Assignment {
	a := Assignment{Origin: m.origin(e.Path)}
	if s, ok := m.Exceptions[e.Mod]; ok {
		a.Scope, a.Why = s, "例外"
		return a
	}
	s, i := m.byRule(e.Path)
	a.Scope = s
	if i >= 0 {
		a.Why = fmt.Sprintf("規則 %d", i)
	} else {
		a.Why = "既定"
	}
	return a
}

// AssignDecl は宣言（Mod.名前）の振り先。Mod.名前 の例外があればそれ、無ければ Mod の振り先。
func (m *Manifest) AssignDecl(e Entry, name string) Assignment {
	if s, ok := m.Exceptions[e.Mod+"."+name]; ok {
		return Assignment{Origin: m.origin(e.Path), Scope: s, Why: "宣言の例外"}
	}
	return m.Assign(e)
}

// Table は Mod 名 → 振り先（Mod 単位。宣言の例外は含まない）と、宣言の例外の表。
type Table struct {
	Mods  map[string]Assignment
	Decls map[string]Assignment // "Mod.名前" → 振り先（宣言の例外だけ）
}

// BuildTable は digest の全 Mod を振る。
func (m *Manifest) BuildTable(entries []Entry) *Table {
	t := &Table{Mods: map[string]Assignment{}, Decls: map[string]Assignment{}}
	for _, e := range entries {
		t.Mods[e.Mod] = m.Assign(e)
	}
	byMod := map[string]Entry{}
	for _, e := range entries {
		byMod[e.Mod] = e
	}
	for k := range m.Exceptions {
		mod, name, ok := strings.Cut(k, ".")
		if !ok {
			continue
		}
		if e, found := byMod[mod]; found {
			t.Decls[k] = m.AssignDecl(e, name)
		}
	}
	return t
}

// Of は api の当たり（Mod と宣言名。名前が空なら Mod だけ）の振り先。digest に無い Mod は ok=false。
func (t *Table) Of(mod, name string) (Assignment, bool) {
	if name != "" {
		if a, ok := t.Decls[mod+"."+name]; ok {
			return a, true
		}
	}
	a, ok := t.Mods[mod]
	return a, ok
}

// Topics は絞りへ渡す分野（agentdocs.Choice の写し）。
type Topics struct {
	All    bool
	Topics []string
}

// Open は開く scope（core ∪ topics の対応 ∪ 入れたプラグイン（推移）の uses）。All なら全部（restrict=false）。
func (m *Manifest) Open(t Topics, installed []string) (open map[string]bool, restrict bool, err error) {
	if t.All {
		return nil, false, nil
	}
	open = map[string]bool{Core: true}
	for _, name := range t.Topics {
		for _, s := range m.TopicScopes[name] {
			open[s] = true
		}
	}
	uses, err := m.pluginUses(installed)
	if err != nil {
		return nil, true, err
	}
	for _, s := range uses {
		open[s] = true
	}
	return open, true, nil
}

// IsOpen は当たりを出すか。origin が engine でない物（プラグイン）は絞らない。
func IsOpen(open map[string]bool, restrict bool, a Assignment) bool {
	if !restrict || a.Origin != Engine {
		return true
	}
	return open[a.Scope]
}

// pluginUses は installed を requires で推移的にたどって集めた uses。
func (m *Manifest) pluginUses(installed []string) ([]string, error) {
	by := map[string]PluginDecl{}
	for _, p := range m.Plugins {
		by[p.Name] = p
	}
	seen := map[string]bool{}
	var uses []string
	var walk func(n string) error
	walk = func(n string) error {
		if seen[n] {
			return nil
		}
		seen[n] = true
		p, ok := by[n]
		if !ok {
			return fmt.Errorf("プラグイン %s の宣言がありません", n)
		}
		uses = append(uses, p.Uses...)
		for _, r := range p.Requires {
			if err := walk(r); err != nil {
				return err
			}
		}
		return nil
	}
	for _, n := range installed {
		if err := walk(n); err != nil {
			return nil, err
		}
	}
	return uses, nil
}

// CheckPlugins はプラグインの宣言を検査する（重複・知らない requires・知らない scope 名・requires の循環）。
func (m *Manifest) CheckPlugins() []string {
	var out []string
	known := map[string]bool{}
	for _, s := range m.Scopes {
		known[s] = true
	}
	by := map[string]PluginDecl{}
	for _, p := range m.Plugins {
		if _, dup := by[p.Name]; dup {
			out = append(out, fmt.Sprintf("プラグイン %s が 2 回宣言されています", p.Name))
		}
		by[p.Name] = p
	}
	for _, p := range m.Plugins {
		for _, u := range p.Uses {
			if !known[u] {
				out = append(out, fmt.Sprintf("プラグイン %s の uses に知らない scope %s があります", p.Name, u))
			}
		}
		for _, r := range p.Requires {
			if _, ok := by[r]; !ok {
				out = append(out, fmt.Sprintf("プラグイン %s の requires に宣言の無い %s があります", p.Name, r))
			}
		}
	}
	state := map[string]int{} // 1 = たどり中・2 = 済み
	var visit func(n string, path []string)
	visit = func(n string, path []string) {
		switch state[n] {
		case 1:
			out = append(out, "プラグインの requires に循環があります（"+strings.Join(append(path, n), " → ")+"）")
			return
		case 2:
			return
		}
		state[n] = 1
		for _, r := range by[n].Requires {
			if _, ok := by[r]; ok {
				visit(r, append(path, n))
			}
		}
		state[n] = 2
	}
	names := make([]string, 0, len(by))
	for n := range by {
		names = append(names, n)
	}
	sort.Strings(names)
	for _, n := range names {
		visit(n, nil)
	}
	return out
}
