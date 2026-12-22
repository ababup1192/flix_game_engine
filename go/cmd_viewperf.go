package main

import (
	"fmt"
	"strings"

	"github.com/ababup1192/flix_game_engine/go/internal/viewperf"
)

func init() {
	// WhyNot: engineOnly にしないのは、遅い View を書くのは配った先のゲームで、検査もそこで効かせるため。
	register("view-perf",
		"毎コマ通る View（Resources.view に渡した式から届く def）の中で、Scene3d.staticGroup・Mesh3d.from*・材質を作っていないか。索引は bin/fge refactor の物（古ければ作り直す）",
		cmdViewPerf)
	// WhyNot: 索引の作り直しを viewperf の中に持たないのは、refactor の本体が main package にあるため。
	viewperf.Refresh = refreshSpansIndex
}

func cmdViewPerf(out, errOut *strings.Builder, rest []string, _ bool) int {
	root, rest := declRootFlag(rest)
	code, err := viewperf.Run(out, errOut, root, rest)
	return orAbort(errOut, code, err)
}

// refreshSpansIndex は pkgDir の索引（build/refactor/spans-resolved.tsv）を、ソースが新しければ作り直す。
// search は宣言だけを更新できる。呼び出しを読むため、resolved 本体の鍵を照合する。
func refreshSpansIndex(pkgDir string) error {
	var o, e strings.Builder
	if code := cmdRefactorRun(&o, &e, pkgDir, []string{"index", "--stage", "resolved"}); code != 0 {
		msg := strings.TrimSpace(e.String())
		if len(msg) > 300 {
			msg = msg[len(msg)-300:]
		}
		return fmt.Errorf("refactor が終了コード %d: %s", code, msg)
	}
	return nil
}
