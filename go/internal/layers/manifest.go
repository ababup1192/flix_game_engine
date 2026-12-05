// Package layers は engine のソースを「役」に振り、役の間の参照の向きを索引から数える道具。
//
//	fge-go layers cover        規則と例外表が src と test を 1 度ずつ覆うか・manifest 自身が正しいか
//	fge-go layers edges        役をまたぐ参照のうち、許した向きと逆の組を数える（--check で凍結の件数と照らす）
//	fge-go layers testroles    test が引く物の一番上の役を数え、manifest の振りと照らす
//	fge-go layers commits      過去コミットを役に当てて、1 本の変更が何役にまたがるかを数える
//
// 役の定義は bin/lint-rules/layers.json（source of truth）。計画は plans/layer-split.md。
//
// WhyNot: 字（`Mod.` の出現）を読まず、refactor の索引（build/refactor/spans-resolved.{decl,refs}.tsv）を読む —
// `use Mod.{a}` と別名の取り込みを字の検査は落とすため。
package layers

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
const Name = "layers"

// Manifest は layers.json の中身。
type Manifest struct {
	Note       string            `json:"note"`
	Roles      []Role            `json:"roles"`
	Sources    Sources           `json:"sources"`
	Rules      []Rule            `json:"rules"`
	Exceptions map[string]string `json:"exceptions"`
	Questions  Questions         `json:"questions"`
	PublicAPI  map[string]string `json:"publicApi"`
	// Stage2Moves は段 2 で package を engine へ寄せるファイル（ファイル → 寄せ先の package）。
	Stage2Moves map[string]string `json:"stage2Moves"`
	// IOForbidden は `\ IO` を新しく持ってはいけない役（L3 の a）。名札が純粋でも音・絵の部品は今 IO を持つ物があるので、役ごとに選ぶ。
	IOForbidden []string  `json:"ioForbidden,omitempty"`
	Frozen      Frozen    `json:"frozen"`
	CommitFit   CommitFit `json:"commitFit"`
}

// Role は役 1 つ。区画（Sections）を持つ役の振り先は "役:区画"。
type Role struct {
	Name     string    `json:"name"`
	Summary  string    `json:"summary"`
	Kind     string    `json:"kind"` // pure / effect / mixed
	Deps     []string  `json:"deps"` // 直接依存してよい先。"*" は全部。区画のある役は全区画を指す
	Packages []string  `json:"packages"`
	Sections []Section `json:"sections"`
}

// Section は役の中の区画。Deps は同じ役の中の区画。
type Section struct {
	Name    string   `json:"name"`
	Summary string   `json:"summary"`
	Deps    []string `json:"deps"`
}

// Sources は覆う対象のフォルダ（根からの相対）。
type Sources struct {
	Src  []string `json:"src"`
	Test []string `json:"test"`
}

// Rule は「どのファイルをどの役へ」の規則。上から順に見て最初に当たった物が効く。
// Where はパスの前方一致・Heads は Where の下の最初の部品（Test と .flix を除いた名前）の最初の英単語の候補・
// Regex は Where の下のパスへの正規表現。付けた条件は全部当たる必要がある。
type Rule struct {
	Where string   `json:"where"`
	Heads []string `json:"heads,omitempty"`
	Regex string   `json:"regex,omitempty"`
	Role  string   `json:"role"`
	re    *regexp.Regexp
}

// Questions は「ここを開く」の表の元。
type Questions struct {
	Perf []Question `json:"perf"`
	Look []Question `json:"look"`
}

// Question は 1 つの問いと、引く役。
type Question struct {
	Ask  string `json:"ask"`
	Role string `json:"role"`
	Note string `json:"note,omitempty"`
}

// Frozen は凍結の値。段 0 では 3.2 の表との一致の検査に、段 1 では「増えたら止める」（減るのは通して縮めるよう促す）に使う。
// どれも減る方向にだけ書き換える（`bin/fge layers freeze`）。
type Frozen struct {
	// ReverseEdges は索引の参照から数えた逆向き（L1）。
	ReverseEdges []FrozenEdge `json:"reverseEdges"`
	// EffectEdges は effect の宣言を字で探して足した逆向き（L1 の補い。索引に effect は載らない）。
	EffectEdges []FrozenEdge `json:"effectEdges,omitempty"`
	// InternalEdges は別の役の Internal を引く参照（L6）。
	InternalEdges []FrozenEdge `json:"internalEdges,omitempty"`
	// IOFiles は純粋な役にある `\ IO` を持つ宣言のファイル（L3 の a）。
	IOFiles []string `json:"ioFiles,omitempty"`
	// UnusedPub は参照が 0 の pub 宣言の名前（L4）。
	UnusedPub []string `json:"unusedPub,omitempty"`
}

// FrozenEdge は逆向きの組と件数。
type FrozenEdge struct {
	From string `json:"from"`
	To   string `json:"to"`
	Refs int    `json:"refs"`
}

// CommitFit は過去コミットの当てはめの設定。
type CommitFit struct {
	PerfRegex string   `json:"perfRegex"`
	LookRegex string   `json:"lookRegex"`
	Window    int      `json:"window"`
	Take      int      `json:"take"`
	Pinned    []string `json:"pinned"`
}

// Load は根の bin/lint-rules/layers.json を読む。
func Load(root string) (*Manifest, error) {
	p := filepath.Join(root, "bin", "lint-rules", Name+".json")
	data, err := os.ReadFile(p)
	if err != nil {
		return nil, fmt.Errorf("規約ファイルを読めません: %v", err)
	}
	var m Manifest
	if err := json.Unmarshal(data, &m); err != nil {
		return nil, fmt.Errorf("layers.json が JSON として壊れています: %v", err)
	}
	for i := range m.Rules {
		r := &m.Rules[i]
		if r.Regex != "" {
			re, err := regexp.Compile(r.Regex)
			if err != nil {
				return nil, fmt.Errorf("rules[%d] の regex %q が正規表現として壊れています: %v", i, r.Regex, err)
			}
			r.re = re
		}
	}
	return &m, nil
}

// Nodes は振り先の名前を、役の並び順（区画は役の中の並び順）で返す。区画のある役は "役:区画" だけを返す。
func (m *Manifest) Nodes() []string {
	var out []string
	for _, r := range m.Roles {
		if len(r.Sections) == 0 {
			out = append(out, r.Name)
			continue
		}
		for _, s := range r.Sections {
			out = append(out, r.Name+":"+s.Name)
		}
	}
	return out
}

// RoleOf は振り先から役の名前（区画を除く）を返す。
func RoleOf(node string) string {
	if i := strings.IndexByte(node, ':'); i >= 0 {
		return node[:i]
	}
	return node
}

func (m *Manifest) role(name string) *Role {
	for i := range m.Roles {
		if m.Roles[i].Name == name {
			return &m.Roles[i]
		}
	}
	return nil
}

// expand は依存の 1 語を振り先の列へ開く（"*" は全部・区画のある役は全区画・"役:区画" はそのまま）。
func (m *Manifest) expand(dep string) []string {
	nodes := m.Nodes()
	if dep == "*" {
		return nodes
	}
	var out []string
	for _, n := range nodes {
		if n == dep || RoleOf(n) == dep {
			out = append(out, n)
		}
	}
	return out
}

// DirectDeps は振り先ごとの直接依存（振り先の列）。区画の依存は、役の依存と同じ役の中の区画の依存を合わせる。
func (m *Manifest) DirectDeps() map[string][]string {
	out := map[string][]string{}
	for _, r := range m.Roles {
		if len(r.Sections) == 0 {
			for _, d := range r.Deps {
				out[r.Name] = append(out[r.Name], m.expand(d)...)
			}
			continue
		}
		for _, s := range r.Sections {
			n := r.Name + ":" + s.Name
			for _, d := range r.Deps {
				out[n] = append(out[n], m.expand(d)...)
			}
			for _, d := range s.Deps {
				out[n] = append(out[n], m.expand(r.Name+":"+d)...)
			}
		}
	}
	return out
}

// Closure は直接依存をたどって届く先（自分は含まない）。循環があれば cycle にその振り先を返す。
func (m *Manifest) Closure() (closure map[string]map[string]bool, cycle string) {
	direct := m.DirectDeps()
	closure = map[string]map[string]bool{}
	state := map[string]int{}
	var visit func(n string) bool
	visit = func(n string) bool {
		switch state[n] {
		case 1:
			cycle = n
			return false
		case 2:
			return true
		}
		state[n] = 1
		set := map[string]bool{}
		for _, d := range direct[n] {
			if d == n {
				continue
			}
			if !visit(d) {
				return false
			}
			set[d] = true
			for x := range closure[d] {
				set[x] = true
			}
		}
		state[n] = 2
		closure[n] = set
		return true
	}
	for _, n := range m.Nodes() {
		if !visit(n) {
			return nil, cycle
		}
	}
	return closure, ""
}

// Levels は依存の深さ（何も引かない物が 0）。test の役を「引く物の一番上」で決めるのに使う。
func (m *Manifest) Levels() map[string]int {
	direct := m.DirectDeps()
	lv := map[string]int{}
	var depth func(n string) int
	depth = func(n string) int {
		if v, ok := lv[n]; ok {
			return v
		}
		best := 0
		for _, d := range direct[n] {
			if d != n {
				if x := depth(d) + 1; x > best {
					best = x
				}
			}
		}
		lv[n] = best
		return best
	}
	for _, n := range m.Nodes() {
		depth(n)
	}
	return lv
}

// IsNode は振り先として書ける名前か。
func (m *Manifest) IsNode(s string) bool {
	for _, n := range m.Nodes() {
		if n == s {
			return true
		}
	}
	return false
}

func sortedKeys[V any](m map[string]V) []string {
	out := make([]string, 0, len(m))
	for k := range m {
		out = append(out, k)
	}
	sort.Strings(out)
	return out
}
