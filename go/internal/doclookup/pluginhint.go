package doclookup

import (
	"fmt"
	"io"
	"strings"

	"github.com/ababup1192/flix_game_engine/go/internal/plugins"
)

// maxPluginHint は 1 行に並べる Plugin の上限。
const maxPluginHint = 3

// writePluginHint は問いの語が Plugin の名前か summary に当たる時、出力の最後に案内を 1 行だけ足す。
// WhyNot: 当たった行を変えない・絞らない・隠さない — 入れていないゲームでも guide の行は見えるまま、案内だけ足す（人の決定）。
func writePluginHint(out io.Writer, engine, prefix, q string) {
	decls, err := plugins.Load(engine)
	if err != nil || len(decls) == 0 {
		return
	}
	var words []string
	for _, w := range strings.Fields(strings.ToLower(q)) {
		if len([]rune(w)) >= 2 {
			words = append(words, w)
		}
	}
	var parts []string
	for _, d := range decls {
		hay := strings.ToLower(d.Name + " " + d.Summary)
		for _, w := range words {
			if !strings.Contains(hay, w) {
				continue
			}
			if d.Code == plugins.CodeEngine {
				parts = append(parts, fmt.Sprintf("Plugin %s（engine 同梱）を使う: `bin/fge plugin add %s`", d.Name, d.Name))
			} else {
				parts = append(parts, fmt.Sprintf("Plugin %s（写して使う）: %splugins/%s/ を手で写す", d.Name, prefix, d.Name))
			}
			break
		}
		if len(parts) == maxPluginHint {
			break
		}
	}
	if len(parts) > 0 {
		fmt.Fprintln(out, strings.Join(parts, " ／ "))
	}
}
