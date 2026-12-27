package main

import (
	"fmt"
	"os"
	"path/filepath"
	"strings"
	"time"

	"github.com/ababup1192/flix_game_engine/go/internal/anim"
	"github.com/ababup1192/flix_game_engine/go/internal/bgm"
	"github.com/ababup1192/flix_game_engine/go/internal/catalog"
	"github.com/ababup1192/flix_game_engine/go/internal/docrefs"
	"github.com/ababup1192/flix_game_engine/go/internal/docshape"
	"github.com/ababup1192/flix_game_engine/go/internal/f32"
	"github.com/ababup1192/flix_game_engine/go/internal/fallback"
	"github.com/ababup1192/flix_game_engine/go/internal/flixreserved"
	"github.com/ababup1192/flix_game_engine/go/internal/forbid"
	"github.com/ababup1192/flix_game_engine/go/internal/hoist"
	"github.com/ababup1192/flix_game_engine/go/internal/jargon"
	"github.com/ababup1192/flix_game_engine/go/internal/layers"
	"github.com/ababup1192/flix_game_engine/go/internal/makefiledup"
	"github.com/ababup1192/flix_game_engine/go/internal/maxlines"
	"github.com/ababup1192/flix_game_engine/go/internal/notesrotate"
	"github.com/ababup1192/flix_game_engine/go/internal/plugins"
	"github.com/ababup1192/flix_game_engine/go/internal/precommit"
	"github.com/ababup1192/flix_game_engine/go/internal/quadratic"
	"github.com/ababup1192/flix_game_engine/go/internal/recordwrap"
	"github.com/ababup1192/flix_game_engine/go/internal/shape"
	"github.com/ababup1192/flix_game_engine/go/internal/sprite"
	"github.com/ababup1192/flix_game_engine/go/internal/stateshape"
	"github.com/ababup1192/flix_game_engine/go/internal/status"
	"github.com/ababup1192/flix_game_engine/go/internal/tailcallloop"
	"github.com/ababup1192/flix_game_engine/go/internal/uioverflow"
	"github.com/ababup1192/flix_game_engine/go/internal/valuediscard"
	"github.com/ababup1192/flix_game_engine/go/internal/verbnames"
	"github.com/ababup1192/flix_game_engine/go/internal/view"
	"github.com/ababup1192/flix_game_engine/go/internal/viewperf"
	"github.com/ababup1192/flix_game_engine/go/internal/visualfloor"
	"github.com/ababup1192/flix_game_engine/go/internal/yarn"
	"github.com/ababup1192/flix_game_engine/go/internal/ztable"
)

func init() {
	register("precommit", "コミットの直前に走るゲート (bin/ の検査を束ねて裁く)", cmdPrecommit)
}

// lintOf は「(out, errOut, root, 引数) -> (終了コード, エラー)」の検査を precommit へ渡す形にする。
// WhyNot: エラーを握って 0 にしないのは、検査が死んだことを緑と見分けられなくなるため。
func lintOf(fn func(out, errOut *strings.Builder, root string, args []string) (int, error), root string) precommit.Lint {
	return func(out, errOut *strings.Builder, args []string) int {
		code, err := fn(out, errOut, root, args)
		return orAbort(errOut, code, err)
	}
}

// cmdPrecommit はコミット直前のゲート。検査の入口を集めて precommit へ渡す。
//
// WhyNot: 子プロセス (bin/fge-go <サブコマンド>) を起こさないのは、配布先で
// バイナリの置き場を当てにすることになり、fail-open の条件が 1 つ増えるため。
// 出力の並びは precommit 側が決める (検査の出力が先・ゲートの知らせが最後)。
//
// --json は止めた検査だけを bin/fge check --json と同じ並びの配列にする（人向けの文は stderr へ）。
func cmdPrecommit(out, errOut *strings.Builder, rest []string, asJSON bool) int {
	root, rest := declRootFlag(rest)
	early := false
	if len(rest) > 0 && rest[0] == "--early" {
		early, rest = true, rest[1:]
	}
	abs, err := precommit.ResolveRoot(root)
	if err != nil {
		return orAbort(errOut, 2, err)
	}

	engineDir, _ := status.ResolveEngineDir(abs)
	if e := plugins.VerifySelection(abs, engineDir, ""); e != nil {
		return orAbort(errOut, 0, e)
	}
	initial, e := plugins.VisualInitial(abs)
	if e != nil {
		return orAbort(errOut, 0, e)
	}
	if !early && initial != "" {
		if e = visualfloor.VerifyCommit(abs, initial); e != nil {
			return orAbort(errOut, 0, e)
		}
	}
	if !early {
		// WhyNot: 前の版で作ったゲーム（required でない）はコミットを止めない。lint の知らせで直してもらう。
		problems, required, e := bgm.Problems(abs)
		if e == nil && required {
			e = bgm.Gate(problems)
		}
		if e == nil {
			e = catalog.Gate(abs)
		}
		if e != nil {
			return orAbort(errOut, 0, e)
		}
	}
	lints := map[string]precommit.Lint{
		"flix-reserved": lintOf(flixreserved.Run, abs),
		"value-discard": lintOf(valuediscard.Run, abs),
		"view":          lintOf(view.Run, abs),
		"fallback":      lintOf(fallback.Run, abs),
		"jargon":        lintOf(jargon.Run, abs),
		"ui-overflow":   lintOf(uioverflow.Run, abs),
		"z-table":       lintOf(ztable.Run, abs),
		"forbid":        lintOf(forbid.Run, abs),
		"quadratic":     lintOf(quadratic.Run, abs),
		"view-perf":     lintOf(viewperf.Run, abs),
		"tailcall-loop": lintOf(tailcallloop.Run, abs),
		"hoist":         lintOf(hoist.Run, abs),
		"notes-rotate":  lintOf(notesrotate.Run, abs),
		"record-wrap":   lintOf(recordwrap.Run, abs),
		"doc-shape":     lintOf(docshape.Run, abs),
		"doc-refs":      lintOf(docrefs.Run, abs),
		"makefile-dup":  lintOf(makefiledup.Run, abs),
		"max-lines":     lintOf(maxlines.Run, abs),
		"verb-names":    lintOf(verbnames.Run, abs),
		"state-shape":   lintOf(stateshape.Run, abs),
		"catalog":       lintOf(catalog.Lint, abs),
		"enum-catch-all": func(o, e *strings.Builder, _ []string) int {
			return cmdEnumCatchAll(o, e, []string{"--root", abs}, false)
		},
		// 索引を読む検査（L1・L3・L4・L6）は飛ばさない。この検査が走るのは役の表が覆う .flix か layers.json をステージした時だけ
		// （precommit.json の when）で、その時に索引が古ければ作り直してから流す。作り直せなければ止める。
		"layers": func(o, e *strings.Builder, _ []string) int {
			return runLayersGate(o, e, abs)
		},
		"f32": func(o, e *strings.Builder, args []string) int {
			code, err := f32.Run(o, e, abs, args, f32.Options{})
			return orAbort(e, code, err)
		},
		"palette": func(o, _ *strings.Builder, _ []string) int {
			return runPalette(o, abs, false)
		},
		"yarn": func(o, e *strings.Builder, args []string) int {
			return yarn.Run(o, e, abs, args)
		},
		"sprite": func(o, e *strings.Builder, args []string) int {
			code, err := sprite.Run(o, e, abs, args)
			return orAbort(e, code, err)
		},
		"web-check": func(o, e *strings.Builder, args []string) int {
			// WhyNot: ステージの道をそのまま渡さない — 根からの相対で、検査が今いる所に頼ると別の所から呼んだ時に束を見失う。
			paths := make([]string, len(args))
			for i, a := range args {
				paths[i] = a
				if !filepath.IsAbs(a) {
					paths[i] = filepath.Join(abs, a)
				}
			}
			return cmdWebCheck(o, e, paths, false)
		},
		"shape-stale": func(o, _ *strings.Builder, args []string) int {
			return shape.StaleGate(o, abs, args)
		},
		"anim": func(o, e *strings.Builder, args []string) int {
			code, err := anim.Run(o, abs, args)
			return orAbort(e, code, err)
		},
	}

	code, err := precommit.Run(out, precommit.Options{
		Root:   abs,
		Args:   rest,
		Stdout: os.Stdout,
		Stderr: os.Stderr,
		Lints:  lints,
		JSON:   asJSON,
		Early:  early,
		Images: func(root string) int {
			var body strings.Builder
			return runImages(&body, root, false)
		},
	})
	return orAbort(errOut, code, err)
}

// runLayersGate は layers check を、索引（spans-resolved.{decl,refs}.tsv）を今のソースに合わせてから流す。
// WhyNot: 古い索引で飛ばして通さない。飛ばすと役の向きの逆・使われない pub・Internal を足したコミットが検査をすり抜けていた。
// 合っている時は java を起こさない（中身のハッシュで見る）ので、作り直しは .flix を直した時だけ。
func runLayersGate(o, e *strings.Builder, root string) int {
	why, err := layers.StaleIndex(root)
	if err != nil {
		return orAbort(e, 2, err)
	}
	if why != "" {
		start := time.Now()
		var ro, re strings.Builder
		if code := cmdRefactorRun(&ro, &re, root, []string{"index", "--decls"}); code != 0 {
			msg := strings.TrimSpace(re.String() + ro.String())
			if len(msg) > 400 {
				msg = msg[len(msg)-400:]
			}
			fmt.Fprintf(e, "[layers] 索引を作り直せなかったのでコミットを止めます（%s）: %s\n  直したら bin/fge refactor index --decls を打って、もう一度コミットする\n", why, msg)
			return 1
		}
		if still, _ := layers.StaleIndex(root); still != "" {
			fmt.Fprintf(e, "[layers] 索引を作り直しても古いままなのでコミットを止めます（%s）。bin/fge refactor index --decls --rebuild を打つ\n", still)
			return 1
		}
		fmt.Fprintf(o, "[layers] 索引を作り直しました（%.1f 秒・%s）\n", time.Since(start).Seconds(), why)
	}
	code, err := layers.Run(o, e, root, []string{"check"})
	return orAbort(e, code, err)
}
