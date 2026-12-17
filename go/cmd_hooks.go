package main

// エージェントのフックの入口。配線は .claude/settings.json（ゲームへ配る形は
// agents-pack/settings.json と agents-pack/codex-hooks.json）。
//
// WhyNot: どのフックも 0 か 2 しか返さないのは、それ以外の終了コードが
// エージェント側で「フックが壊れた」扱いになり、フックの都合で作業を止めるため。
// 2 は「stderr を Claude へ返す」の意味で、作業そのものは進む。

import (
	"bytes"
	"fmt"
	"io"
	"os"
	"strings"

	"github.com/ababup1192/flix_game_engine/go/internal/anim"
	"github.com/ababup1192/flix_game_engine/go/internal/dashboard"
	"github.com/ababup1192/flix_game_engine/go/internal/explainerror"
	"github.com/ababup1192/flix_game_engine/go/internal/hooks"
	"github.com/ababup1192/flix_game_engine/go/internal/sprite"
	"github.com/ababup1192/flix_game_engine/go/internal/status"
	"github.com/ababup1192/flix_game_engine/go/internal/uioverflow"
	"github.com/ababup1192/flix_game_engine/go/internal/view"
)

func init() {
	hooks.EngineDirOf = func(pkg string) string {
		dir, _ := status.ResolveEngineDir(pkg)
		return dir
	}
	hooks.ExplainSummary = func(root string, code int, logRel, out string) string {
		var sb strings.Builder
		c, err := explainerror.Run(&sb, root, []string{"--status", fmt.Sprint(code), "--log", logRel}, strings.NewReader(out), &lazyNames{})
		if err != nil || c != 0 {
			return ""
		}
		return sb.String()
	}
	register("hook-art-edit", "絵に関わるファイルを書いた直後の検査 (PostToolUse)", cmdHookArtEdit)
	register("hook-flix-touch", "このセッションが .flix を触った印を置く (PostToolUse)", cmdHookFlixTouch)
	register("hook-flix-work", "作業の区切りで Flix を型検査する (Stop / SubagentStop)", cmdHookFlixWork)
	register("hook-flix-edit", "保存 1 回ぶんのパッケージを bin/flix check で型検査する (手動確認用)", cmdHookFlixEdit)
	register("hook-asset-guard", "ゲームの assets/ の素材へ直に書くのを止め atelier/ を指す (PreToolUse)", cmdHookAssetGuard)
	register("hook-read-guard", "大きな .flix の丸読み (Read の範囲なし・cat) を止める (PreToolUse)", cmdHookReadGuard)
	register("hook-search-first", ".flix の名前を grep で探す最初の 1 回だけ、grep の代わりに索引（refactor usages）の答えを返す (PreToolUse)", cmdHookSearchFirst)
	register("hook-search-nudge", ".flix の名前を grep で探した後に、索引で引く道具（refactor search・show・usages）を 1 回だけ案内する (PostToolUse)", cmdHookSearchNudge)
	register("hook-art-nudge", "sprite.json の束が変わった直後に、rounds snap で見本を作る・r1 を批評させる次の 1 手を案内する (PostToolUse)", cmdHookArtNudge)
	register("hook-check-nudge", ".flix が最後の check から閾値ぶん変わったら check を 1 回同期で流し、要約の頭を載せる (PostToolUse)・--start は担当の基準を取る (SessionStart)", cmdHookCheckNudge)
	register("hook-index-warm", "探す道具の索引（refactor show・search・usages）を裏で作り始める (SessionStart)", cmdHookIndexWarm)
	register("hook-session-diet", "廃止・何もしない (古い settings.json の呼び出しを壊さないため口だけ残す)", cmdHookSessionDiet)
}

// hookCall は hook 1 回ぶんの入力。標準入力のペイロードを 1 回だけ読み、そこからゲームの根を決める。
type hookCall struct {
	root    string
	in      io.Reader
	payload hooks.Payload
}

// newHookCall はペイロードを読んでゲームの根を探す（hooks.GameRoot）。
// WhyNot: repoRoot() をそのまま根にしないのは、ゲームのリポジトリで走るときバイナリの置き場ではなく
// エージェントが作業しているゲームを見たいため。CLAUDE_PROJECT_DIR だけを信じないのは、ゲームの外
// （ワークスペースなど）で始めたセッションの hook が、ゲームの作業に 1 本も効かなくなるため。
// 標準入力が端末のときは読まない（手で打った時に入力待ちで固まらない）。
func newHookCall() hookCall {
	var data []byte
	if info, err := os.Stdin.Stat(); err == nil && info.Mode()&os.ModeCharDevice == 0 {
		data, _ = io.ReadAll(os.Stdin)
	}
	payload, _ := hooks.ReadPayload(bytes.NewReader(data))
	return hookCall{
		root:    hooks.GameRoot(payload, os.Getenv("CLAUDE_PROJECT_DIR"), repoRoot()),
		in:      bytes.NewReader(data),
		payload: payload,
	}
}

// active はこの hook が働く場所か。ゲームの外（根が見つからない）なら false で、hook は何もしないで 0 を返す
// （ゲームの外の作業を止めない）。働く時は「このセッションで hook が効いている」マーカーを置く
// （bin/fge の道具の入口の知らせが読む）。
func (c hookCall) active() bool {
	if c.root == "" {
		return false
	}
	hooks.MarkSeen(c.root, c.payload.SessionID())
	return true
}

func cmdHookArtEdit(_, errOut *strings.Builder, _ []string, _ bool) int {
	c := newHookCall()
	if !c.active() {
		return 0
	}
	root := c.root
	lints := map[string]hooks.Lint{
		"view": func(o, e *strings.Builder, args []string) int {
			code, err := view.Run(o, e, root, args)
			return orAbort(e, code, err)
		},
		"ui-overflow": func(o, e *strings.Builder, args []string) int {
			code, err := uioverflow.Run(o, e, root, args)
			return orAbort(e, code, err)
		},
		"palette": func(o, _ *strings.Builder, _ []string) int {
			return runPalette(o, root, false)
		},
		"sprite": func(o, e *strings.Builder, args []string) int {
			code, err := sprite.Run(o, e, root, args)
			return orAbort(e, code, err)
		},
		"anim": func(o, e *strings.Builder, args []string) int {
			code, err := anim.Run(o, root, args)
			return orAbort(e, code, err)
		},
	}
	return hooks.RunArtEdit(errOut, root, c.in, lints)
}

func cmdHookFlixTouch(_, errOut *strings.Builder, _ []string, _ bool) int {
	c := newHookCall()
	if !c.active() {
		return 0
	}
	if c.payload["hook_event_name"] == "PostToolUse" {
		if rules, err := hooks.LoadRules(c.root); err == nil {
			dashboard.RecordEdit(c.root, c.payload.Cwd(), c.payload.EditedPaths(rules))
		}
	}
	return hooks.RunFlixTouch(errOut, c.root, c.in)
}

func cmdHookFlixWork(_, errOut *strings.Builder, _ []string, _ bool) int {
	c := newHookCall()
	if !c.active() {
		return 0
	}
	code := hooks.RunFlixWork(errOut, c.root, c.in)
	if code == 0 && c.payload["hook_event_name"] == "Stop" {
		dashboard.NotifyLive(c.root)
	}
	return code
}

func cmdHookFlixEdit(_, errOut *strings.Builder, _ []string, _ bool) int {
	c := newHookCall()
	if !c.active() {
		return 0
	}
	return hooks.RunFlixEdit(errOut, c.root, c.in)
}

func cmdHookSessionDiet(_, errOut *strings.Builder, _ []string, _ bool) int {
	c := newHookCall()
	if !c.active() {
		return 0
	}
	return hooks.RunSessionDiet(errOut, c.root, c.in)
}

// WhyNot: 第 3 引数に repoRoot() を渡すのは、ゲームの hooks.json がまだ古く
// assetGuard・readGuard の節が無いとき、バイナリと一緒に来た規約で門を開けたままにしないため。
func cmdHookAssetGuard(_, errOut *strings.Builder, _ []string, _ bool) int {
	c := newHookCall()
	if !c.active() {
		return 0
	}
	return hooks.RunAssetGuard(errOut, c.root, repoRoot(), c.in)
}

func cmdHookIndexWarm(_, _ *strings.Builder, _ []string, _ bool) int {
	c := newHookCall()
	if !c.active() {
		return 0
	}
	hooks.WarmIndex(c.root)
	return 0
}

func cmdHookSearchFirst(out, _ *strings.Builder, _ []string, _ bool) int {
	c := newHookCall()
	if !c.active() {
		return 0
	}
	return hooks.RunSearchFirst(out, c.root, os.Getenv("CLAUDE_PROJECT_DIR"), repoRoot(), c.in)
}

func cmdHookSearchNudge(out, _ *strings.Builder, _ []string, _ bool) int {
	c := newHookCall()
	if !c.active() {
		return 0
	}
	return hooks.RunSearchNudge(out, c.root, repoRoot(), c.in)
}

func cmdHookArtNudge(out, _ *strings.Builder, _ []string, _ bool) int {
	c := newHookCall()
	if !c.active() {
		return 0
	}
	return hooks.RunArtNudge(out, c.root, repoRoot(), c.in)
}

func cmdHookReadGuard(_, errOut *strings.Builder, _ []string, _ bool) int {
	c := newHookCall()
	if !c.active() {
		return 0
	}
	return hooks.RunReadGuard(errOut, c.root, os.Getenv("CLAUDE_PROJECT_DIR"), repoRoot(), c.in)
}

func cmdHookCheckNudge(out, _ *strings.Builder, rest []string, _ bool) int {
	c := newHookCall()
	if !c.active() {
		return 0
	}
	self, err := os.Executable()
	if err != nil {
		return 0
	}
	start := len(rest) > 0 && rest[0] == "--start"
	return hooks.RunCheckNudge(out, c.root, repoRoot(), self, start, c.in)
}
