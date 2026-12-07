package launcher

// 手の check の結果の記録と使い回し（build/check-nudge/results/）。入力（checkfp.Sig）が前と同じなら java を起こさず前の結果を返す。
//
// WhyNot: 裏の check の結果を別に作らない。手の check が 3〜10 秒で安いので、同じ入力で 2 度流さないだけで足りる。
// WhyNot: 鍵が取れない間は流さず待つ。2 本目の java を起こすより、持ち主が書く記録を使い回す方が速くて軽い。

import (
	"bytes"
	"fmt"
	"os"
	"os/exec"
	"path/filepath"
	"strings"
	"time"

	"github.com/ababup1192/flix_game_engine/go/internal/checkfp"
	"github.com/ababup1192/flix_game_engine/go/internal/shellrun"
)

// CheckWaitMax は他の check の終わりを待つ上限。超えたら鍵なしで流す。テストが差し替える。
var CheckWaitMax = 120 * time.Second

// checkBin はこの根の検査が使う bin/flix（hook-flix-work の flixBin と同じ順: 根の物 → engine の物）。sig の flix.jar を決める。
func (l *Launcher) checkBin() string {
	for _, c := range []string{filepath.Join(l.Root, "bin", "flix"), l.script("flix")} {
		if shellrun.IsRunnable(c) {
			return c
		}
	}
	return l.script("flix")
}

// reusable は sig が同じ記録で、この呼びに返せる物。quiet でなければ全文が要る。
func (l *Launcher) reusable(sig string, quiet bool) *checkfp.Record {
	rec := checkfp.ReadRecord(l.Root, l.Root)
	if rec == nil || rec.Sig != sig {
		return nil
	}
	if rec.Source == "manual" {
		// check.log が記録より新しい時は、別の check が上書きしていて全文が記録の物でない。
		if info, err := os.Stat(l.checkLogPath()); err != nil || info.ModTime().UnixNano() > rec.At {
			return nil
		}
	}
	if quiet {
		if rec.Summary == "" && rec.Code != 0 {
			return nil
		}
		return rec
	}
	if _, err := os.Stat(l.recordLogPath(rec)); err != nil {
		return nil
	}
	return rec
}

func (l *Launcher) checkLogPath() string { return filepath.Join(l.Root, ".test-logs", "check.log") }

func (l *Launcher) recordLogPath(rec *checkfp.Record) string {
	if rec.Source == "stop" {
		return checkfp.LogPath(l.Root, l.Root)
	}
	return l.checkLogPath()
}

// replay は記録の結果を返す。記録の時刻は使い回しでも今に進める（check を打ったことに変わりはない）。
func (l *Launcher) replay(rec *checkfp.Record, quiet bool) int {
	ago := int(time.Since(time.Unix(0, rec.At)).Seconds())
	fmt.Fprintf(l.Stdout, "[check] fingerprint が前と同じ（%d 秒前の結果を返す・流し直すなら FRESH=1）\n", ago)
	if quiet {
		fmt.Fprint(l.Stdout, rec.Summary)
	} else {
		b, _ := os.ReadFile(l.recordLogPath(rec))
		l.Stdout.Write(b)
	}
	rec.At = time.Now().UnixNano()
	checkfp.WriteRecord(l.Root, l.Root, rec)
	return rec.Code
}

// takeCheckLock は鍵を取る。持ち主が生きている間は待ち、待つ間・取れた時に同じ sig の記録が出来ていればそれを返す。
// 上限を超えたら鍵なし（lock も rec も nil）で流させる。
func (l *Launcher) takeCheckLock(sig string, quiet, fresh bool) (*checkfp.Lock, *checkfp.Record) {
	deadline := time.Now().Add(CheckWaitMax)
	for {
		lk, ok := checkfp.TryLock(l.Root)
		if ok {
			if !fresh {
				if rec := l.reusable(sig, quiet); rec != nil {
					lk.Release()
					return nil, rec
				}
			}
			return lk, nil
		}
		if time.Now().After(deadline) {
			return nil, nil
		}
		time.Sleep(200 * time.Millisecond)
	}
}

// writeCheckRecord は流した結果を記録へ書く。
func (l *Launcher) writeCheckRecord(fp checkfp.FP, sig string, code int, summary string) {
	checkfp.WriteRecord(l.Root, l.Root, &checkfp.Record{
		Dir: l.Root, Sig: sig, Code: code, At: time.Now().UnixNano(),
		Summary: summary, Source: "manual", Files: fp.Hashes(),
	})
}

// explainTo は check.log の要約（と落ちた時の宣言の案内）を作る。
func (l *Launcher) explainTo(code int, logPath string) string {
	in, err := os.Open(logPath)
	if err != nil {
		return ""
	}
	defer in.Close()
	var buf bytes.Buffer
	explain := l.explainCmd(code)
	explain.Stdin, explain.Stdout, explain.Stderr = in, &buf, l.Stderr
	_ = explain.Run()
	if code != 0 {
		if tip := l.declTip(logPath); tip != "" {
			return withTipBeforeLastLine(buf.String(), tip)
		}
	}
	return buf.String()
}

// withTipBeforeLastLine は案内を最後の行（「全部直す」）の前へ差し込む。末尾へ足すと tail で見る担当から「全部直す」が切れる。
func withTipBeforeLastLine(out, tip string) string {
	body := strings.TrimRight(out, "\n")
	i := strings.LastIndex(body, "\n")
	if i < 0 || !strings.HasPrefix(body[i+1:], "→ 次の check の前に") {
		return out + tip + "\n"
	}
	return body[:i+1] + tip + "\n" + body[i+1:] + "\n"
}

func (l *Launcher) explainCmd(code int) *exec.Cmd {
	c := exec.Command(l.Self, "explain-error", "--status", fmt.Sprint(code), "--log", filepath.Join(".test-logs", "check.log"))
	c.Dir = l.Root
	return c
}
