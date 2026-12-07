package main

import (
	"fmt"
	"strings"

	"github.com/ababup1192/flix_game_engine/go/internal/layers"
	"github.com/ababup1192/flix_game_engine/go/internal/scopes"
)

func init() {
	registerEngineOnly("scope",
		"engine の Mod を分野（scope）と出どころ（origin）に振る表（bin/lint-rules/scopes.json）: draft（今の規則で振った数と一覧）・check（全 Mod が振られるか・効かない規則・消せる例外・plannedOrigin の凍結）",
		cmdScope)
}

func cmdScope(out, errOut *strings.Builder, rest []string, _ bool) int {
	root, rest := declRootFlag(rest)
	if len(rest) == 0 || (rest[0] != "draft" && rest[0] != "check") {
		fmt.Fprintln(errOut, "usage: bin/fge scope draft|check [--root <engine の根>]")
		return 2
	}
	m, err := scopes.LoadEngine(root)
	if err != nil {
		return orAbort(errOut, 0, err)
	}
	entries, err := scopes.ReadDigest(root)
	if err != nil {
		return orAbort(errOut, 0, err)
	}
	if rest[0] == "draft" {
		m.Draft(out, entries)
		return 0
	}
	problems := m.Cover(entries)
	if ix, err := layers.LoadIndex(root); err != nil {
		fmt.Fprintf(out, "[scope] plannedOrigin の凍結は索引が無いので飛ばしました（%v）\n", err)
	} else {
		problems = append(problems, m.CheckPlanned(ix)...)
	}
	for _, p := range problems {
		fmt.Fprintf(errOut, "[scope] %s\n", p)
	}
	if len(problems) > 0 {
		fmt.Fprintf(errOut, "[scope] %d 件\n", len(problems))
		return 1
	}
	fmt.Fprintf(out, "[scope] OK（Mod %d・規則 %d・例外 %d・legacy %d）\n", len(entries), len(m.Rules), len(m.Exceptions), len(m.Legacy))
	return 0
}
