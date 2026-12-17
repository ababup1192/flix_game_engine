package main

import (
	"fmt"
	"github.com/ababup1192/flix_game_engine/go/internal/fgehome"
	"path/filepath"
	"strings"

	"github.com/ababup1192/flixlint/go/refactor"
)

// refactorRun は flixlint の入口（テストで差し替える）。
var refactorRun = refactor.Run

// runGuarded は refactor.Run が索引の古さで落ちた（行が減った .flix の宣言の行を引いて範囲の外に出る）時、
// 宣言の索引を作り直して 1 回だけ引き直す。
// WhyNot: flixlint v0.10.0 の show は古い索引の行を範囲の検査より先に引いて panic し、作り直す道（declSet.show）に着かない。
// 上流で直るまでここで受ける。索引の古さ以外の panic は握らずそのまま落とす。
func runGuarded(out, errOut *strings.Builder, root string, rest []string, opts refactor.Options) (code int) {
	// 新規作成直後の index と show は同じ spans-*.tsv.tmp を使う。
	// 読み取りでも古い索引を作り直すため、再試行まで同じ鍵を保持する。
	unlock, err := fgehome.Lock(filepath.Join(root, "build", "refactor", ".index.lock"), opts.Log)
	if err != nil {
		fmt.Fprintf(errOut, "refactor: 索引のロックを取得できません: %v\n", err)
		return 2
	}
	defer unlock()
	var o, e strings.Builder
	panicked := func() (p any) {
		defer func() {
			if r := recover(); r != nil {
				if !isIndexRangePanic(r) {
					panic(r)
				}
				p = r
			}
		}()
		code = refactorRun(&o, &e, root, rest, opts)
		return nil
	}()
	if panicked == nil {
		out.WriteString(o.String())
		errOut.WriteString(e.String())
		return code
	}
	fmt.Fprintln(errOut, "[refactor] 索引が今の .flix より古い（行が減った）ので、宣言の索引を作り直して引き直します")
	if c := refactorRun(out, errOut, root, []string{"index", "--decls"}, opts); c != 0 {
		return c
	}
	return refactorRun(out, errOut, root, rest, opts)
}

func isIndexRangePanic(r any) bool {
	err, ok := r.(error)
	return ok && strings.Contains(err.Error(), "index out of range")
}
