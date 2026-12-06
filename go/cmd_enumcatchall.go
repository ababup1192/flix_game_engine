package main

import (
	"encoding/json"
	"fmt"
	"os"
	"path/filepath"
	"sort"
	"strings"
)

func init() {
	registerEngineOnly("enum-catch-all",
		"enum の match の「その他」の腕（catch-all）が src の表（bin/lint-rules/enum-catch-all.json の allowed）と合っているか",
		cmdEnumCatchAll)
}

type enumCatchAllEnum struct {
	Enum string `json:"enum"`
}

type enumCatchAllAllowed struct {
	Def    string `json:"def"`
	Enum   string `json:"enum"`
	Reason string `json:"reason"`
	Count  int    `json:"count"` // 1 つの def にある catch-all の数。省略は 1
}

type enumCatchAllConfig struct {
	Note    string                `json:"note"`
	Enums   []enumCatchAllEnum    `json:"enums"`
	Allowed []enumCatchAllAllowed `json:"allowed"`
}

// catchAllSite は match-sites が返す 1 か所のうち、門が見る欄。Owner は Mod.def。
type catchAllSite struct {
	File  string `json:"file"`
	Line  int    `json:"line"`
	Owner string `json:"owner"`
}

// parseEnumCatchAll は設定を読み、表の形（理由が空・enum が設定に無い・同じ def の重複・count が負）を読み込みで止める。
func parseEnumCatchAll(raw []byte) (enumCatchAllConfig, error) {
	var cfg enumCatchAllConfig
	if err := json.Unmarshal(raw, &cfg); err != nil {
		return cfg, fmt.Errorf("enum-catch-all.json を読めない: %w", err)
	}
	known := map[string]bool{}
	for _, e := range cfg.Enums {
		known[e.Enum] = true
	}
	seen := map[string]bool{}
	for i := range cfg.Allowed {
		a := &cfg.Allowed[i]
		switch {
		case strings.TrimSpace(a.Reason) == "":
			return cfg, fmt.Errorf("enum-catch-all.json: allowed の %s に reason が無い（理由が型で言えない物は表へ入れない）", a.Def)
		case !known[a.Enum]:
			return cfg, fmt.Errorf("enum-catch-all.json: allowed の %s の enum %q が enums に無い", a.Def, a.Enum)
		case a.Count < 0:
			return cfg, fmt.Errorf("enum-catch-all.json: allowed の %s の count が負", a.Def)
		}
		if a.Count == 0 {
			a.Count = 1
		}
		k := a.Enum + " " + a.Def
		if seen[k] {
			return cfg, fmt.Errorf("enum-catch-all.json: allowed に %s（%s）が 2 つある。1 つにして count で数える", a.Def, a.Enum)
		}
		seen[k] = true
	}
	return cfg, nil
}

// judgeEnumCatchAll は src の catch-all を表と突き合わせ、止める理由を返す。
// 増えた・表に無い def は「腕を全部書く」へ、減った・消えた表の行は「表を縮める」へ向ける（表が古いまま残らない）。
func judgeEnumCatchAll(enum string, allowed []enumCatchAllAllowed, sites []catchAllSite) []string {
	want := map[string]int{}
	for _, a := range allowed {
		if a.Enum == enum {
			want[a.Def] = a.Count
		}
	}
	got := map[string][]catchAllSite{}
	for _, s := range sites {
		if !isTestPath(s.File) {
			got[s.Owner] = append(got[s.Owner], s)
		}
	}
	var problems []string
	for def, ss := range got {
		w, listed := want[def]
		where := make([]string, len(ss))
		for i, s := range ss {
			where[i] = fmt.Sprintf("%s:%d", s.File, s.Line)
		}
		sort.Strings(where)
		switch {
		case !listed:
			problems = append(problems, fmt.Sprintf("%s: %s の catch-all が表に無い（%s）。腕を全部書く。理由が型で言える時だけ表（allowed）へ", enum, def, strings.Join(where, "・")))
		case len(ss) > w:
			problems = append(problems, fmt.Sprintf("%s: %s の catch-all が %d（表は %d・%s）。腕を全部書く。理由が型で言える時だけ表の count を上げる", enum, def, len(ss), w, strings.Join(where, "・")))
		}
	}
	for def, w := range want {
		n := len(got[def])
		switch {
		case n == 0:
			problems = append(problems, fmt.Sprintf("%s: %s の catch-all が無くなった。表（allowed）から消す", enum, def))
		case n < w:
			problems = append(problems, fmt.Sprintf("%s: %s の catch-all が %d へ減った。表の count を %d へ下げる", enum, def, n, n))
		}
	}
	sort.Strings(problems)
	return problems
}

// WhyNot: 上限の数（maxSrc）を別に持たない — 表の合計と二重になり、片方だけ直して食い違う。
// 数えるのは src だけ（test は取り出しの Some/None で直さない決め）。
// WhyNot: 索引の古さをここで見ない — match-sites はソースの中身のハッシュで索引を持ち、古ければ自分で作り直す。
func cmdEnumCatchAll(out, errOut *strings.Builder, rest []string, _ bool) int {
	root, _ := declRootFlag(rest)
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
	code := 0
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
		problems := judgeEnumCatchAll(r.Enum, cfg.Allowed, res.Sites)
		for _, p := range problems {
			fmt.Fprintf(errOut, "[enum-catch-all] %s\n", p)
			code = 1
		}
		if len(problems) == 0 {
			rows, total := 0, 0
			for _, a := range cfg.Allowed {
				if a.Enum == r.Enum {
					rows++
					total += a.Count
				}
			}
			fmt.Fprintf(out, "[enum-catch-all] %s: src の catch-all %d か所・表 %d 行と一致\n", r.Enum, total, rows)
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
