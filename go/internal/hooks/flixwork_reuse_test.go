package hooks

import (
	"os"
	"os/exec"
	"path/filepath"
	"runtime"
	"strings"
	"testing"
	"time"

	"github.com/ababup1192/flix_game_engine/go/internal/checkfp"
)

// reuseGame は git の作業ツリーで src/A.flix が変わっていて、偽の bin/flix（呼ぶたび calls.log に 1 行・出力 1 行）を持つ根。
func reuseGame(t *testing.T, exit string) (root, calls string) {
	t.Helper()
	if runtime.GOOS == "windows" {
		t.Skip("偽の bin/flix は sh")
	}
	t.Setenv("HOME", t.TempDir())
	root = tempRootWithRules(t)
	root, _ = filepath.EvalSymlinks(root)
	calls = filepath.Join(root, "calls.log")
	writeFile(t, filepath.Join(root, "flix.toml"), "[package]\n")
	writeFile(t, filepath.Join(root, "src", "A.flix"), "mod A {}\n")
	writeFile(t, filepath.Join(root, "bin", "flix"), "#!/bin/sh\necho call >> '"+calls+"'\necho '-- Type Error [E1] -- src/A.flix:1:1'\nexit "+exit+"\n")
	os.Chmod(filepath.Join(root, "bin", "flix"), 0o755)
	for _, args := range [][]string{{"init", "-q"}, {"add", "-A"}, {"-c", "user.name=t", "-c", "user.email=t@t", "commit", "-qm", "i"}} {
		c := exec.Command("git", append([]string{"-C", root}, args...)...)
		if out, err := c.CombinedOutput(); err != nil {
			t.Fatalf("git %v: %s", args, out)
		}
	}
	writeFile(t, filepath.Join(root, "src", "A.flix"), "mod A { def x(): Int32 = 1 }\n")
	var e strings.Builder
	RunFlixTouch(&e, root, payloadOf(t, map[string]any{"session_id": "S1", "tool_input": map[string]any{"file_path": filepath.Join(root, "src", "A.flix")}}))
	return root, calls
}

func callCount(t *testing.T, calls string) int {
	b, _ := os.ReadFile(calls)
	return strings.Count(string(b), "call")
}

func stopRun(t *testing.T, root string) (int, string) {
	var e strings.Builder
	code := RunFlixWork(&e, root, payloadOf(t, map[string]any{"session_id": "S1"}))
	return code, e.String()
}

func TestFlixWorkReusesRecordWithSameSig(t *testing.T) {
	root, calls := reuseGame(t, "0")
	r, _ := LoadRules(root)
	bin := flixBin(root, root)
	fp := checkfp.Scan(root, nil)
	checkfp.WriteRecord(root, root, &checkfp.Record{Dir: root, Sig: checkfp.Sig(root, fp, bin), Code: 0, At: time.Now().UnixNano(), Source: "manual"})
	if code, _ := stopRun(t, root); code != 0 || callCount(t, calls) != 0 {
		t.Errorf("記録が同じなのに java を起こした: calls=%d", callCount(t, calls))
	}
	if readStopState(r, root) == "" {
		t.Errorf("使い回した時に stop-hash を更新していない")
	}
	stopRun(t, root)
	if callCount(t, calls) != 0 {
		t.Errorf("次の Stop が java を起こした")
	}
}

func TestFlixWorkWritesRecordWhenItRuns(t *testing.T) {
	root, calls := reuseGame(t, "1")
	ExplainSummary = func(_ string, code int, _, _ string) string { return "SUMMARY NG" }
	defer func() { ExplainSummary = func(string, int, string, string) string { return "" } }()
	code, msg := stopRun(t, root)
	rec := checkfp.ReadRecord(root, root)
	if code != 2 || callCount(t, calls) != 1 || rec == nil || rec.Source != "stop" || rec.Summary != "SUMMARY NG" {
		t.Fatalf("code=%d calls=%d rec=%+v", code, callCount(t, calls), rec)
	}
	if !strings.Contains(msg, "SUMMARY NG") {
		t.Errorf("差し戻しが記録の要約を使っていない: %q", msg)
	}
}

func TestFlixWorkWithoutSummaryKeepsOldMessage(t *testing.T) {
	root, _ := reuseGame(t, "1")
	code, msg := stopRun(t, root)
	rec := checkfp.ReadRecord(root, root)
	if code != 2 || rec == nil || rec.Summary != "" || !strings.Contains(msg, "型検査 NG") {
		t.Errorf("code=%d rec=%+v msg=%q", code, rec, msg)
	}
}

func TestFlixWorkDoesNotReuseRecordOfAnotherDir(t *testing.T) {
	root, calls := reuseGame(t, "0")
	bin := flixBin(root, root)
	fp := checkfp.Scan(root, nil)
	other := filepath.Join(root, "other")
	checkfp.WriteRecord(root, other, &checkfp.Record{Dir: other, Sig: checkfp.Sig(root, fp, bin), Code: 0, At: time.Now().UnixNano()})
	stopRun(t, root)
	if callCount(t, calls) != 1 {
		t.Errorf("別の dir の記録を使い回した")
	}
}
