// Package windowrun は、ウィンドウのあるゲームを 1 本見守り、秒数か割り込みで終わるよう頼む（bin/fge run・debug・replay）。
//
// ゲームとの約束は bin/window-run.pl と同じ: 環境変数 FGE_WINDOW_CONTROL のフォルダに、こちらが stop を、
// ゲームが started（起動した）と done（GPU とウィンドウの後片付けが済んだ）を置く。
//
// WhyNot: 時間が来ても強制終了しない — GPU の後片付けの途中で殺すと、macOS で次の起動が止まることがある。
package windowrun

import (
	"fmt"
	"io"
	"os"
	"os/exec"
	"path/filepath"
	"time"

	"github.com/ababup1192/flix_game_engine/go/internal/proctree"
)

// ControlEnv はゲームへ約束のフォルダを渡す環境変数。
const ControlEnv = "FGE_WINDOW_CONTROL"

// Unfinished は、ゲームの後片付けが済んだと確かめられない時の終了コード。続けて起動してはいけない。
const Unfinished = 124

// Options は終わりを頼むきっかけ。どれも無ければゲームが自分で閉じるまで待つ。
type Options struct {
	// After は起こしてから終わりを頼むまでの長さ（0 なら頼まない）。
	After time.Duration
	// Grace は頼んでから待つ長さ（0 なら 30 秒）。
	Grace time.Duration
	// Signals は割り込み。INT は 130、ほかは 143 で終わる。
	Signals <-chan os.Signal
	// ParentGone は呼んだ物が死んだ時に閉じる（143）。
	ParentGone <-chan struct{}
	// Stop は呼ぶ側の都合で終わりを頼む時に閉じる（ゲームの終了コードをそのまま返す）。
	Stop <-chan struct{}
	Err  io.Writer
}

// Run は cmd を流し、終わりを頼み、後片付けを待って終了コードを返す。
func Run(cmd *exec.Cmd, o Options) int {
	if o.Grace == 0 {
		o.Grace = 30 * time.Second
	}
	dir, err := os.MkdirTemp("", "fge-window-")
	if err != nil {
		fmt.Fprintln(o.Err, "[window-run]", err)
		return 2
	}
	has := func(name string) bool { _, err := os.Stat(filepath.Join(dir, name)); return err == nil }
	failed := false
	ask := func() {
		if err := os.WriteFile(filepath.Join(dir, "stop"), nil, 0o600); err != nil {
			fmt.Fprintln(o.Err, "[window-run] 停止要求を送れません:", err)
			failed = true
		}
	}
	if cmd.Env == nil {
		cmd.Env = os.Environ()
	}
	cmd.Env = append(cmd.Env, ControlEnv+"="+dir)
	proctree.Separate(cmd)
	if err := cmd.Start(); err != nil {
		_ = os.RemoveAll(dir)
		fmt.Fprintln(o.Err, "[window-run]", err)
		return 2
	}
	ended := make(chan error, 1)
	go func() { ended <- cmd.Wait() }()

	var timer, deadline <-chan time.Time
	if o.After > 0 {
		timer = time.After(o.After)
	}
	interrupt, asked, building := 0, false, false
	stop := func() {
		if !asked {
			asked = true
			ask()
			deadline = time.After(o.Grace)
		}
	}
	interrupted := func(code int) {
		if interrupt != 0 {
			return
		}
		interrupt = code
		// WhyNot: 起動の前は stop を待たない — ビルド中の子はフォルダを見ないので、Ctrl-C が効かなくなる。
		// 直後にゲームが起動しても、ゲームは同じ信号を終了要求として受ける。
		if !has("started") {
			building = true
			proctree.Terminate(cmd.Process)
		}
		stop()
	}
	parentGone, requested := o.ParentGone, o.Stop
	for {
		select {
		case err := <-ended:
			// WhyNot: started の無い子の終わりを Unfinished にしない — コンパイルの失敗と、この約束を知らない古いゲームがある。
			if (asked && !building || has("started")) && !has("done") {
				ask()
				fmt.Fprintf(o.Err, "[window-run] ゲームの解放完了を確認できません（pid=%d, %s）\n", cmd.Process.Pid, dir)
				return Unfinished
			}
			_ = os.RemoveAll(dir)
			if interrupt != 0 {
				return interrupt
			}
			if code := proctree.ExitCode(err); code != 0 {
				return code
			}
			if failed {
				return 1
			}
			return 0
		case s := <-o.Signals:
			if s == os.Interrupt {
				interrupted(130)
			} else {
				interrupted(143)
			}
		case <-parentGone:
			parentGone = nil
			interrupted(143)
		case <-requested:
			requested = nil
			stop()
		case <-timer:
			stop()
		case <-deadline:
			stage := "起動通知"
			if has("done") {
				stage = "プロセス終了"
			} else if has("started") {
				stage = "GPU 解放"
			}
			fmt.Fprintf(o.Err, "[window-run] %s を %v 待ちました。再起動を中止します。ゲームが残った場合は手動で閉じてください（pid=%d, %s）\n",
				stage, o.Grace, cmd.Process.Pid, dir)
			return Unfinished
		}
	}
}
