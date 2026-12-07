package hooks

import (
	"encoding/json"
	"fmt"
	"os"
	"os/exec"
	"os/signal"
	"path/filepath"
	"runtime"
	"strings"
	"syscall"
	"testing"
	"time"

	"github.com/ababup1192/flix_game_engine/go/internal/checkfp"
	"github.com/ababup1192/flix_game_engine/go/internal/explainerror"
)

func testCheckNudge() *CheckNudge {
	return &CheckNudge{
		Enabled: true, MinFiles: 2, MinAgeSec: 180, MinGapSec: 120, SyncMaxSec: 20, StateDir: "build/check-nudge",
		Messages: CheckNudgeMessages{
			Ran:       "RAN {n} {sec}s {head}{keepGoing}\n{lines}",
			Green:     "GREEN {n}",
			Timeout:   "TIMEOUT {n}",
			Busy:      "BUSY {n}",
			KeepGoing: " KEEPGOING",
		},
	}
}

// nudgeEnv は偽の時計・偽の check（このテストのバイナリを TestNudgeFakeCheckHelper として起こす）・空いている heavy を差し込む。
type nudgeEnv struct {
	root  string
	cfg   *CheckNudge
	now   time.Time
	calls string
}

func newNudgeEnv(t *testing.T, fakeCheck string) *nudgeEnv {
	t.Helper()
	if runtime.GOOS == "windows" {
		t.Skip("偽の check の SIGTERM・SIGKILL の扱いは unix だけ")
	}
	root, _ := filepath.EvalSymlinks(t.TempDir())
	writeFile(t, filepath.Join(root, "flix.toml"), "[package]\n")
	writeFile(t, filepath.Join(root, "src", "A.flix"), "a")
	writeFile(t, filepath.Join(root, "src", "B.flix"), "b")
	e := &nudgeEnv{root: root, cfg: testCheckNudge(), now: time.Unix(1_000_000, 0), calls: filepath.Join(root, "calls.log")}
	oldNow, oldCmd, oldFree, oldMax, oldGrace := checkNudgeNow, nudgeCheckCmd, nudgeHeavyFree, nudgeSyncMax, nudgeKillGrace
	t.Cleanup(func() {
		checkNudgeNow, nudgeCheckCmd, nudgeHeavyFree, nudgeSyncMax, nudgeKillGrace = oldNow, oldCmd, oldFree, oldMax, oldGrace
	})
	checkNudgeNow = func() time.Time { return e.now }
	nudgeHeavyFree = func(string) bool { return true }
	nudgeCheckCmd = func(_, root string) *exec.Cmd {
		c := exec.Command(os.Args[0], "-test.run=^TestNudgeFakeCheckHelper$")
		c.Dir = root
		c.Env = append(os.Environ(), "FGE_FAKE_CHECK="+fakeCheck, "FGE_FAKE_CHECK_CALLS="+e.calls)
		return c
	}
	return e
}

func (e *nudgeEnv) start(t *testing.T, session string) {
	t.Helper()
	checkNudge(&strings.Builder{}, e.root, e.cfg, "self", Payload{"session_id": session}, true)
}

func (e *nudgeEnv) post(t *testing.T, session, tool string, input map[string]any) string {
	t.Helper()
	var out strings.Builder
	checkNudge(&out, e.root, e.cfg, "self", Payload{"session_id": session, "tool_name": tool, "tool_input": input}, false)
	if out.String() == "" {
		return ""
	}
	var js struct {
		H struct {
			Ctx string `json:"additionalContext"`
		} `json:"hookSpecificOutput"`
	}
	if err := json.Unmarshal([]byte(out.String()), &js); err != nil {
		t.Fatalf("出力が JSON でない: %q", out.String())
	}
	return js.H.Ctx
}

func (e *nudgeEnv) edit(t *testing.T, rel, body string) {
	t.Helper()
	writeFile(t, filepath.Join(e.root, rel), body)
}

func (e *nudgeEnv) ran() int { return callCount2(e.calls) }

func callCount2(calls string) int {
	b, _ := os.ReadFile(calls)
	return strings.Count(string(b), "call")
}

func bashIn() map[string]any { return map[string]any{"command": "true"} }

const redOut = "red"

// TestNudgeFakeCheckHelper は newNudgeEnv が起こす偽の check。FGE_FAKE_CHECK が無ければ何もしない。
func TestNudgeFakeCheckHelper(t *testing.T) {
	mode := os.Getenv("FGE_FAKE_CHECK")
	if mode == "" {
		return
	}
	if f, err := os.OpenFile(os.Getenv("FGE_FAKE_CHECK_CALLS"), os.O_APPEND|os.O_CREATE|os.O_WRONLY, 0o644); err == nil {
		f.WriteString("call\n")
		f.Close()
	}
	switch mode {
	case "red":
		fmt.Println("[check] NG 12 件 — 全文 x")
		fmt.Println("根 1（src/A.flix:3）Parse Error  x")
		fmt.Println("second")
		fmt.Println("third")
		os.Exit(1)
	case "green":
		fmt.Println("[check] OK")
		os.Exit(0)
	case "ng2":
		fmt.Println("[check] NG 2 件")
		os.Exit(1)
	case "sleep":
		time.Sleep(30 * time.Second)
	case "ignoreterm":
		signal.Ignore(syscall.SIGTERM)
		for {
			time.Sleep(time.Second)
		}
	}
	os.Exit(0)
}

func TestCheckNudgeStaysQuietBelowThresholds(t *testing.T) {
	e := newNudgeEnv(t, redOut)
	e.start(t, "S")
	e.edit(t, "src/A.flix", "a2")
	if got := e.post(t, "S", "Bash", bashIn()); got != "" || e.ran() != 0 {
		t.Errorf("変更 1 つ・3 分未満で流した: %q", got)
	}
}

func TestCheckNudgeRunsAtTwoFilesAndShowsHead(t *testing.T) {
	e := newNudgeEnv(t, redOut)
	e.start(t, "S")
	e.edit(t, "src/A.flix", "a2")
	e.edit(t, "src/B.flix", "b2")
	got := e.post(t, "S", "Bash", bashIn())
	if e.ran() != 1 || !strings.Contains(got, "RAN 2") || !strings.Contains(got, "根 1（src/A.flix:3）") || strings.Contains(got, "third") {
		t.Errorf("ran=%d got=%q", e.ran(), got)
	}
}

func TestCheckNudgeRunsForOneFileAfterThreeMinutes(t *testing.T) {
	e := newNudgeEnv(t, redOut)
	e.start(t, "S")
	e.edit(t, "src/A.flix", "a2")
	e.post(t, "S", "Bash", bashIn())
	e.now = e.now.Add(181 * time.Second)
	if got := e.post(t, "S", "Bash", bashIn()); got == "" || e.ran() != 1 {
		t.Errorf("1 つが 3 分変わったままなのに流れない: ran=%d", e.ran())
	}
}

func TestCheckNudgeDoesNotRunTwiceOnSameFingerprint(t *testing.T) {
	e := newNudgeEnv(t, redOut)
	e.start(t, "S")
	e.edit(t, "src/A.flix", "a2")
	e.edit(t, "src/B.flix", "b2")
	e.post(t, "S", "Bash", bashIn())
	e.now = e.now.Add(10 * time.Minute)
	e.post(t, "S", "Bash", bashIn())
	if e.ran() != 1 {
		t.Errorf("同じ fingerprint で %d 回流した", e.ran())
	}
}

func TestCheckNudgeWaitsMinGapAfterARun(t *testing.T) {
	e := newNudgeEnv(t, redOut)
	e.start(t, "S")
	e.edit(t, "src/A.flix", "a2")
	e.edit(t, "src/B.flix", "b2")
	e.post(t, "S", "Bash", bashIn())
	e.edit(t, "src/A.flix", "a3")
	e.edit(t, "src/B.flix", "b3")
	e.now = e.now.Add(30 * time.Second)
	e.post(t, "S", "Bash", bashIn())
	if e.ran() != 1 {
		t.Errorf("minGapSec 以内に流した")
	}
}

func TestCheckNudgeCountsFirstWriteWithoutSessionStart(t *testing.T) {
	e := newNudgeEnv(t, redOut)
	e.edit(t, "src/A.flix", "a2")
	e.edit(t, "src/B.flix", "b2")
	got := e.post(t, "S", "Write", map[string]any{"file_path": filepath.Join(e.root, "src", "A.flix")})
	if got != "" {
		t.Fatalf("SessionStart が無い最初の呼びで書いた 1 つだけが変化のはずが流れた: %q", got)
	}
	e.edit(t, "src/B.flix", "b3")
	e.post(t, "S", "Write", map[string]any{"file_path": filepath.Join(e.root, "src", "B.flix")})
	if e.ran() != 1 {
		t.Errorf("最初の書き込みが基準に入って流れない: ran=%d", e.ran())
	}
}

func TestCheckNudgeSessionStartKeepsBaselineOnResume(t *testing.T) {
	e := newNudgeEnv(t, redOut)
	e.start(t, "S")
	e.edit(t, "src/A.flix", "a2")
	e.edit(t, "src/B.flix", "b2")
	e.start(t, "S") // compact・resume・clear
	if got := e.post(t, "S", "Bash", bashIn()); got == "" {
		t.Errorf("2 回目の SessionStart が基準を取り直した")
	}
}

func TestCheckNudgeRecordAdvanceReducesDifference(t *testing.T) {
	e := newNudgeEnv(t, redOut)
	e.start(t, "S")
	e.edit(t, "src/A.flix", "a2")
	e.edit(t, "src/B.flix", "b2")
	checkfp.WriteRecord(e.root, e.root, &checkfp.Record{Dir: e.root, Sig: "x", At: time.Now().Add(time.Hour).UnixNano(), Files: checkfp.Scan(e.root, nil).Hashes()})
	if got := e.post(t, "S", "Bash", bashIn()); got != "" || e.ran() != 0 {
		t.Errorf("手の check が記録を進めたのに流した")
	}
}

func TestCheckNudgeOtherAgentDoesNotRunSameFingerprint(t *testing.T) {
	e := newNudgeEnv(t, redOut)
	e.start(t, "S")
	e.edit(t, "src/A.flix", "a2")
	e.edit(t, "src/B.flix", "b2")
	e.post(t, "S", "Bash", bashIn())
	var out strings.Builder
	checkNudge(&out, e.root, e.cfg, "self", Payload{"session_id": "S", "agent_id": "sub1", "tool_name": "Bash"}, false)
	if e.ran() != 1 || out.String() != "" {
		t.Errorf("サブエージェントの呼びが同じ fingerprint で流した: ran=%d", e.ran())
	}
}

func TestCheckNudgeGreenIsOneLine(t *testing.T) {
	e := newNudgeEnv(t, "green")
	e.start(t, "S")
	e.edit(t, "src/A.flix", "a2")
	e.edit(t, "src/B.flix", "b2")
	if got := e.post(t, "S", "Bash", bashIn()); got != "GREEN 2" {
		t.Errorf("got %q", got)
	}
}

func TestCheckNudgeUndefinedOnlyAddsKeepGoing(t *testing.T) {
	e := newNudgeEnv(t, "ng2")
	log := "-- Resolution Error [E1] -- src/A.flix:3:1\n\n>> Undefined name 'foo'.\n\n3 | foo()\n\n-- Resolution Error [E1] -- src/B.flix:4:1\n\n>> Undefined name 'bar'.\n\n4 | bar()\n"
	e.edit(t, ".test-logs/check.log", log)
	t.Setenv("HOME", t.TempDir())
	// explain-error の規約は本物の根から借りる
	for _, n := range []string{"explain-error.json"} {
		b, _ := os.ReadFile(filepath.Join(repoRoot(), "bin", "lint-rules", n))
		writeFile(t, filepath.Join(e.root, "bin", "lint-rules", n), string(b))
	}
	e.start(t, "S")
	e.edit(t, "src/A.flix", "a2")
	e.edit(t, "src/B.flix", "b2")
	if got := e.post(t, "S", "Bash", bashIn()); !strings.Contains(got, "KEEPGOING") {
		t.Errorf("根が未定義だけなのに「続けてよい」が付かない: %q", got)
	}
}

func TestCheckNudgeTimeoutStopsChildAndSaysOneLine(t *testing.T) {
	e := newNudgeEnv(t, "sleep")
	nudgeSyncMax = func(*CheckNudge) time.Duration { return 300 * time.Millisecond }
	nudgeKillGrace = 300 * time.Millisecond
	e.start(t, "S")
	e.edit(t, "src/A.flix", "a2")
	e.edit(t, "src/B.flix", "b2")
	t0 := time.Now()
	got := e.post(t, "S", "Bash", bashIn())
	if got != "TIMEOUT 2" || time.Since(t0) > 5*time.Second {
		t.Errorf("got %q after %v", got, time.Since(t0))
	}
	if e.post(t, "S", "Bash", bashIn()) != "" || e.ran() != 1 {
		t.Errorf("時間切れの fingerprint を流し直した")
	}
}

func TestCheckNudgeKillsChildThatIgnoresSigterm(t *testing.T) {
	e := newNudgeEnv(t, "ignoreterm")
	nudgeSyncMax = func(*CheckNudge) time.Duration { return 200 * time.Millisecond }
	nudgeKillGrace = 200 * time.Millisecond
	e.start(t, "S")
	e.edit(t, "src/A.flix", "a2")
	e.edit(t, "src/B.flix", "b2")
	t0 := time.Now()
	if got := e.post(t, "S", "Bash", bashIn()); got != "TIMEOUT 2" || time.Since(t0) > 5*time.Second {
		t.Errorf("SIGTERM を無視する子が残った: %q %v", got, time.Since(t0))
	}
}

func TestCheckNudgeBusySlotsSaysOneLineWithoutRunning(t *testing.T) {
	e := newNudgeEnv(t, redOut)
	nudgeHeavyFree = func(string) bool { return false }
	e.start(t, "S")
	e.edit(t, "src/A.flix", "a2")
	e.edit(t, "src/B.flix", "b2")
	if got := e.post(t, "S", "Bash", bashIn()); got != "BUSY 2" || e.ran() != 0 {
		t.Errorf("got %q ran=%d", got, e.ran())
	}
}

func TestCheckNudgeSkipsWhileCheckLockIsHeld(t *testing.T) {
	e := newNudgeEnv(t, redOut)
	e.start(t, "S")
	e.edit(t, "src/A.flix", "a2")
	e.edit(t, "src/B.flix", "b2")
	lk, _ := checkfp.TryLock(e.root)
	defer lk.Release()
	if got := e.post(t, "S", "Bash", bashIn()); got != "" || e.ran() != 0 {
		t.Errorf("鍵が取られているのに流した・出した: %q", got)
	}
}

func TestCheckNudgeIgnoresOtherToolsAndDisabled(t *testing.T) {
	e := newNudgeEnv(t, redOut)
	e.start(t, "S")
	e.edit(t, "src/A.flix", "a2")
	e.edit(t, "src/B.flix", "b2")
	if got := e.post(t, "S", "Read", nil); got != "" {
		t.Errorf("対象外の tool で出た")
	}
	t.Setenv("FGE_CHECK_NUDGE", "0")
	root := e.root
	var out strings.Builder
	rules := t.TempDir()
	writeFile(t, filepath.Join(rules, "bin", "lint-rules", "hooks.json"), "{}")
	if RunCheckNudge(&out, root, rules, "self", false, strings.NewReader(`{"session_id":"S","tool_name":"Bash"}`)) != 0 || out.String() != "" {
		t.Errorf("FGE_CHECK_NUDGE=0 で出た")
	}
}

func TestCheckNudgeSteadyCostIsWithinBudget(t *testing.T) {
	e := newNudgeEnv(t, redOut)
	for i := 0; i < 200; i++ {
		e.edit(t, fmt.Sprintf("src/M%d.flix", i), "mod M {}")
	}
	e.start(t, "S")
	t0 := time.Now()
	e.post(t, "S", "Bash", bashIn())
	if d := time.Since(t0); d > 200*time.Millisecond {
		t.Errorf("流さない時の hook が 200 ファイルで %v", d)
	}
}

func TestSettingsWireCheckNudgeInBothPacks(t *testing.T) {
	for _, rel := range []string{"agents-pack/settings.json", "agents-pack/workspace/settings.json"} {
		b, err := os.ReadFile(filepath.Join(repoRoot(), rel))
		if err != nil {
			t.Fatal(err)
		}
		var d struct {
			Hooks map[string][]struct {
				Matcher string `json:"matcher"`
				Hooks   []struct {
					Command string `json:"command"`
				} `json:"hooks"`
			} `json:"hooks"`
		}
		if json.Unmarshal(b, &d) != nil {
			t.Fatal(rel)
		}
		has := func(event, sub string) bool {
			for _, g := range d.Hooks[event] {
				for _, h := range g.Hooks {
					if strings.HasSuffix(h.Command, sub) {
						return true
					}
				}
			}
			return false
		}
		if !has("PostToolUse", "hook-check-nudge") || !has("SessionStart", "hook-check-nudge --start") {
			t.Errorf("%s に hook-check-nudge の配線が足りない", rel)
		}
	}
}

func TestHooksJsonHasCheckNudgeRules(t *testing.T) {
	r := load(t)
	if r.CheckNudge == nil || !r.CheckNudge.Enabled || r.CheckNudge.MinFiles != 2 || r.CheckNudge.Messages.Ran == "" {
		t.Errorf("hooks.json の checkNudge が読めない: %+v", r.CheckNudge)
	}
}

func TestSummarizeCheckSkipsToolNoticesAndReuseHeader(t *testing.T) {
	text := "[check] fingerprint が前と同じ（3 秒前の結果を返す）\n  [fge] このまま続けるなら: x\n[check] NG 4 件 — 全文 a\nsrc/A.flix（Resolution 1）\n  :2  Undefined name 'x'.\nthird\n"
	head, lines, _ := summarizeCheck(t.TempDir(), text)
	if head != "NG 4 件 — 全文 a" || lines != "  src/A.flix（Resolution 1）\n  :2  Undefined name 'x'." {
		t.Errorf("head=%q lines=%q", head, lines)
	}
}

func TestSummarizeCheckListsEveryRootNotJustTheFirst(t *testing.T) {
	root := t.TempDir()
	rules, err := os.ReadFile(filepath.Join("..", "..", "..", explainerror.RulesPath))
	if err != nil {
		t.Fatal(err)
	}
	for path, body := range map[string]string{
		explainerror.RulesPath: string(rules),
		".test-logs/check.log": "-- Parse Error [E6629] ---- src/A.flix\n\n>> Expected <name> before 'def'.\n\n2 | x\n\n" +
			"-- Parse Error [E6629] ---- src/B.flix\n\n>> Expected <name> before 'spawn'.\n\n3 | y\n",
	} {
		os.MkdirAll(filepath.Dir(filepath.Join(root, path)), 0o755)
		os.WriteFile(filepath.Join(root, path), []byte(body), 0o644)
	}
	_, lines, _ := summarizeCheck(root, "[check] NG 2 件\nsrc/A.flix（Parse 1）\n")
	if !strings.Contains(lines, "根 1（src/A.flix:2）") || !strings.Contains(lines, "根 2（src/B.flix:3）") {
		t.Errorf("lines=%q", lines)
	}
}
