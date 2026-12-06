package main

import (
	"encoding/json"
	"fmt"
	"os"
	"path/filepath"
	"strings"
)

func init() {
	registerEngineOnly("enum-catch-all",
		"enum の match の「その他」の腕（catch-all）が src で増えていないか（数の門。bin/lint-rules/enum-catch-all.json）",
		cmdEnumCatchAll)
}

type enumCatchAllRule struct {
	Enum   string `json:"enum"`
	MaxSrc int    `json:"maxSrc"`
}

type enumCatchAllConfig struct {
	Note  string             `json:"note"`
	Enums []enumCatchAllRule `json:"enums"`
}

// WhyNot: 数え方を flixlint の match-sites --max に任せない — あれは test も数えるので、
// 直さない決めの test（65 か所）が門に入り、src の進み具合が見えなくなる。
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
	var cfg enumCatchAllConfig
	if err := json.Unmarshal(raw, &cfg); err != nil {
		return orAbort(errOut, 2, fmt.Errorf("enum-catch-all.json を読めない: %w", err))
	}
	code := 0
	for _, r := range cfg.Enums {
		var o, e strings.Builder
		if c := cmdRefactorRun(&o, &e, abs, []string{"match-sites", r.Enum, "--catch-all", "--json"}); c != 0 {
			fmt.Fprintf(errOut, "[enum-catch-all] %s の match-sites が落ちた: %s\n", r.Enum, strings.TrimSpace(e.String()+o.String()))
			return 2
		}
		var res struct {
			Sites []struct {
				File string `json:"file"`
			} `json:"sites"`
		}
		if err := json.Unmarshal([]byte(o.String()), &res); err != nil {
			return orAbort(errOut, 2, fmt.Errorf("match-sites の JSON を読めない: %w", err))
		}
		n := 0
		for _, s := range res.Sites {
			if !isTestPath(s.File) {
				n++
			}
		}
		switch {
		case n > r.MaxSrc:
			fmt.Fprintf(errOut, "[enum-catch-all] %s: src の catch-all が %d（上限 %d）。case を足したら型で止まるよう、`case _` を使わず腕を全部書く\n", r.Enum, n, r.MaxSrc)
			code = 1
		case n < r.MaxSrc:
			fmt.Fprintf(out, "[enum-catch-all] %s: src の catch-all %d（上限 %d）。減ったので bin/lint-rules/enum-catch-all.json の maxSrc を %d へ下げる\n", r.Enum, n, r.MaxSrc, n)
		default:
			fmt.Fprintf(out, "[enum-catch-all] %s: src の catch-all %d（上限 %d）\n", r.Enum, n, r.MaxSrc)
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
