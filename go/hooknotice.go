package main

// Claude から呼ばれているのに、このセッションで hook が効いていない時の知らせ。
//
// Claude Code が settings.json を読むのはセッションを始めたフォルダだけなので、ゲームの外
// （ワークスペースなど）で始めて途中で new-game したゲームでは、ゲームの hook（索引の案内・丸読みの止め・
// 型検査）が 1 本も効かない。エンジンの側から設定は変えられないので、必ず打たれる bin/fge の入口で知らせる。
//
// WhyNot: 道具ごとには書かない。入口 1 か所に置くのは、道具を足すたびに書き忘れて穴が空くため。
// 各セッション 1 回だけにするのは、毎回出すと本文の邪魔になり読まれなくなるため。

import (
	"fmt"
	"io"
	"os"
	"path/filepath"

	"github.com/ababup1192/flix_game_engine/go/internal/hooks"
)

// hookNoticeCmds はゲームの最初の 10 分に打たれる道具。
//
// WhyNot: status を入れない。SessionStart の hook が status と hook-index-warm（マーカーを置く側）を並べて
// 同時に走らせるので、status がマーカーより先に走り、hook が効いているセッションにも知らせてしまう。
var hookNoticeCmds = map[string]bool{
	"check": true, "test": true, "run": true, "render": true,
	"src": true, "guide": true, "module": true, "api": true,
}

// warmIndex は索引を裏で作り始める口。
// WhyNot: 変数にするのは、テストの実行ファイル自身を `refactor index` で起こす（WarmIndex は os.Executable を使う）のを避けるため。
var warmIndex = hooks.WarmIndex

// announceMissingHooks は hook が効いていないセッションなら、3 行を stderr へ出して索引を裏で作り始める。
// 環境変数 CLAUDECODE と CLAUDE_CODE_SESSION_ID が無い（Claude Code でない・Codex）時は何もしない。
func announceMissingHooks(cmd string, stderr io.Writer) {
	if !hookNoticeCmds[cmd] || os.Getenv("CLAUDECODE") != "1" || os.Getenv("FGE_NO_HOOK_NOTICE") == "1" {
		return
	}
	session := os.Getenv("CLAUDE_CODE_SESSION_ID")
	if session == "" {
		return
	}
	cwd, _ := os.Getwd()
	root := hooks.GameRootFromDir(cwd)
	if root == "" && hooks.IsGameRoot(repoRoot()) {
		root = repoRoot()
	}
	// engine のリポは自分の settings.json で hook を持つので、ゲームの知らせは出さない。
	// templates/*/ のように engine の根の下にある子パッケージも同じ（根から上へ辿って engine の根に当たれば黙る）。
	if root == "" || underEngineRepo(root) || isEngineRepo(repoRoot()) {
		return
	}
	if !hooks.ClaimHookNotice(root, session) {
		return
	}
	warm := hookWarmCmds[cmd]
	for _, line := range hookNoticeLines(filepath.Base(root), cwd, warm) {
		fmt.Fprintln(stderr, line)
	}
	if warm {
		warmIndex(root)
	}
}

// hookWarmCmds は知らせた時に索引を裏で作り始める道具。
// WhyNot: run・render・test では起こさない。java を起こす重い処理で、ゲームの fps やメモリを測る最中に混ざると数字が乱れるため。
var hookWarmCmds = map[string]bool{"check": true, "src": true, "guide": true, "module": true, "api": true}

// underEngineRepo は dir かその上のどれかが engine のリポか。
func underEngineRepo(dir string) bool {
	for d := dir; ; d = filepath.Dir(d) {
		if isEngineRepo(d) {
			return true
		}
		if filepath.Dir(d) == d {
			return false
		}
	}
}

// hookNoticeLines は知らせの 3 行。FGE_NO_HOOK_NOTICE=1 で知らせも索引の裏作りも止まる。
func hookNoticeLines(game, cwd string, warming bool) []string {
	tail := "現状は `bin/fge status`。"
	if warming {
		tail += "索引を裏で作っています（FGE_NO_HOOK_NOTICE=1 でこの知らせと裏作りを止める）。"
	}
	return []string{
		fmt.Sprintf("[fge] このセッションでは %s の hook と skills が効いていません（いるフォルダ: %s）。続けるなら `fge open %s` で開き直してください。", game, cwd, game),
		"[fge] このまま続けるなら: .flix は `bin/fge refactor show|search|outline` で読む（cat・sed -n で丸読みしない）。",
		"[fge] .flix を直したら `bin/fge check`。文書は丸ごと読まず `bin/fge guide <語>`・`bin/fge api <名前>`で引く。" + tail,
	}
}
