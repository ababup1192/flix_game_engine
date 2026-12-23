package launcher

import (
	"context"
	"fmt"
	"io"
	"net/http"
	"net/url"
	"os"
	"os/exec"
	"os/signal"
	"strconv"
	"syscall"
	"time"

	"github.com/ababup1192/flix_game_engine/go/internal/proctree"
	"github.com/ababup1192/flix_game_engine/go/internal/windowrun"
)

// watch は fge-go を args で流し、ウィンドウの後片付けまで見守る。
func (l *Launcher) watch(args []string, env map[string]string, o windowrun.Options) int {
	signals := make(chan os.Signal, 1)
	signal.Notify(signals, os.Interrupt, syscall.SIGTERM, syscall.SIGHUP)
	defer signal.Stop(signals)
	ctx, cancel := context.WithCancel(context.Background())
	defer cancel()
	o.Signals, o.ParentGone, o.Err = signals, proctree.ParentGone(ctx), l.Stderr
	cmd := exec.Command(l.Self, args...)
	cmd.Dir, cmd.Env = l.Root, withEnv(os.Environ(), env)
	cmd.Stdout, cmd.Stderr = l.Stdout, l.Stderr
	return windowrun.Run(cmd, o)
}

// RunFor は run か debug（command）を見守り、seconds 秒で終える（0 なら閉じられるまで待つ）。形の組み直しと jar 作りも秒数に入る。
func (l *Launcher) RunFor(seconds float64, command string, args []string) int {
	return l.watch(append([]string{command}, args...), nil, windowrun.Options{After: time.Duration(seconds * float64(time.Second))})
}

// replayTries は命令口が開くのを 1 秒おきに待つ回数。
const replayTries = 300

// Replay は DEBUG で起動し、flow を流した World の列を F8 の止めた画面へ入れる。perf なら塗って測った列を入れる。
//
// WhyNot: 新しいウィンドウを作らない — F8 の止めた画面（←→・ホイール・注釈）をそのまま使う。
func (l *Launcher) Replay(flow string, perf bool, port int, vars map[string]string) int {
	stop, ended := make(chan struct{}), make(chan int, 1)
	env := merge(map[string]string{"DEBUG_HTTP_PORT": strconv.Itoa(port)}, vars)
	go func() { ended <- l.watch([]string{"debug"}, env, windowrun.Options{Stop: stop}) }()
	base := fmt.Sprintf("http://127.0.0.1:%d", port)
	client := &http.Client{Timeout: 5 * time.Second}
	for try := 0; ; try++ {
		if res, err := client.Get(base + "/help"); err == nil {
			res.Body.Close()
			if res.StatusCode < 400 {
				break
			}
		}
		if try >= replayTries {
			fmt.Fprintf(l.Stderr, "命令口（127.0.0.1:%d）が開かない\n", port)
			close(stop)
			<-ended
			return 1
		}
		select {
		case code := <-ended:
			fmt.Fprintln(l.Stderr, "ゲームが起動の途中で終わった")
			if code == 130 || code == 143 || code == windowrun.Unfinished {
				return code
			}
			return 1
		case <-time.After(time.Second):
		}
	}
	// 長い flow は全部流し終えてから答えるので、待つ長さを決めない。
	res, err := http.Post(replayURL(base, flow, perf), "", nil)
	if err != nil {
		fmt.Fprintln(l.Stderr, "replay:", err)
	} else {
		_, _ = io.Copy(l.Stdout, res.Body)
		res.Body.Close()
	}
	fmt.Fprintln(l.Stdout, "止めた画面: ← → で動く・Home/End・P 再生・C 自由カメラ（ホイール・中ボタンのドラッグ）・[ ] 重いコマへ・F8 で抜ける。ウィンドウを閉じると終わる")
	return <-ended
}

func replayURL(base, flow string, perf bool) string {
	path := url.QueryEscape(flow)
	if perf {
		return base + "/perf?path=" + path + "&halt=1"
	}
	return base + "/flow?path=" + path + "&apply=1&halt=1"
}
