package hooks

// hook-check-nudge (PostToolUse・Write / Edit / MultiEdit / Bash、SessionStart の --start) — 最後の check から .flix が
// 閾値ぶん変わったら、その呼びの中で check を 1 回だけ同期で流し、要約の頭を次の道具の結果に載せる。止めない（いつも 0）。
//
// 数え方は 1 つ: 根の今の fingerprint と、最後の check の記録（checkfp.Record。誰が打った check でも進む）との差。
// 記録が担当の始まり（SessionStart の基準）より古い時は、基準を相手にする（前の日の記録で最初の 1 手から流さないため）。
// 結果は launcher.Check が記録へ書くので、後で手で打つ check と Stop（hook-flix-work）は使い回せる。
//
// WhyNot: 「check を打て」と指示する 1 行にしない。同じ作りの hook-art-nudge は 6〜10 回届いて 0 回従われた。答え（流した結果の頭）を渡す。
// WhyNot: hook は鍵（checkfp.Lock）を取らない。取ったまま子の check を起こすと、子の launcher.Check が同じ鍵を取れず待つか流れなくなる。
// WhyNot: 時間切れは heavy へ SIGTERM を送り、heavy に java のグループを止めさせる。heavy は子を別のグループへ入れるので、
// hook が heavy だけを SIGKILL すると java が孤児で残る。
// WhyNot: 最初の呼びが書き込みそのものの時も基準へ入れず変化に数える。基準に入ると一度も流れない。

import (
	"context"
	"encoding/json"
	"fmt"
	"io"
	"os"
	"os/exec"
	"path/filepath"
	"strings"
	"syscall"
	"time"

	"github.com/ababup1192/flix_game_engine/go/internal/checkfp"
	"github.com/ababup1192/flix_game_engine/go/internal/explainerror"
)

// CheckNudge は hook-check-nudge の設定（bin/lint-rules/hooks.json の checkNudge）。
type CheckNudge struct {
	Enabled bool `json:"enabled"`
	// MinFiles 以上変わった、または 1 つ以上が MinAgeSec 変わったままなら流す。
	MinFiles  int `json:"minFiles"`
	MinAgeSec int `json:"minAgeSec"`
	// MinGapSec は前に流してからの最短の間隔。
	MinGapSec int `json:"minGapSec"`
	// SyncMaxSec は同期の check を待つ上限。超えたら止めて 1 行だけ出す。
	SyncMaxSec int `json:"syncMaxSec"`
	// StateDir は状態と log の置き場（根からの相対）。
	StateDir string             `json:"stateDir"`
	Messages CheckNudgeMessages `json:"messages"`
	// Early は check が緑の時の先出し（checkearly.go）。無ければ出さない。
	Early *CheckNudgeEarly `json:"early"`
}

// CheckNudgeMessages は出す文。{n} 変わった数・{sec} 流した秒・{head} 要約の頭・{keepGoing} 未定義だけの時の足し文・{lines} 根の最初の 2 行。
type CheckNudgeMessages struct {
	Ran       string `json:"ran"`
	Green     string `json:"green"`
	Timeout   string `json:"timeout"`
	Busy      string `json:"busy"`
	KeepGoing string `json:"keepGoing"`
}

// テストが差し替える口。
var (
	checkNudgeNow = time.Now
	// nudgeSyncMax は同期の check を待つ上限。
	nudgeSyncMax = func(g *CheckNudge) time.Duration { return time.Duration(g.SyncMaxSec) * time.Second }
	// nudgeKillGrace は SIGTERM から SIGKILL までの待ち。
	nudgeKillGrace = 2 * time.Second
	// nudgeCheckCmd は同期の check を起こす命令（heavy の短い枠を通した自分の check）。
	nudgeCheckCmd = func(self, root string) *exec.Cmd {
		c := exec.Command(self, "heavy", "--short", self, "check")
		c.Dir = root
		return c
	}
	// nudgeHeavyFree は heavy の枠に空きがあるか（見られなければ空きありとして流す）。
	nudgeHeavyFree = func(self string) bool {
		ctx, cancel := context.WithTimeout(context.Background(), 3*time.Second)
		defer cancel()
		b, err := exec.CommandContext(ctx, self, "heavy", "--status", "--json").Output()
		if err != nil {
			return true
		}
		var s struct {
			Slots []struct {
				Held  bool `json:"held"`
				Alive bool `json:"alive"`
			} `json:"slots"`
		}
		if json.Unmarshal(b, &s) != nil || len(s.Slots) == 0 {
			return true
		}
		for _, sl := range s.Slots {
			if !sl.Held || !sl.Alive {
				return true
			}
		}
		return false
	}
)

type nudgeAgent struct {
	StartedAt int64             `json:"startedAt"`
	Base      map[string]string `json:"base"`
	// Last は前の hook の時の作業ツリー（Bash の後の差を、この担当が触った物として数えるための基準）。
	Last map[string]string `json:"last,omitempty"`
	// Touched はこの担当が触った .flix（根からの相対）。early の範囲。
	Touched []string `json:"touched,omitempty"`
	// EarlyShownSig は early を出した時の check の記録の Sig。記録でなく担当ごとの state に持つのは、並行の担当・Stop の check が記録を書き直すと印が消えるため。
	EarlyShownSig string `json:"earlyShownSig,omitempty"`
	// EarlySetSig は前に出した early の件の集合の指紋（同じ集合は 1 行に畳む）。
	EarlySetSig string `json:"earlySetSig,omitempty"`
}

type nudgeDir struct {
	DivergedSince int64  `json:"divergedSince"`
	RanAt         int64  `json:"ranAt"`
	RanCount      int    `json:"ranCount"`
	RanSig        string `json:"ranSig"`
}

// RunCheckNudge は hook-check-nudge の入口。start なら SessionStart の基準取り。self は fge-go の実行ファイル。
func RunCheckNudge(out io.Writer, root, fallback, self string, start bool, in io.Reader) int {
	payload, ok := ReadPayload(in)
	if !ok || os.Getenv("FGE_CHECK_NUDGE") == "0" || !isFile(filepath.Join(root, "flix.toml")) {
		return 0
	}
	r := LoadGuardRules(root, fallback, func(r *Rules) bool {
		return r.CheckNudge != nil && r.CheckNudge.Enabled && r.CheckNudge.Messages.Ran != ""
	})
	if r == nil {
		return 0
	}
	return checkNudge(out, root, r.CheckNudge, self, payload, start)
}

func checkNudge(out io.Writer, root string, g *CheckNudge, self string, p Payload, start bool) int {
	now := checkNudgeNow()
	dir := filepath.Join(root, filepath.FromSlash(g.StateDir))
	who := nudgeKey(p)
	if who == "" {
		who = "anon"
	}
	agentPath := filepath.Join(dir, "state-"+who+".json")
	ag := &nudgeAgent{}
	haveAgent := readJSON(agentPath, ag) && ag.Base != nil
	if start {
		// compact・resume・clear でも同じ session_id で来るので、基準があれば取り直さない。
		if !haveAgent {
			base := checkfp.Scan(root, nil).Hashes()
			writeJSON(dir, agentPath, &nudgeAgent{StartedAt: now.Unix(), Base: base, Last: base})
		}
		return 0
	}
	switch p.str("tool_name") {
	case "", "Write", "Edit", "MultiEdit", "Bash":
	default:
		return 0
	}
	fp := checkfp.Scan(root, nil)
	if !haveAgent {
		base := fp.Hashes()
		for _, path := range p.EditedPaths(&Rules{}) {
			if rel, err := filepath.Rel(root, absolutize(p, root, path)); err == nil {
				delete(base, filepath.ToSlash(rel))
			}
		}
		ag = &nudgeAgent{StartedAt: now.Unix(), Base: base}
		writeJSON(dir, agentPath, ag)
	}
	early := g.Early.usable(root)
	if early && ag.trackTouched(root, p, fp) {
		writeJSON(dir, agentPath, ag)
	}
	emit := func(msg string) {
		js, _ := json.Marshal(map[string]any{"hookSpecificOutput": map[string]any{
			"hookEventName": "PostToolUse", "additionalContext": msg}})
		fmt.Fprintln(out, string(js))
	}
	ref := checkfp.FromHashes(ag.Base)
	rec := checkfp.ReadRecord(root, root)
	if rec != nil && rec.Files != nil && rec.At/1e9 >= ag.StartedAt {
		ref = checkfp.FromHashes(rec.Files)
	}
	n := len(fp.Diff(ref))
	dirPath := filepath.Join(dir, "dir-root.json")
	ds := &nudgeDir{}
	readJSON(dirPath, ds)
	if n == 0 {
		if ds.DivergedSince != 0 {
			ds.DivergedSince = 0
			writeJSON(dir, dirPath, ds)
		}
		// 手で打った check が緑で、nudge が流していない時。差が 0 で hook は check を流さないので、early だけを 1 度出す。
		if early && rec != nil && rec.Code == 0 && rec.At/1e9 >= ag.StartedAt && rec.Sig != ag.EarlyShownSig {
			ag.EarlyShownSig = rec.Sig
			msg, kind, sec := composeEarly(root, self, g.Early, ag, 0, 0)
			writeJSON(dir, agentPath, ag)
			if kind != "" {
				appendNudgeLog(dir, now, p, kind, 0, sec)
			}
			if msg != "" {
				emit(msg)
			}
		}
		return 0
	}
	if ds.DivergedSince == 0 {
		ds.DivergedSince = now.Unix()
		writeJSON(dir, dirPath, ds)
	}
	if n < g.MinFiles && now.Unix()-ds.DivergedSince < int64(g.MinAgeSec) {
		return 0
	}
	if ds.RanAt != 0 && now.Unix()-ds.RanAt < int64(g.MinGapSec) {
		return 0
	}
	sig := checkfp.Sig(root, fp, flixBin(root, root))
	if sig == ds.RanSig {
		return 0
	}
	// 前に流した時に記録が出来ていない（時間切れ・枠なし）なら、N が 2 以上増えるまで流さない。
	if ds.RanSig != "" && (rec == nil || rec.At/1e9 < ds.RanAt) && n < ds.RanCount+2 {
		return 0
	}
	if checkfp.LockHeld(root) {
		return 0
	}
	ds.RanAt, ds.RanSig, ds.RanCount = now.Unix(), sig, n
	writeJSON(dir, dirPath, ds)

	say := func(kind, msg string, sec float64) {
		appendNudgeLog(dir, now, p, kind, n, sec)
		if msg == "" {
			return
		}
		emit(msg)
	}
	repl := func(s string, kv ...string) string {
		pairs := append([]string{"{n}", fmt.Sprint(n)}, kv...)
		return strings.NewReplacer(pairs...).Replace(s)
	}
	if !nudgeHeavyFree(self) {
		say("busy", repl(g.Messages.Busy), 0)
		return 0
	}
	t0 := time.Now()
	text, code, timedOut := runSyncCheck(nudgeCheckCmd(self, root), nudgeSyncMax(g))
	sec := time.Since(t0).Seconds()
	if timedOut {
		say("timeout", repl(g.Messages.Timeout), sec)
		return 0
	}
	if code != 0 && code != 1 {
		say("error", "", sec) // 流せなかった（鍵・起動の失敗）。担当には何も出さない
		return 0
	}
	secs := fmt.Sprintf("%.0f", sec)
	if code == 0 {
		green := repl(g.Messages.Green, "{sec}", secs)
		if early {
			shown := sig
			if r2 := checkfp.ReadRecord(root, root); r2 != nil && r2.Code == 0 {
				shown = r2.Sig
			}
			ag.EarlyShownSig = shown
			msg, kind, esec := composeEarly(root, self, g.Early, ag, countOthers(fp.Diff(ref), ag), 1)
			writeJSON(dir, agentPath, ag)
			if kind != "" {
				appendNudgeLog(dir, now, p, kind, n, esec)
			}
			if msg != "" {
				green += "\n" + msg
			}
		}
		say("green", green, sec)
		return 0
	}
	head, lines, undefinedOnly := summarizeCheck(root, text)
	keep := ""
	if undefinedOnly {
		keep = g.Messages.KeepGoing
	}
	say("red", repl(g.Messages.Ran, "{sec}", secs, "{head}", head, "{keepGoing}", keep, "{lines}", lines), sec)
	return 0
}

// runSyncCheck は cmd を max まで待つ。超えたら SIGTERM（heavy が java のグループを止める）→ 猶予の後も残れば SIGKILL。
func runSyncCheck(cmd *exec.Cmd, max time.Duration) (text string, code int, timedOut bool) {
	var buf strings.Builder
	cmd.Stdout, cmd.Stderr = &buf, &buf
	code, timedOut = waitOrStop(cmd, max)
	if timedOut {
		return "", 0, true
	}
	return buf.String(), code, false
}

// runSyncStdout は runSyncCheck と同じ待ち方で、標準出力だけを返す（標準エラーの知らせを JSON に混ぜないため）。
func runSyncStdout(cmd *exec.Cmd, max time.Duration) (stdout string, code int, timedOut bool) {
	var buf strings.Builder
	cmd.Stdout = &buf
	code, timedOut = waitOrStop(cmd, max)
	if timedOut {
		return "", 0, true
	}
	return buf.String(), code, false
}

func waitOrStop(cmd *exec.Cmd, max time.Duration) (code int, timedOut bool) {
	if err := cmd.Start(); err != nil {
		return 2, false
	}
	done := make(chan error, 1)
	go func() { done <- cmd.Wait() }()
	select {
	case <-done:
		return cmd.ProcessState.ExitCode(), false
	case <-time.After(max):
	}
	// Windows では Signal が SIGTERM を送れないので、すぐ Kill に落ちる。
	if err := cmd.Process.Signal(syscall.SIGTERM); err != nil {
		_ = cmd.Process.Kill()
	}
	select {
	case <-done:
	case <-time.After(nudgeKillGrace):
		_ = cmd.Process.Kill()
		<-done
	}
	return 0, true
}

// summarizeCheck は流した check の出力 text から、要約の頭（件数と根の数）・根の全部（根が無ければ最初の 2 行。各 100 字まで）・未定義の名前・型だけか を取る。
func summarizeCheck(root, text string) (head, lines string, undefinedOnly bool) {
	var rest []string
	for _, l := range strings.Split(strings.TrimSpace(text), "\n") {
		// bin/fge の道具の入口の知らせ（[fge] で始まる行）は要約でない。
		if strings.HasPrefix(l, "[check] fingerprint が前と同じ") || strings.TrimSpace(l) == "" || strings.HasPrefix(strings.TrimSpace(l), "[fge]") {
			continue
		}
		if head == "" {
			head = strings.TrimPrefix(l, "[check] ")
			continue
		}
		rest = append(rest, l)
	}
	var picked []string
	for _, l := range rest {
		if len(picked) == 2 {
			break
		}
		picked = append(picked, "  "+clipRunes(strings.TrimSpace(l), 100))
	}
	lines = strings.Join(picked, "\n")
	if rules, err := explainerror.LoadRules(root); err == nil {
		if b, err := os.ReadFile(filepath.Join(root, ".test-logs", "check.log")); err == nil {
			rep := explainerror.Analyze(rules, string(b), explainerror.Options{})
			head = fmt.Sprintf("NG %d 件（根 %d）", rep.Count, len(rep.Roots))
			// 根 1 だけ見せると、それを直して打ち直す往復になる。根は全部並べる。
			if len(rep.Roots) > 0 {
				var rl []string
				for i, rt := range rep.Roots {
					e := rt.Entry
					rl = append(rl, fmt.Sprintf("  根 %d（%s:%d）%s Error  %s", i+1, e.File, e.Line, e.Kind, clipRunes(e.Msg, 100)))
					if rt.Hint != "" {
						rl = append(rl, "    → "+clipRunes(rt.Hint, 100))
					}
				}
				lines = strings.Join(rl, "\n")
			}
			undefinedOnly = rep.Failed && len(rep.Roots) == 0 && len(rep.UseMissing) == 0 && !rep.DepsUnreadable && len(rep.Bodies) > 0
			for _, b := range rep.Bodies {
				if !strings.HasPrefix(b.Entry.Msg, "Undefined name") && !strings.HasPrefix(b.Entry.Msg, "Undefined type") {
					undefinedOnly = false
				}
			}
		}
	}
	return head, lines, undefinedOnly
}

func clipRunes(s string, n int) string {
	r := []rune(s)
	if len(r) <= n {
		return s
	}
	return string(r[:n-1]) + "…"
}

func readJSON(path string, v any) bool {
	data, err := os.ReadFile(path)
	return err == nil && json.Unmarshal(data, v) == nil
}

// writeJSON は 1 度に書き換える（途中で読まれて壊れた JSON にならないよう別名に書いて置き換える）。
func writeJSON(dir, path string, v any) {
	if os.MkdirAll(dir, 0o755) != nil {
		return
	}
	data, err := json.Marshal(v)
	if err != nil {
		return
	}
	tmp, err := os.CreateTemp(dir, "state-*.tmp")
	if err != nil {
		return
	}
	_, werr := tmp.Write(data)
	tmp.Close()
	if werr != nil || os.Rename(tmp.Name(), path) != nil {
		os.Remove(tmp.Name())
	}
}

// appendNudgeLog は流した回の記録（測り用）を 1 行足す。256 KB を超えたら先頭の半分を捨てる。
func appendNudgeLog(dir string, now time.Time, p Payload, kind string, n int, sec float64) {
	if os.MkdirAll(dir, 0o755) != nil {
		return
	}
	line, _ := json.Marshal(map[string]any{
		"time": now.Format(time.RFC3339), "session": p.SessionID(), "agent": p.str("agent_id"),
		"kind": kind, "changed": n, "sec": int(sec), "tool_use_id": p.str("tool_use_id"),
	})
	path := filepath.Join(dir, "log")
	if info, err := os.Stat(path); err == nil && info.Size() > 256<<10 {
		if data, err := os.ReadFile(path); err == nil {
			half := data[len(data)/2:]
			if i := strings.IndexByte(string(half), '\n'); i >= 0 {
				half = half[i+1:]
			}
			os.WriteFile(path, half, 0o644)
		}
	}
	f, err := os.OpenFile(path, os.O_APPEND|os.O_CREATE|os.O_WRONLY, 0o644)
	if err != nil {
		return
	}
	defer f.Close()
	f.Write(append(line, '\n'))
}
