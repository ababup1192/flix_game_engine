package scopes

import (
	"bufio"
	"fmt"
	"os"
	"path/filepath"
	"regexp"
	"sort"
	"strings"

	"github.com/ababup1192/flix_game_engine/go/internal/layers"
)

var (
	modHeadRe = regexp.MustCompile("^## (\\S+) — `([^`]+)`")
	pubRe     = regexp.MustCompile(`^\s+` + "`" + `pub\s+(?:(?:opaque|lawful|sealed)\s+)*(?:def|enum|type\s+alias|type|trait|eff)\s+([A-Za-z_][A-Za-z0-9_]*)`)
)

// ReadDigest は engine の根の docs/api-digest/*.md の Mod（## Mod — `path`）と pub の宣言名を読む。
func ReadDigest(engine string) ([]Entry, error) {
	files, _ := filepath.Glob(filepath.Join(engine, "docs", "api-digest", "*.md"))
	sort.Strings(files)
	if len(files) == 0 {
		return nil, fmt.Errorf("%s/docs/api-digest/*.md がありません", engine)
	}
	var out []Entry
	for _, f := range files {
		fh, err := os.Open(f)
		if err != nil {
			return nil, err
		}
		sc := bufio.NewScanner(fh)
		sc.Buffer(make([]byte, 1<<20), 1<<24)
		cur := -1
		for sc.Scan() {
			line := sc.Text()
			if m := modHeadRe.FindStringSubmatch(line); m != nil {
				out = append(out, Entry{Mod: m[1], Path: m[2]})
				cur = len(out) - 1
				continue
			}
			if cur >= 0 {
				if m := pubRe.FindStringSubmatch(line); m != nil {
					out[cur].Pubs = append(out[cur].Pubs, m[1])
				}
			}
		}
		fh.Close()
		if err := sc.Err(); err != nil {
			return nil, err
		}
	}
	return out, nil
}

// Cover は規則・例外・古い口・予定の束・プラグインの宣言を digest に照らし、直す所を返す（無ければ空）。
// 効かない規則（どの Mod でも最初に当たらない）と消せる例外（規則だけで同じ振り先になる）も止める。
func (m *Manifest) Cover(entries []Entry) []string {
	var out []string
	known := map[string]bool{}
	for _, s := range m.Scopes {
		known[s] = true
	}
	if !known[Core] {
		out = append(out, "scopes に core がありません")
	}
	for i, r := range m.Rules {
		if !known[r.Scope] {
			out = append(out, fmt.Sprintf("規則 %d の scope %q は scopes にありません", i, r.Scope))
		}
	}
	for k, s := range m.Exceptions {
		if !known[s] {
			out = append(out, fmt.Sprintf("例外 %s の scope %q は scopes にありません", k, s))
		}
	}
	for topic, ss := range m.TopicScopes {
		for _, s := range ss {
			if !known[s] {
				out = append(out, fmt.Sprintf("topicScopes %s の scope %q は scopes にありません", topic, s))
			}
		}
	}
	byMod := map[string]Entry{}
	won := make([]int, len(m.Rules))
	for _, e := range entries {
		byMod[e.Mod] = e
		a := m.Assign(e)
		if a.Origin == "" {
			out = append(out, fmt.Sprintf("%s（%s）の origin が決まりません", e.Mod, e.Path))
		}
		if !known[a.Scope] {
			out = append(out, fmt.Sprintf("%s の scope %q は scopes にありません", e.Mod, a.Scope))
		}
		if _, i := m.byRule(e.Path); i >= 0 {
			won[i]++
		}
	}
	for i, n := range won {
		if n == 0 {
			out = append(out, fmt.Sprintf("規則 %d（%s %v → %s）は効いていません（どの Mod でも最初に当たらない）", i, m.Rules[i].Where, m.Rules[i].Heads, m.Rules[i].Scope))
		}
	}
	keys := make([]string, 0, len(m.Exceptions))
	for k := range m.Exceptions {
		keys = append(keys, k)
	}
	sort.Strings(keys)
	for _, k := range keys {
		mod, name, isDecl := strings.Cut(k, ".")
		e, ok := byMod[mod]
		if !ok {
			out = append(out, fmt.Sprintf("例外 %s の Mod %s は digest にありません", k, mod))
			continue
		}
		if isDecl {
			found := false
			for _, p := range e.Pubs {
				found = found || p == name
			}
			if !found {
				out = append(out, fmt.Sprintf("例外 %s の宣言 %s は %s の pub にありません", k, name, mod))
			}
			if s, _ := m.byRule(e.Path); s == m.Exceptions[k] {
				out = append(out, fmt.Sprintf("例外 %s は規則だけで同じ振り先（%s）になるので消せます", k, s))
			}
			continue
		}
		if s, _ := m.byRule(e.Path); s == m.Exceptions[k] {
			out = append(out, fmt.Sprintf("例外 %s は規則だけで同じ振り先（%s）になるので消せます", k, s))
		}
	}
	legacy := make([]string, 0, len(m.Legacy))
	for k := range m.Legacy {
		legacy = append(legacy, k)
	}
	sort.Strings(legacy)
	for _, k := range legacy {
		mod, name, isDecl := strings.Cut(k, ".")
		e, ok := byMod[mod]
		if !ok {
			out = append(out, fmt.Sprintf("legacy %s の Mod %s は digest にありません", k, mod))
			continue
		}
		if isDecl {
			found := false
			for _, p := range e.Pubs {
				found = found || p == name
			}
			if !found {
				out = append(out, fmt.Sprintf("legacy %s の宣言 %s は %s の pub にありません", k, name, mod))
			}
		}
	}
	for name, p := range m.PlannedOrigin {
		for _, mod := range p.Mods {
			if _, ok := byMod[mod]; !ok {
				out = append(out, fmt.Sprintf("plannedOrigin %s の Mod %s は digest にありません", name, mod))
			}
		}
	}
	return append(out, m.CheckPlugins()...)
}

// CheckPlanned は plannedOrigin の束ごとに、束の外の engine の Mod（src）から束の Mod への参照数を数え、凍結と照らす。
// 増えたら止める（逆向きが増える）。減った時も凍結を下げるよう返す（layers の frozen と同じ形）。
func (m *Manifest) CheckPlanned(ix *layers.Index) []string {
	var out []string
	names := make([]string, 0, len(m.PlannedOrigin))
	for n := range m.PlannedOrigin {
		names = append(names, n)
	}
	sort.Strings(names)
	for _, name := range names {
		p := m.PlannedOrigin[name]
		in := map[string]bool{}
		for _, mod := range p.Mods {
			in[mod] = true
		}
		// 同じ（ファイル, 宣言）の参照は 1 件に数える（呼び出し 1 つが def-use と arg の 2 行になるため）。
		seen := map[layers.Ref]bool{}
		for _, r := range ix.Refs {
			if strings.HasPrefix(r.File, "test/") || strings.Contains(r.File, "/test/") {
				continue
			}
			target := strings.SplitN(r.Sym, ".", 2)[0]
			if !in[target] || in[ix.TopMod(r.File)] {
				continue
			}
			if _, ok := ix.DeclFile[r.Sym]; !ok {
				continue
			}
			seen[r] = true
		}
		n := len(seen)
		switch {
		case n > p.FrozenRefs:
			out = append(out, fmt.Sprintf("plannedOrigin %s: engine の他の Mod からの参照が %d 件に増えました（凍結 %d）。逆向きを増やさない", name, n, p.FrozenRefs))
		case n < p.FrozenRefs:
			out = append(out, fmt.Sprintf("plannedOrigin %s: 参照が %d 件に減りました。scopes.json の frozenRefs を %d へ下げる", name, n, n))
		}
	}
	return out
}
