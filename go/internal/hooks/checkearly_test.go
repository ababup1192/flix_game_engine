package hooks

import (
	"encoding/json"
	"fmt"
	"os"
	"os/exec"
	"path/filepath"
	"strings"
	"testing"
	"time"

	"github.com/ababup1192/flix_game_engine/go/internal/checkfp"
)

func testEarly() *CheckNudgeEarly {
	return &CheckNudgeEarly{
		Enabled: true, MaxSec: 8, MaxLines: 14, MaxLineRunes: 160, MaxRunes: 1500, MaxSites: 3,
		Messages: CheckNudgeEarlyMsg{
			Head:    "[gate] commit 前の検査 NG {count} 件（{sec} 秒・自分が触った .flix {files} 本）",
			Line:    "  {id} {count} 件: {sites}  → {hint}",
			Same:    "[gate] 前と同じ {count} 件",
			More:    "  ほか {n} 件 → bin/fge precommit --early で全文",
			Others:  "  ほか {n} ファイルに他の変更（commit の時に見える）",
			Timeout: "[gate] 時間内に終わらなかった → bin/fge precommit --early",
		},
	}
}

// earlyEnv は偽の early（このテストのバイナリを TestNudgeFakeEarlyHelper として起こす）を差し込む。
type earlyEnv struct {
	*nudgeEnv
	outFile string
	calls   string
}

func newEarlyEnv(t *testing.T) *earlyEnv {
	t.Helper()
	e := &earlyEnv{nudgeEnv: newNudgeEnv(t, "green")}
	e.cfg.Early = testEarly()
	e.outFile = filepath.Join(e.root, "early-out.json")
	e.calls = filepath.Join(e.root, "early-calls.log")
	old := nudgeEarlyCmd
	t.Cleanup(func() { nudgeEarlyCmd = old })
	nudgeEarlyCmd = func(_, root string, files []string) *exec.Cmd {
		c := exec.Command(os.Args[0], "-test.run=^TestNudgeFakeEarlyHelper$")
		c.Dir = root
		c.Env = append(os.Environ(), "FGE_FAKE_EARLY_OUT="+e.outFile, "FGE_FAKE_EARLY_CALLS="+e.calls, "FGE_FAKE_EARLY_FILES="+strings.Join(files, ","))
		return c
	}
	return e
}

func (e *earlyEnv) setStops(t *testing.T, stops []earlyStop) {
	t.Helper()
	data, _ := json.Marshal(earlyReport{Stops: stops, Seconds: 0.4})
	writeFile(t, e.outFile, string(data))
}

func (e *earlyEnv) earlyCalls() []string {
	b, _ := os.ReadFile(e.calls)
	var out []string
	for _, l := range strings.Split(strings.TrimSpace(string(b)), "\n") {
		if l != "" {
			out = append(out, l)
		}
	}
	return out
}

func TestNudgeFakeEarlyHelper(t *testing.T) {
	out := os.Getenv("FGE_FAKE_EARLY_OUT")
	if out == "" {
		return
	}
	if f, err := os.OpenFile(os.Getenv("FGE_FAKE_EARLY_CALLS"), os.O_APPEND|os.O_CREATE|os.O_WRONLY, 0o644); err == nil {
		f.WriteString(os.Getenv("FGE_FAKE_EARLY_FILES") + "\n")
		f.Close()
	}
	if os.Getenv("FGE_FAKE_EARLY_SLEEP") != "" {
		time.Sleep(30 * time.Second)
	}
	b, _ := os.ReadFile(out)
	fmt.Println(string(b))
	if strings.Contains(string(b), `"id"`) {
		os.Exit(1)
	}
	os.Exit(0)
}

func sampleStops() []earlyStop {
	return []earlyStop{
		{ID: "quadratic", Count: 2, Sites: []string{"src/Battle.flix:7", "src/Battle.flix:9"}, Hint: "リストは :: で先頭へ積んで最後に List.reverse"},
		{ID: "list-sort-quadratic", Count: 4, Sites: []string{"src/Battle.flix:120", "src/View.flix:44", "src/A.flix:1", "src/B.flix:2"}, Hint: "Sort.sortStableBy(鍵の関数, 列)"},
		{ID: "value-discard", Count: 1, Sites: []string{"src/World.flix:88"}, Hint: "値を使うか、返す"},
	}
}

func editTwoAndPost(t *testing.T, e *earlyEnv) string {
	t.Helper()
	e.start(t, "S")
	e.edit(t, "src/A.flix", "a2")
	e.edit(t, "src/B.flix", "b2")
	return e.post(t, "S", "Bash", bashIn())
}

func lineStats(s string) (lines, maxLine, total int) {
	for _, l := range strings.Split(s, "\n") {
		lines++
		if n := len([]rune(l)); n > maxLine {
			maxLine = n
		}
		total += len([]rune(l)) + 1
	}
	return
}

func TestEarlyAppendsFoldedGateToGreenCheck(t *testing.T) {
	e := newEarlyEnv(t)
	e.setStops(t, sampleStops())
	got := editTwoAndPost(t, e)
	if !strings.HasPrefix(got, "GREEN 2\n[gate] commit 前の検査 NG 7 件") {
		t.Fatalf("緑の [check] の下に足す: %q", got)
	}
	lines := strings.Split(got, "\n")
	// 並び: 機械的な直し（forbid・value-discard）→ 規則の型（quadratic）
	order := []string{"list-sort-quadratic", "value-discard", "quadratic"}
	at := -1
	for _, id := range order {
		i := strings.Index(got, "  "+id+" ")
		if i <= at {
			t.Fatalf("並びが違う: %q", got)
		}
		at = i
	}
	if !strings.Contains(got, "Battle.flix:120・View.flix:44・A.flix:1 ほか 1  → Sort.sortStableBy") {
		t.Errorf("場所は 3 つまで・残りは ほか n: %q", got)
	}
	n, maxLine, total := lineStats(strings.Join(lines[1:], "\n"))
	t.Logf("early の文: %d 行・最長 %d 字・合計 %d 字", n, maxLine, total)
	files := e.earlyCalls()
	if len(files) != 1 || files[0] != "src/A.flix,src/B.flix" {
		t.Errorf("触った .flix だけを渡す: %v", files)
	}
}

func TestEarlyFoldsOverLimitInput(t *testing.T) {
	var stops []earlyStop
	for i := 0; i < 40; i++ {
		var sites []string
		for j := 0; j < 20; j++ {
			sites = append(sites, fmt.Sprintf("src/Module%02d.flix:%d", i, j+1))
		}
		stops = append(stops, earlyStop{ID: fmt.Sprintf("rule-%02d", i), Count: 20, Sites: sites,
			Hint: strings.Repeat("とても長い直し方の説明。", 30)})
	}
	got := foldEarly(testEarly(), stops, 800, 0.5, 5, 3, []string{"view-perf は索引が古いので飛ばしました"}, 1)
	lines, maxLine, total := lineStats(got)
	lines++ // 緑の [check] の行
	t.Logf("上限超えの入力（40 規則・800 件）の文: %d 行・最長 %d 字・合計 %d 字（概算 %d tok）", lines, maxLine, total, total)
	if lines > 14 || maxLine > 160 || total > 1500 {
		t.Fatalf("上限を超えた: %d 行・最長 %d・合計 %d\n%s", lines, maxLine, total, got)
	}
	if !strings.Contains(got, "ほか ") || !strings.Contains(got, "件 → bin/fge precommit --early で全文") {
		t.Errorf("畳んだ印が無い: %s", got)
	}
	if !strings.Contains(got, "ほか 3 ファイルに他の変更") {
		t.Errorf("他の変更の 1 行は畳まれても残る: %s", got)
	}
}

func TestEarlySameSetIsOneLine(t *testing.T) {
	cfg := testEarly()
	ag := &nudgeAgent{Touched: []string{"src/A.flix"}}
	e := newEarlyEnv(t)
	e.setStops(t, sampleStops())
	first, kind, _ := composeEarly(e.root, "self", cfg, &nudgeAgent{Touched: []string{"src/A.flix"}}, 0, 0)
	if kind != "gate" || !strings.Contains(first, "NG 7 件") {
		t.Fatalf("%q %s", first, kind)
	}
	ag.Touched = []string{"src/A.flix"}
	_, _, _ = composeEarly(e.root, "self", cfg, ag, 0, 0)
	second, kind, _ := composeEarly(e.root, "self", cfg, ag, 0, 0)
	if second != "[gate] 前と同じ 7 件" || kind != "gate-same" {
		t.Fatalf("同じ集合は 1 行: %q %s", second, kind)
	}
	t.Logf("同じ集合の文: %q（%d 字）", second, len([]rune(second)))
}

func TestEarlyZeroStopsAddsNothing(t *testing.T) {
	e := newEarlyEnv(t)
	e.setStops(t, nil)
	if got := editTwoAndPost(t, e); got != "GREEN 2" {
		t.Fatalf("0 件は緑の行を伸ばさない: %q", got)
	}
}

func TestEarlyDoesNotRunWhenCheckIsRed(t *testing.T) {
	e := newEarlyEnv(t)
	e.nudgeEnv = newNudgeEnvKeep(t, e.nudgeEnv, redOut)
	e.setStops(t, sampleStops())
	editTwoAndPost(t, e)
	if len(e.earlyCalls()) != 0 {
		t.Fatalf("赤い時は流さない: %v", e.earlyCalls())
	}
}

// newNudgeEnvKeep は偽の check だけ差し替える。
func newNudgeEnvKeep(t *testing.T, e *nudgeEnv, fake string) *nudgeEnv {
	t.Helper()
	nudgeCheckCmd = func(_, root string) *exec.Cmd {
		c := exec.Command(os.Args[0], "-test.run=^TestNudgeFakeCheckHelper$")
		c.Dir = root
		c.Env = append(os.Environ(), "FGE_FAKE_CHECK="+fake, "FGE_FAKE_CHECK_CALLS="+e.calls)
		return c
	}
	return e
}

func TestEarlyDoesNotTakeOtherAgentsChangesAsMine(t *testing.T) {
	e := newEarlyEnv(t)
	e.setStops(t, sampleStops())
	e.start(t, "S")
	e.edit(t, "src/A.flix", "a2")
	e.edit(t, "src/B.flix", "b2") // 他の担当が書いた（この担当の Write に出ない）
	got := e.post(t, "S", "Write", map[string]any{"file_path": filepath.Join(e.root, "src", "A.flix")})
	if !strings.Contains(got, "GREEN 2") {
		t.Fatalf("流れるはず: %q", got)
	}
	if files := e.earlyCalls(); len(files) != 1 || files[0] != "src/A.flix" {
		t.Fatalf("Write のパスだけ: %v", files)
	}
	if !strings.Contains(got, "ほか 1 ファイルに他の変更") {
		t.Errorf("他の変更は 1 行に畳む: %q", got)
	}
}

func TestEarlyBashDiffCountsAsTouchedFromPreviousHook(t *testing.T) {
	e := newEarlyEnv(t)
	e.setStops(t, sampleStops())
	e.start(t, "S")
	e.edit(t, "src/A.flix", "a2")
	e.post(t, "S", "Bash", bashIn()) // 1 つだけ: 閾値未満
	e.edit(t, "src/B.flix", "b2")
	e.post(t, "S", "Bash", bashIn())
	if files := e.earlyCalls(); len(files) != 1 || files[0] != "src/A.flix,src/B.flix" {
		t.Fatalf("Bash の後は前の hook からの差を足す: %v", files)
	}
}

func TestEarlyNotShownInEngineRoot(t *testing.T) {
	e := newEarlyEnv(t)
	e.setStops(t, sampleStops())
	if err := os.MkdirAll(filepath.Join(e.root, "engine", "src"), 0o755); err != nil {
		t.Fatal(err)
	}
	if err := os.MkdirAll(filepath.Join(e.root, "go"), 0o755); err != nil {
		t.Fatal(err)
	}
	if got := editTwoAndPost(t, e); got != "GREEN 2" || len(e.earlyCalls()) != 0 {
		t.Fatalf("engine の根では出さない: %q %v", got, e.earlyCalls())
	}
}

func TestEarlyShownAfterHandWrittenGreenCheckOnce(t *testing.T) {
	e := newEarlyEnv(t)
	e.setStops(t, sampleStops())
	e.start(t, "S")
	e.edit(t, "src/A.flix", "a2")
	e.post(t, "S", "Write", map[string]any{"file_path": filepath.Join(e.root, "src", "A.flix")}) // 閾値未満で流れない
	// 担当が手で打った check が緑で記録を書いた（hook は差 0 で流れない）
	fp := checkfp.Scan(e.root, nil)
	checkfp.WriteRecord(e.root, e.root, &checkfp.Record{Dir: e.root, Sig: "S1", Code: 0, At: e.now.UnixNano() + 1e9, Files: fp.Hashes()})
	got := e.post(t, "S", "Bash", bashIn())
	if !strings.HasPrefix(got, "[gate] commit 前の検査 NG 7 件") || e.ran() != 0 {
		t.Fatalf("手の check が緑・未表示なら early だけ流す: ran=%d %q", e.ran(), got)
	}
	if again := e.post(t, "S", "Bash", bashIn()); again != "" || len(e.earlyCalls()) != 1 {
		t.Fatalf("同じ記録では 2 度出さない: %q %v", again, e.earlyCalls())
	}
}

func TestEarlyTimeoutIsOneLine(t *testing.T) {
	e := newEarlyEnv(t)
	e.setStops(t, sampleStops())
	e.cfg.Early.MaxSec = 1
	old := nudgeEarlyCmd
	nudgeEarlyCmd = func(self, root string, files []string) *exec.Cmd {
		c := old(self, root, files)
		c.Env = append(c.Env, "FGE_FAKE_EARLY_SLEEP=1")
		return c
	}
	oldGrace := nudgeKillGrace
	nudgeKillGrace = 500 * time.Millisecond
	t.Cleanup(func() { nudgeKillGrace = oldGrace })
	got := editTwoAndPost(t, e)
	if !strings.HasSuffix(got, "\n[gate] 時間内に終わらなかった → bin/fge precommit --early") {
		t.Fatalf("%q", got)
	}
}

func TestEarlyOffWithoutConfig(t *testing.T) {
	e := newEarlyEnv(t)
	e.cfg.Early = nil
	e.setStops(t, sampleStops())
	if got := editTwoAndPost(t, e); got != "GREEN 2" || len(e.earlyCalls()) != 0 {
		t.Fatalf("early の設定が無ければ出さない: %q", got)
	}
}

func stateOf(t *testing.T, e *earlyEnv, session string) *nudgeAgent {
	t.Helper()
	ag := &nudgeAgent{}
	if !readJSON(filepath.Join(e.root, "build", "check-nudge", "state-"+nudgeKey(Payload{"session_id": session})+".json"), ag) {
		t.Fatal("state が読めない")
	}
	return ag
}

func TestEarlyFirstBashWithoutLastOnlyRecordsLast(t *testing.T) {
	e := newEarlyEnv(t)
	e.setStops(t, sampleStops())
	e.edit(t, "src/A.flix", "a2")
	e.post(t, "S", "Bash", bashIn()) // SessionStart が無く Last が無い最初の Bash
	ag := stateOf(t, e, "S")
	if len(ag.Touched) != 0 || ag.Last == nil {
		t.Fatalf("足さずに Last だけ入れる: touched=%v last=%v", ag.Touched, ag.Last != nil)
	}
	e.edit(t, "src/A.flix", "a3")
	e.post(t, "S", "Bash", bashIn())
	if ag := stateOf(t, e, "S"); len(ag.Touched) != 1 || ag.Touched[0] != "src/A.flix" {
		t.Fatalf("次の Bash からは足す: %v", ag.Touched)
	}
}

func TestEarlySkipsDeletedTouchedFile(t *testing.T) {
	e := newEarlyEnv(t)
	e.setStops(t, sampleStops())
	e.start(t, "S")
	e.edit(t, "src/A.flix", "a2")
	e.post(t, "S", "Write", map[string]any{"file_path": filepath.Join(e.root, "src", "A.flix")})
	e.edit(t, "src/B.flix", "b2")
	e.post(t, "S", "Write", map[string]any{"file_path": filepath.Join(e.root, "src", "B.flix")})
	e.edit(t, "src/C.flix", "c")
	e.edit(t, "src/D.flix", "d")
	e.edit(t, "src/E.flix", "e")
	os.Remove(filepath.Join(e.root, "src", "A.flix"))
	e.now = e.now.Add(200 * time.Second)
	e.post(t, "S", "Write", map[string]any{"file_path": filepath.Join(e.root, "src", "C.flix")})
	calls := e.earlyCalls()
	if len(calls) == 0 || strings.Contains(calls[len(calls)-1], "src/A.flix") {
		t.Fatalf("消したファイルは渡さない: %v", calls)
	}
}

func TestEarlyTouchedIsCapped(t *testing.T) {
	ag := &nudgeAgent{Last: map[string]string{}}
	for i := 0; i < maxTouched+50; i++ {
		ag.Touched = append(ag.Touched, fmt.Sprintf("src/F%d.flix", i))
	}
	ag.trackTouched(t.TempDir(), Payload{"tool_name": "Bash"}, checkfp.FP{})
	if len(ag.Touched) != maxTouched || ag.Touched[len(ag.Touched)-1] != fmt.Sprintf("src/F%d.flix", maxTouched+49) {
		t.Fatalf("古い方から捨てる: %d", len(ag.Touched))
	}
}

// testdata/early-report.json は precommit.EarlyReport の出力（precommit の early_test が同じ物と突き合わせる）。
func TestEarlyReportShapeMatchesPrecommitOutput(t *testing.T) {
	data, err := os.ReadFile("testdata/early-report.json")
	if err != nil {
		t.Fatal(err)
	}
	var rep earlyReport
	if err := json.Unmarshal(data, &rep); err != nil || len(rep.Stops) != 1 || rep.Stops[0].ID != "quadratic" || rep.Stops[0].Count != 2 ||
		rep.Stops[0].Sites[0] != "src/A.flix:4" || rep.Stops[0].Hint != "h" || len(rep.Notes) != 1 {
		t.Fatalf("precommit の JSON を hooks が読めない: %v %+v", err, rep)
	}
}

func TestEarlyWholeMessageIncludingGreenFitsFourteenLines(t *testing.T) {
	e := newEarlyEnv(t)
	var stops []earlyStop
	for i := 0; i < 30; i++ {
		stops = append(stops, earlyStop{ID: fmt.Sprintf("rule-%02d", i), Count: 3, Sites: []string{"src/A.flix:1"}, Hint: "h"})
	}
	e.setStops(t, stops)
	got := editTwoAndPost(t, e)
	if n, _, total := lineStats(got); n > 14 || total > 1500 {
		t.Fatalf("緑の行を含めて 14 行・1500 字: %d 行 %d 字\n%s", n, total, got)
	}
}
