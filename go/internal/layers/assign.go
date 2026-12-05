package layers

import (
	"fmt"
	"io/fs"
	"os"
	"path/filepath"
	"regexp"
	"slices"
	"sort"
	"strings"
)

// Kind は src か test か。
type Kind int

const (
	Src Kind = iota
	Test
)

// File は覆う対象の 1 ファイル。
type File struct {
	Path  string // 根からの相対（/ 区切り）
	Kind  Kind
	Lines int
}

// Package はパスの最初の部品（engine・engine_world…）。
func (f File) Package() string { return strings.SplitN(f.Path, "/", 2)[0] }

// ListFiles は manifest の sources の下の .flix を集める。symlink は数えない
// （ルートの src/ や engine_full/src/<pkg> は写しで、同じファイルを 2 度数えないため）。
func ListFiles(root string, m *Manifest) ([]File, error) {
	var out []File
	add := func(dirs []string, kind Kind) error {
		for _, d := range dirs {
			base := filepath.Join(root, filepath.FromSlash(d))
			if _, err := os.Stat(base); err != nil {
				return fmt.Errorf("sources の %s がありません", d)
			}
			err := filepath.WalkDir(base, func(p string, e fs.DirEntry, err error) error {
				if err != nil {
					return err
				}
				if !e.Type().IsRegular() || !strings.HasSuffix(p, ".flix") {
					return nil
				}
				body, err := os.ReadFile(p)
				if err != nil {
					return err
				}
				rel, _ := filepath.Rel(root, p)
				out = append(out, File{Path: filepath.ToSlash(rel), Kind: kind, Lines: strings.Count(string(body), "\n")})
				return nil
			})
			if err != nil {
				return err
			}
		}
		return nil
	}
	if err := add(m.Sources.Src, Src); err != nil {
		return nil, err
	}
	if err := add(m.Sources.Test, Test); err != nil {
		return nil, err
	}
	sort.Slice(out, func(i, j int) bool { return out[i].Path < out[j].Path })
	return out, nil
}

var headRe = regexp.MustCompile(`^[A-Z][a-z]*`)

// HeadWord は Where の下のパスの最初の部品から、Test と .flix を除いた名前の最初の英単語。
func HeadWord(below string, isTest bool) string {
	first := strings.SplitN(below, "/", 2)[0]
	first = strings.TrimSuffix(first, ".flix")
	if isTest && strings.HasPrefix(first, "Test") && len(first) > 4 {
		first = first[4:]
	}
	return headRe.FindString(first)
}

// matches は規則がファイルに当たるか。
func (r *Rule) matches(path string, isTest bool) bool {
	if !strings.HasPrefix(path, r.Where) {
		return false
	}
	below := path[len(r.Where):]
	if len(r.Heads) > 0 && !slices.Contains(r.Heads, HeadWord(below, isTest)) {
		return false
	}
	if r.re != nil && !r.re.MatchString(below) {
		return false
	}
	return true
}

// Assignment は 1 ファイルの振り先と、何で決まったか。
type Assignment struct {
	Node string
	// Rule は効いた規則の番号。例外で決まった時は -1・どれにも当たらなければ -2。
	Rule int
}

// Assign は例外表を先に、次に規則を上から見て、ファイルの振り先を返す。
func (m *Manifest) Assign(f File) Assignment {
	if n, ok := m.Exceptions[f.Path]; ok {
		return Assignment{Node: n, Rule: -1}
	}
	for i := range m.Rules {
		if m.Rules[i].matches(f.Path, f.Kind == Test) {
			return Assignment{Node: m.Rules[i].Role, Rule: i}
		}
	}
	return Assignment{Rule: -2}
}

// CoverReport は覆いの検査の結果。
type CoverReport struct {
	Problems []string
	// Counts は振り先ごとの本数（src, test）。
	SrcCount, TestCount map[string]int
	SrcFiles, TestFiles int
	RulesUsed           int
	Exceptions          int
	Assigned            map[string]string // パス → 振り先
}

// Cover は規則と例外表が src と test を 1 度ずつ覆い、manifest 自身に矛盾が無いかを調べる。
func Cover(root string, m *Manifest) (*CoverReport, error) {
	files, err := ListFiles(root, m)
	if err != nil {
		return nil, err
	}
	rep := &CoverReport{SrcCount: map[string]int{}, TestCount: map[string]int{}, Assigned: map[string]string{}}
	bad := func(format string, a ...any) { rep.Problems = append(rep.Problems, fmt.Sprintf(format, a...)) }

	m.validate(bad)

	exists := map[string]bool{}
	won := make([]int, len(m.Rules))
	roleHasFile := map[string]map[string]bool{}
	for _, f := range files {
		exists[f.Path] = true
		a := m.Assign(f)
		if a.Rule == -2 {
			bad("%s はどの規則にも例外表にも当たりません（rules か exceptions へ 1 行）", f.Path)
			continue
		}
		if !m.IsNode(a.Node) {
			bad("%s の振り先 %q は役にありません", f.Path, a.Node)
			continue
		}
		rep.Assigned[f.Path] = a.Node
		if a.Rule >= 0 {
			won[a.Rule]++
		}
		if f.Kind == Src {
			rep.SrcFiles++
			rep.SrcCount[a.Node]++
		} else {
			rep.TestFiles++
			rep.TestCount[a.Node]++
		}
		if roleHasFile[RoleOf(a.Node)] == nil {
			roleHasFile[RoleOf(a.Node)] = map[string]bool{}
		}
		if f.Kind == Src {
			roleHasFile[RoleOf(a.Node)][f.Package()] = true
		}
		if f.Kind == Src && !m.packageAllowed(a.Node, f.Package(), f.Path) {
			bad("%s は %s（packages %v）の外のパッケージにあります", f.Path, a.Node, m.role(RoleOf(a.Node)).Packages)
		}
	}
	for i, n := range won {
		if n == 0 {
			bad("rules[%d]（%s %s%s→%s）はどのファイルにも効きません（先の規則に隠れているか、当たる物が無い）", i, m.Rules[i].Where, strings.Join(m.Rules[i].Heads, ","), m.Rules[i].Regex, m.Rules[i].Role)
		} else {
			rep.RulesUsed++
		}
	}
	for _, p := range sortedKeys(m.Exceptions) {
		if !exists[p] {
			bad("exceptions の %s はファイルがありません", p)
			continue
		}
		rep.Exceptions++
		// 規則だけで同じ振り先になる例外は消す（例外表は規則との差だけを持つ）。
		saved := m.Exceptions[p]
		delete(m.Exceptions, p)
		f := File{Path: p, Kind: kindOf(m, p)}
		if a := m.Assign(f); a.Rule >= 0 && a.Node == saved {
			bad("exceptions の %s は規則（rules[%d]）と同じ %s です（消す）", p, a.Rule, saved)
		}
		m.Exceptions[p] = saved
	}
	for _, r := range m.Roles {
		for _, pk := range r.Packages {
			if !roleHasFile[r.Name][pk] {
				bad("役 %s の packages に %s がありますが、そこにファイルがありません", r.Name, pk)
			}
		}
	}
	for p := range m.Stage2Moves {
		if !exists[p] {
			bad("stage2Moves の %s はファイルがありません", p)
		}
	}
	sort.Strings(rep.Problems)
	return rep, nil
}

func kindOf(m *Manifest, path string) Kind {
	for _, d := range m.Sources.Test {
		if strings.HasPrefix(path, d+"/") {
			return Test
		}
	}
	return Src
}

func (m *Manifest) packageAllowed(node, pkg, path string) bool {
	r := m.role(RoleOf(node))
	if r == nil {
		return false
	}
	for _, p := range r.Packages {
		if p == pkg {
			return true
		}
	}
	return false
}

// validate は manifest 自身の矛盾（役の名前の重複・依存の先が無い・循環・問いの役が無い）を調べる。
func (m *Manifest) validate(bad func(string, ...any)) {
	seen := map[string]bool{}
	for _, r := range m.Roles {
		if seen[r.Name] {
			bad("役 %s が 2 回あります", r.Name)
		}
		seen[r.Name] = true
		switch r.Kind {
		case "pure", "effect", "mixed":
		default:
			bad("役 %s の kind %q は pure / effect / mixed のどれかです", r.Name, r.Kind)
		}
		if len(r.Packages) == 0 {
			bad("役 %s に packages がありません", r.Name)
		}
	}
	for _, r := range m.Roles {
		for _, d := range r.Deps {
			if len(m.expand(d)) == 0 {
				bad("役 %s の deps の %q は役にありません", r.Name, d)
			}
		}
		for _, s := range r.Sections {
			for _, d := range s.Deps {
				if len(m.expand(r.Name+":"+d)) == 0 {
					bad("区画 %s:%s の deps の %q は区画にありません", r.Name, s.Name, d)
				}
			}
		}
	}
	if _, cyc := m.Closure(); cyc != "" {
		bad("役の依存に循環があります（%s を通る）", cyc)
	}
	for _, q := range append(append([]Question{}, m.Questions.Perf...), m.Questions.Look...) {
		// 役を持たない問い（「その役の --top」）は Role を空にする。
		if q.Role != "" && !m.IsNode(q.Role) && m.role(RoleOf(q.Role)) == nil {
			bad("questions の %q の役 %q は役にありません", q.Ask, q.Role)
		}
	}
	for _, e := range m.Frozen.ReverseEdges {
		if !m.IsNode(e.From) || !m.IsNode(e.To) {
			bad("frozen の %s → %s は役にありません", e.From, e.To)
		}
	}
}
