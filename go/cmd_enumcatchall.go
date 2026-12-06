package main

import (
	"encoding/json"
	"fmt"
	"io/fs"
	"os"
	"path/filepath"
	"regexp"
	"sort"
	"strings"
)

func init() {
	registerEngineOnly("enum-catch-all",
		"enum の match の「その他」の腕（catch-all）が src で印（// catch-all-ok: 理由）つきか（--list で許している所の一覧）",
		cmdEnumCatchAll)
}

type enumCatchAllEnum struct {
	Enum string `json:"enum"`
}

type enumCatchAllConfig struct {
	Note  string             `json:"note"`
	Enums []enumCatchAllEnum `json:"enums"`
}

// catchAllSite は match-sites が返す 1 か所のうち、門が見る欄。Line..EndLine は match の行の範囲、Owner は Mod.def。
type catchAllSite struct {
	File    string `json:"file"`
	Line    int    `json:"line"`
	EndLine int    `json:"endLine"`
	Owner   string `json:"owner"`
}

// catchAllMark は印のついた catch-all の腕 1 つ。Line は腕の行・MarkLine は印の行（同じ行か直前の行）。
type catchAllMark struct {
	File     string
	Line     int
	MarkLine int
	Owner    string
	Reason   string
}

const catchAllMarkWord = "catch-all-ok:"

var (
	catchAllCaseRe = regexp.MustCompile(`^(\s*)case\s`)
	// 腕の頭が `_` か小文字の変数（ガードつきも）。`case Some(x) =>` のような型の腕は含まない。
	catchAllArmRe = regexp.MustCompile(`^(\s*)case\s+(_|[a-z][A-Za-z0-9_]*)\s*(if\s.*)?=>`)
)

func parseEnumCatchAll(raw []byte) (enumCatchAllConfig, error) {
	var cfg enumCatchAllConfig
	if err := json.Unmarshal(raw, &cfg); err != nil {
		return cfg, fmt.Errorf("enum-catch-all.json を読めない: %w", err)
	}
	return cfg, nil
}

// markReason は行のコメントにある印の理由を返す（印が無ければ found=false・理由が空なら "" で found=true）。
func markReason(line string) (reason string, found bool) {
	i := strings.Index(line, "//")
	if i < 0 {
		return "", false
	}
	c := strings.TrimSpace(line[i+2:])
	if !strings.HasPrefix(c, catchAllMarkWord) {
		return "", false
	}
	return strings.TrimSpace(strings.TrimPrefix(c, catchAllMarkWord)), true
}

// judgeCatchAllMarks は match-sites の各 site で catch-all の腕を探し、印を確かめる。
// 印は腕の行の行末か直前の行。理由が空・印の無い腕は止める理由として返す。
// consumed は印として使われた行（ファイル:行）で、古い印の検出に使う。
// WhyNot: 腕の行を match-sites の欄から取らない — 返すのは match 全体の範囲だけで、腕の行は無い。
// 入れ子の match の `case _` を拾わないよう、最初の腕と同じ字下げの腕だけを見る。
func judgeCatchAllMarks(sites []catchAllSite, read func(file string) ([]string, error)) (marks []catchAllMark, consumed map[string]bool, problems []string) {
	consumed = map[string]bool{}
	for _, s := range sites {
		if isTestPath(s.File) {
			continue
		}
		lines, err := read(s.File)
		if err != nil {
			problems = append(problems, fmt.Sprintf("%s:%d: 読めない（%v）", s.File, s.Line, err))
			continue
		}
		end := s.EndLine
		if end > len(lines) || end < s.Line {
			end = len(lines)
		}
		indent, start := "", -1
		for i := s.Line; i < end; i++ { // lines は 0 始まり。s.Line（1 始まり）はそのまま「match の次の行」になる
			if m := catchAllCaseRe.FindStringSubmatch(lines[i]); m != nil {
				indent, start = m[1], i
				break
			}
		}
		found := false
		for i := start; start >= 0 && i < end; i++ {
			m := catchAllArmRe.FindStringSubmatch(lines[i])
			if m == nil || m[1] != indent {
				continue
			}
			found = true
			markIdx, reason, ok := -1, "", false
			if r, f := markReason(lines[i]); f {
				markIdx, reason, ok = i, r, true
			} else if i > 0 {
				if r, f := markReason(lines[i-1]); f && strings.HasPrefix(strings.TrimSpace(lines[i-1]), "//") {
					markIdx, reason, ok = i-1, r, true
				}
			}
			where := fmt.Sprintf("%s:%d", s.File, i+1)
			switch {
			case !ok:
				problems = append(problems, fmt.Sprintf("%s: %s の catch-all に印が無い。腕を全部書く。理由が型で言える時だけ、直前の行へ `// %s 理由`", where, s.Owner, catchAllMarkWord))
			case reason == "":
				consumed[fmt.Sprintf("%s:%d", s.File, markIdx+1)] = true
				problems = append(problems, fmt.Sprintf("%s: %s の印に理由が無い。`// %s 理由` と書く", where, s.Owner, catchAllMarkWord))
			default:
				consumed[fmt.Sprintf("%s:%d", s.File, markIdx+1)] = true
				marks = append(marks, catchAllMark{File: s.File, Line: i + 1, MarkLine: markIdx + 1, Owner: s.Owner, Reason: reason})
			}
		}
		if !found {
			problems = append(problems, fmt.Sprintf("%s:%d: %s の catch-all の腕の行を読めない（match の最初の腕と同じ字下げの `case _ =>`・`case 変数 =>` が無い）", s.File, s.Line, s.Owner))
		}
	}
	sort.Strings(problems)
	return marks, consumed, problems
}

// staleCatchAllMarks は、どの catch-all の腕にも使われなかった印（腕を全部書いた後に残った印）を止める理由にして返す。
// found は src の印の行（ファイル → 行番号）。
func staleCatchAllMarks(found map[string][]int, consumed map[string]bool) []string {
	var problems []string
	for file, ls := range found {
		for _, l := range ls {
			if !consumed[fmt.Sprintf("%s:%d", file, l)] {
				problems = append(problems, fmt.Sprintf("%s:%d: 印が古い（この行の腕はもう対象の enum の catch-all でない）。印を消す", file, l))
			}
		}
	}
	sort.Strings(problems)
	return problems
}

// canonicalFile は symlink を辿った root からの相対パスを返す。同じ実体が src/engine_world・engine_world/src・
// engine_full/src の別名で見えるので、match-sites のパスと走査のパスをここでそろえる。
func canonicalFile(root, rel string) string {
	real, err := filepath.EvalSymlinks(filepath.Join(root, filepath.FromSlash(rel)))
	if err != nil {
		return rel
	}
	realRoot, err := filepath.EvalSymlinks(root)
	if err != nil {
		return rel
	}
	r, err := filepath.Rel(realRoot, real)
	if err != nil {
		return rel
	}
	return filepath.ToSlash(r)
}

// scanCatchAllMarks は root 配下の src の .flix にある印の行を集める（test・隠しフォルダ・build は見ない）。
func scanCatchAllMarks(root string) (map[string][]int, error) {
	found := map[string][]int{}
	err := filepath.WalkDir(root, func(p string, d fs.DirEntry, err error) error {
		if err != nil {
			return err
		}
		name := d.Name()
		if d.IsDir() {
			if p != root && (strings.HasPrefix(name, ".") || name == "build" || name == "node_modules" || name == "test") {
				return fs.SkipDir
			}
			return nil
		}
		if !strings.HasSuffix(name, ".flix") {
			return nil
		}
		b, err := os.ReadFile(p)
		if err != nil || !strings.Contains(string(b), catchAllMarkWord) {
			return err
		}
		rel, _ := filepath.Rel(root, p)
		rel = canonicalFile(root, filepath.ToSlash(rel))
		if _, seen := found[rel]; seen {
			return nil
		}
		for i, l := range strings.Split(string(b), "\n") {
			if _, ok := markReason(l); ok {
				found[rel] = append(found[rel], i+1)
			}
		}
		return nil
	})
	return found, err
}

// WhyNot: 数え方を flixlint の match-sites --max に任せない — あれは test も数えるので、
// 直さない決めの test（65 か所）が門に入り、src の進み具合が見えなくなる。
// WhyNot: 許す所の表（JSON）を持たない — 理由が腕から離れて古くなる。印は腕の隣にあり、消した腕の印は「古い印」で止まる。
// WhyNot: 索引の古さをここで見ない — match-sites はソースの中身のハッシュで索引を持ち、古ければ自分で作り直す。
func cmdEnumCatchAll(out, errOut *strings.Builder, rest []string, _ bool) int {
	list := false
	var args []string
	for _, a := range rest {
		if a == "--list" {
			list = true
		} else {
			args = append(args, a)
		}
	}
	root, _ := declRootFlag(args)
	abs := root
	if abs == "" {
		abs = repoRoot()
	}
	raw, err := os.ReadFile(filepath.Join(abs, "bin", "lint-rules", "enum-catch-all.json"))
	if err != nil {
		return orAbort(errOut, 2, err)
	}
	cfg, err := parseEnumCatchAll(raw)
	if err != nil {
		return orAbort(errOut, 2, err)
	}
	cache := map[string][]string{}
	read := func(file string) ([]string, error) {
		if ls, ok := cache[file]; ok {
			return ls, nil
		}
		b, err := os.ReadFile(filepath.Join(abs, filepath.FromSlash(file)))
		if err != nil {
			return nil, err
		}
		ls := strings.Split(string(b), "\n")
		cache[file] = ls
		return ls, nil
	}
	code := 0
	consumedAll := map[string]bool{}
	var all []catchAllMark
	perEnum := map[string]int{}
	for _, r := range cfg.Enums {
		var o, e strings.Builder
		if c := cmdRefactorRun(&o, &e, abs, []string{"match-sites", r.Enum, "--catch-all", "--json"}); c != 0 {
			fmt.Fprintf(errOut, "[enum-catch-all] %s の match-sites が落ちた: %s\n", r.Enum, strings.TrimSpace(e.String()+o.String()))
			return 2
		}
		var res struct {
			Sites []catchAllSite `json:"sites"`
		}
		if err := json.Unmarshal([]byte(o.String()), &res); err != nil {
			return orAbort(errOut, 2, fmt.Errorf("match-sites の JSON を読めない: %w", err))
		}
		for i := range res.Sites {
			res.Sites[i].File = canonicalFile(abs, res.Sites[i].File)
		}
		marks, consumed, problems := judgeCatchAllMarks(res.Sites, read)
		for k := range consumed {
			consumedAll[k] = true
		}
		all = append(all, marks...)
		perEnum[r.Enum] = len(marks)
		for _, p := range problems {
			fmt.Fprintf(errOut, "[enum-catch-all] %s: %s\n", r.Enum, p)
			code = 1
		}
	}
	found, err := scanCatchAllMarks(abs)
	if err != nil {
		return orAbort(errOut, 2, err)
	}
	for _, p := range staleCatchAllMarks(found, consumedAll) {
		fmt.Fprintf(errOut, "[enum-catch-all] %s\n", p)
		code = 1
	}
	if list {
		sort.Slice(all, func(i, j int) bool {
			if all[i].File != all[j].File {
				return all[i].File < all[j].File
			}
			return all[i].Line < all[j].Line
		})
		for _, m := range all {
			fmt.Fprintf(out, "%s:%d  %s  %s\n", m.File, m.Line, m.Owner, m.Reason)
		}
	}
	if code == 0 {
		for _, r := range cfg.Enums {
			fmt.Fprintf(out, "[enum-catch-all] %s: src の catch-all %d か所・全部に印あり\n", r.Enum, perEnum[r.Enum])
		}
	}
	return code
}

func isTestPath(p string) bool {
	for _, seg := range strings.Split(filepath.ToSlash(p), "/") {
		if seg == "test" {
			return true
		}
	}
	return false
}
