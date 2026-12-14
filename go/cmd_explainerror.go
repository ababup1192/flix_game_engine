package main

import (
	"os"
	"strings"
	"sync"

	"github.com/ababup1192/flix_game_engine/go/internal/doclookup"
	"github.com/ababup1192/flix_game_engine/go/internal/explainerror"
)

func init() {
	register("explain-error", "flix check / test の出力を要約し、根・use 漏れ・近い名前・処方箋を添える (標準入力)", cmdExplainError)
}

// cmdExplainError はパイプのフィルタ。
//
// --json は checkres の 1 件の並び。--at <file[:行]> は保存したログからそのブロックだけを全文で出す。
func cmdExplainError(out, errOut *strings.Builder, rest []string, _ bool) int {
	code, err := explainerror.Run(out, repoRoot(), rest, os.Stdin, &lazyNames{})
	return orAbort(errOut, code, err)
}

// lazyNames は名前の表を最初に引かれた時に 1 回だけ読む（緑の check では読まない）。
//
// WhyNot: 表の構築（api-digest の md 読み＋jar の zip 読み）は落ちた時だけ払う。explain-error は毎回別プロセスで起きる。
type lazyNames struct {
	once  sync.Once
	table *doclookup.NameTable
}

func (l *lazyNames) load() *doclookup.NameTable {
	l.once.Do(func() {
		engine, _ := lookupEngine("")
		game, _ := os.Getwd()
		l.table = doclookup.LoadFixNames(engine, game)
	})
	return l.table
}

func (l *lazyNames) IsAPIMod(mod string) bool {
	t := l.load()
	return t != nil && t.IsAPIMod(mod)
}

func (l *lazyNames) HasAPIName(mod, ident string) bool {
	t := l.load()
	if t == nil {
		return false
	}
	for _, n := range t.Exact(mod, ident) {
		if n.Kind == doclookup.KindAPI {
			return true
		}
	}
	return false
}

func (l *lazyNames) Near(q explainerror.NearQuery) string {
	t := l.load()
	if t == nil {
		return ""
	}
	return t.FixHint(doclookup.FixQuery{Kind: q.Kind, Mod: q.Mod, Ident: q.Ident, RootFiles: q.RootFiles})
}
