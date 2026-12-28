package launcher

import (
	"bytes"
	"fmt"
	"io"
	"os"
	"os/exec"
	"path/filepath"
	"runtime"
	"strings"
	"testing"
	"time"
)

// fakeEngine は、呼ばれた引数と環境変数の一部を calls.log に 1 行ずつ書く偽の bin/headless-run と bin/flix を持つ engine。
func fakeEngine(t *testing.T) (engine, calls string) {
	t.Helper()
	if runtime.GOOS == "windows" {
		t.Skip("偽のスクリプトは sh で書く")
	}
	engine = t.TempDir()
	calls = filepath.Join(engine, "calls.log")
	script := `#!/bin/sh
echo "$(basename "$0") $* JAVA_TOOL_OPTIONS=${JAVA_TOOL_OPTIONS:-} SHOT=${SHOT:-} START=${START:-} DEBUG=${DEBUG:-} FALLBACK=${FGE_HEADLESS_FALLBACK:-} BOT_RUNS=${BOT_RUNS:-} FLOW=${FLOW:-} VARIANTS=${FLIX_GE_SHADER_VARIANTS:-}" >> "` + calls + `"
case "$*" in *fail*) exit 7 ;; esac
case "$*" in Palette.write) echo palette > assets/x.palette.json ;; esac
exit 0
`
	for _, n := range []string{"headless-run", "flix"} {
		p := filepath.Join(engine, "bin", n)
		if err := os.MkdirAll(filepath.Dir(p), 0o755); err != nil {
			t.Fatal(err)
		}
		if err := os.WriteFile(p, []byte(script), 0o755); err != nil {
			t.Fatal(err)
		}
	}
	return engine, calls
}

func newTestLauncher(t *testing.T, project string) (*Launcher, string, *bytes.Buffer) {
	t.Helper()
	engine, calls := fakeEngine(t)
	t.Setenv("JAVA_TOOL_OPTIONS", "")
	root := t.TempDir()
	if project != "" {
		if err := os.WriteFile(filepath.Join(root, "project.json"), []byte(project), 0o644); err != nil {
			t.Fatal(err)
		}
	}
	p, err := LoadProject(root)
	if err != nil {
		t.Fatal(err)
	}
	self, err := exec.LookPath("true")
	if err != nil {
		t.Skip("true が無い")
	}
	var out bytes.Buffer
	return &Launcher{Root: root, Engine: engine, Self: self, Project: p, Stdout: &out, Stderr: &out}, calls, &out
}

func readCalls(t *testing.T, calls string) []string {
	t.Helper()
	b, err := os.ReadFile(calls)
	if err != nil {
		return nil
	}
	return strings.Split(strings.TrimSpace(string(b)), "\n")
}

func TestRenderAllRunsSceneRenderAllHeadless(t *testing.T) {
	l, calls, _ := newTestLauncher(t, "")
	if code := l.RenderAll(nil); code != 0 {
		t.Fatalf("code %d", code)
	}
	got := readCalls(t, calls)
	if len(got) != 1 || !strings.HasPrefix(got[0], "headless-run SceneRender.all JAVA_TOOL_OPTIONS=-Djava.awt.headless=true ") {
		t.Fatalf("calls %q", got)
	}
}

func TestRenderAllEmptiesShotsDirAndKeepsGallery(t *testing.T) {
	l, _, _ := newTestLauncher(t, "")
	stale := filepath.Join(l.Root, "build", "shots", "gone.png")
	kept := filepath.Join(l.Root, "gallery", "mine.png")
	for _, p := range []string{stale, kept} {
		os.MkdirAll(filepath.Dir(p), 0o755)
		os.WriteFile(p, []byte("x"), 0o644)
	}
	l.RenderAll(nil)
	if _, err := os.Stat(stale); err == nil {
		t.Error("前の回の build/shots/ の絵が残った")
	}
	if _, err := os.Stat(kept); err != nil {
		t.Error("gallery/ の絵を消した")
	}
}

func TestRenderPassesShotsJoinedBySpace(t *testing.T) {
	l, calls, _ := newTestLauncher(t, "")
	l.Render([]string{"title", "boss"}, nil)
	if got := readCalls(t, calls); len(got) != 1 || !strings.Contains(got[0], "SceneRender.one ") || !strings.Contains(got[0], "SHOT=title boss START=") {
		t.Fatalf("calls %q", got)
	}
}

func TestPlayWithShotOpensWindowFromTheShotPaused(t *testing.T) {
	l, calls, _ := newTestLauncher(t, "")
	l.Play("boss", false, nil)
	got := readCalls(t, calls)
	if len(got) != 1 || !strings.HasPrefix(got[0], "headless-run --window main JAVA_TOOL_OPTIONS= ") ||
		!strings.Contains(got[0], "START=shot:boss DEBUG=1 FALLBACK=1") {
		t.Fatalf("calls %q", got)
	}
}

func TestPlayRecordsShaderVariantsOnlyForWebGames(t *testing.T) {
	l, calls, _ := newTestLauncher(t, "")
	l.Play("", false, nil)
	if err := os.MkdirAll(filepath.Join(l.Root, "web"), 0o755); err != nil {
		t.Fatal(err)
	}
	if err := os.WriteFile(filepath.Join(l.Root, "web", "WebMain.flix"), []byte("def main(): Unit = ()\n"), 0o644); err != nil {
		t.Fatal(err)
	}
	l.Play("", true, nil)
	got := readCalls(t, calls)
	want := filepath.Join(l.Root, "web", "shader-variants.json")
	if len(got) != 2 || !strings.HasSuffix(got[0], "VARIANTS=") || !strings.HasSuffix(got[1], "VARIANTS="+want) {
		t.Fatalf("calls %q", got)
	}
}

func TestDebugSetsDebugTrue(t *testing.T) {
	l, calls, _ := newTestLauncher(t, "")
	l.Play("", true, nil)
	if got := readCalls(t, calls); len(got) != 1 || !strings.Contains(got[0], "DEBUG=true") {
		t.Fatalf("calls %q", got)
	}
}

func TestHeadlessReturnsTheEntryExitCode(t *testing.T) {
	l, _, _ := newTestLauncher(t, "")
	if code := l.Headless("Mod.fail", nil); code != 7 {
		t.Fatalf("code %d", code)
	}
}

func TestTaskUsesEnvDefaultUnlessOverridden(t *testing.T) {
	l, calls, _ := newTestLauncher(t, `{"tasks": {"bot": {"entry": "BotRun.play", "env": {"BOT_RUNS": "5"}}}}`)
	l.Task("bot", nil)
	l.Task("bot", map[string]string{"BOT_RUNS": "1"})
	got := readCalls(t, calls)
	if len(got) != 2 || !strings.Contains(got[0], "BOT_RUNS=5") || !strings.Contains(got[1], "BOT_RUNS=1") {
		t.Fatalf("calls %q", got)
	}
}

func TestTaskOutsideEnvironmentBeatsTheDefault(t *testing.T) {
	l, calls, _ := newTestLauncher(t, `{"tasks": {"bot": {"entry": "BotRun.play", "env": {"BOT_RUNS": "5"}}}}`)
	t.Setenv("BOT_RUNS", "3")
	l.Task("bot", nil)
	if got := readCalls(t, calls); len(got) != 1 || !strings.Contains(got[0], "BOT_RUNS=3") {
		t.Fatalf("calls %q", got)
	}
}

func TestUnknownTaskFailsWithTheList(t *testing.T) {
	l, _, out := newTestLauncher(t, `{"tasks": {"bot": {"entry": "BotRun.play", "about": "自動で遊ぶ"}}}`)
	if code := l.Task("nope", nil); code != 2 || !strings.Contains(out.String(), "自動で遊ぶ") {
		t.Fatalf("code %d out %q", code, out.String())
	}
}

func TestPrebuildRunsWhenADepIsNewerAndTouchesTheOutput(t *testing.T) {
	l, calls, _ := newTestLauncher(t, `{"prebuild": [{"out": "assets/x.palette.json", "deps": ["assets/x.theme.json"], "entry": "Palette.write"}]}`)
	assets := filepath.Join(l.Root, "assets")
	os.MkdirAll(assets, 0o755)
	os.WriteFile(filepath.Join(assets, "x.palette.json"), []byte("palette\n"), 0o644)
	old := time.Now().Add(-time.Hour)
	os.Chtimes(filepath.Join(assets, "x.palette.json"), old, old)
	os.WriteFile(filepath.Join(assets, "x.theme.json"), []byte("{}"), 0o644)
	l.RenderAll(nil)
	got := readCalls(t, calls)
	if len(got) != 2 || !strings.HasPrefix(got[0], "headless-run Palette.write ") {
		t.Fatalf("calls %q", got)
	}
	info, _ := os.Stat(filepath.Join(assets, "x.palette.json"))
	if !info.ModTime().After(old.Add(time.Minute)) {
		t.Fatal("出力の時刻が新しくなっていない")
	}
}

func TestPrebuildSkipsWhenTheOutputIsNewer(t *testing.T) {
	l, calls, _ := newTestLauncher(t, `{"prebuild": [{"out": "assets/x.palette.json", "deps": ["assets/x.theme.json"], "entry": "Palette.write"}]}`)
	assets := filepath.Join(l.Root, "assets")
	os.MkdirAll(assets, 0o755)
	os.WriteFile(filepath.Join(assets, "x.theme.json"), []byte("{}"), 0o644)
	old := time.Now().Add(-time.Hour)
	os.Chtimes(filepath.Join(assets, "x.theme.json"), old, old)
	os.WriteFile(filepath.Join(assets, "x.palette.json"), []byte("palette\n"), 0o644)
	l.RenderAll(nil)
	if got := readCalls(t, calls); len(got) != 1 {
		t.Fatalf("calls %q", got)
	}
}

func TestPrebuildStopsOnAMissingDep(t *testing.T) {
	l, calls, _ := newTestLauncher(t, `{"prebuild": [{"out": "a.json", "deps": ["missing.json"], "entry": "Palette.write"}]}`)
	os.WriteFile(filepath.Join(l.Root, "a.json"), nil, 0o644)
	if code := l.RenderAll(nil); code != 2 || len(readCalls(t, calls)) != 0 {
		t.Fatalf("code %d", code)
	}
}

func TestTestWritesFailMarkAndReturnsOneOnRed(t *testing.T) {
	l, _, _ := newTestLauncher(t, "")
	os.WriteFile(filepath.Join(l.Engine, "bin", "flix"), []byte("#!/bin/sh\necho red\nexit 3\n"), 0o755)
	if code := l.Test(nil); code != 1 {
		t.Fatalf("code %d", code)
	}
	if _, err := os.Stat(filepath.Join(l.Root, ".test-logs", "test.fail")); err != nil {
		t.Fatal("test.fail が無い")
	}
}

// fakeExplainTest は赤の要約を作る子を、決まった文を出すこの test の binary 自身に差し替える（self の explain-error は呼ばない）。
// WhyNot: sh で代えない。go/ の中から sh を起こさない決まり（Windows に sh が無い）。
func fakeExplainTest(l *Launcher, summary string) {
	l.explainTestCmd = func(int) *exec.Cmd {
		c := exec.Command(os.Args[0], "-test.run=^TestHelperExplainTestChild$")
		c.Env = append(os.Environ(), "FGE_FAKE_EXPLAIN_SUMMARY="+summary)
		return c
	}
}

// TestHelperExplainTestChild は fakeExplainTest の子として起きた時だけ、標準入力を捨てて決まった文を出す。
func TestHelperExplainTestChild(t *testing.T) {
	summary, ok := os.LookupEnv("FGE_FAKE_EXPLAIN_SUMMARY")
	if !ok {
		return
	}
	io.Copy(io.Discard, os.Stdin)
	fmt.Fprint(os.Stdout, summary)
	os.Exit(0)
}

func setFlixOutput(t *testing.T, l *Launcher, script string) {
	t.Helper()
	if err := os.WriteFile(filepath.Join(l.Engine, "bin", "flix"), []byte("#!/bin/sh\n"+script), 0o755); err != nil {
		t.Fatal(err)
	}
}

// 赤: 標準出力は子の要約で、最後の行が「次の test の前に」。終了コード 1・test.fail ができる。
func TestTestPrintsTheSummaryOnRed(t *testing.T) {
	l, _, out := newTestLauncher(t, "")
	setFlixOutput(t, l, "echo red\nexit 3\n")
	fakeExplainTest(l, "[test] NG 2 件\n 1. A.a  test/A.flix:1\n→ 次の test の前に 2 件を全部直す\n")
	if code := l.Test(nil); code != 1 {
		t.Fatalf("code %d", code)
	}
	if _, err := os.Stat(filepath.Join(l.Root, ".test-logs", "test.fail")); err != nil {
		t.Fatal("test.fail が無い")
	}
	lines := strings.Split(strings.TrimSpace(out.String()), "\n")
	if lines[0] != "[test] NG 2 件" || !strings.HasPrefix(lines[len(lines)-1], "→ 次の test の前に") || len(lines) != 3 {
		t.Fatalf("out %q", out.String())
	}
}

// 赤の要約の後に、同時に流した時の知らせを続ける。
func TestTestRedKeepsRunnerNotes(t *testing.T) {
	l, _, out := newTestLauncher(t, "")
	setFlixOutput(t, l, "echo red\necho '[flix-test] note'\nexit 1\n")
	fakeExplainTest(l, "[test] NG 1 件\n")
	l.Test(nil)
	if got := out.String(); got != "[test] NG 1 件\n[flix-test] note\n" {
		t.Errorf("out %q", got)
	}
}

// 既定の上限でメモリ不足になったら広げて流し直す。人が決めた上限では流し直さない。
func TestTestWidensTheHeapOnce(t *testing.T) {
	t.Setenv("FGE_MAX_RAM_PERCENT", "")
	script := "[ \"$FGE_MAX_RAM_PERCENT $FGE_TEST_JOBS\" = '50 1' ] && { echo passed; exit 0; }\necho '[flix] メモリの上限（物理メモリの 12.50%）に届いた。'\nexit 3\n"
	for _, c := range []struct {
		vars map[string]string
		want int
	}{
		{nil, 0},
		{map[string]string{"FGE_MAX_RAM_PERCENT": "10"}, 1},
	} {
		l, _, _ := newTestLauncher(t, "")
		setFlixOutput(t, l, script)
		if got := l.Test(c.vars); got != c.want {
			t.Errorf("%v: code %d（狙い %d）", c.vars, got, c.want)
		}
	}
}

// check も既定の上限でメモリ不足になったら広げて流し直す。人が決めた上限での赤は記録せず、次は流し直す。
func TestCheckWidensTheHeapAndForgetsOutOfMemory(t *testing.T) {
	t.Setenv("FGE_MAX_RAM_PERCENT", "")
	script := "[ \"$FGE_MAX_RAM_PERCENT\" = 50 ] && exit 0\necho '[flix] メモリの上限（物理メモリの 12.50%）に届いた。'\nexit 3\n"
	l, _, _ := newTestLauncher(t, "")
	setFlixOutput(t, l, script)
	t.Setenv("FGE_MAX_RAM_PERCENT", "10")
	if got := l.Check(nil); got != 3 {
		t.Errorf("上限 10: code %d（狙い 3）", got)
	}
	t.Setenv("FGE_MAX_RAM_PERCENT", "")
	if got := l.Check(nil); got != 0 {
		t.Errorf("上限なし: code %d（狙い 0）", got)
	}
}

// 同時に流す数は既定で 4。人が決めた数が勝ち、シェーダーの記録を集める回は 1 件ずつ。
func TestTestJobs(t *testing.T) {
	t.Setenv("FGE_TEST_JOBS", "")
	for _, c := range []struct {
		vars map[string]string
		want string
	}{
		{nil, "jobs=4"},
		{map[string]string{"FGE_TEST_JOBS": "2"}, "jobs=2"},
		{map[string]string{"FLIX_GE_SHADER_VARIANTS": "x.json"}, "jobs="},
	} {
		l, _, out := newTestLauncher(t, "")
		setFlixOutput(t, l, "echo jobs=$FGE_TEST_JOBS\n")
		l.Test(c.vars)
		if got := strings.TrimSpace(out.String()); got != c.want {
			t.Errorf("%v: %q（狙い %q）", c.vars, got, c.want)
		}
	}
}

// 子が空を返した時は末尾 40 行へ戻る。
func TestTestFallsBackToTail40WhenTheSummaryIsEmpty(t *testing.T) {
	l, _, out := newTestLauncher(t, "")
	setFlixOutput(t, l, "i=1\nwhile [ $i -le 60 ]; do echo line$i; i=$((i+1)); done\nexit 3\n")
	fakeExplainTest(l, "")
	l.Test(nil)
	lines := strings.Split(strings.TrimSpace(out.String()), "\n")
	if len(lines) != 40 || lines[0] != "line21" || lines[39] != "line60" {
		t.Fatalf("lines %d %q..%q", len(lines), lines[0], lines[len(lines)-1])
	}
}

// 緑は末尾 5 行のまま、色だけ消す（grep Passed: 47 が当たる）。
func TestTestGreenKeepsFiveLinesWithoutColor(t *testing.T) {
	l, _, out := newTestLauncher(t, "")
	rules, err := os.ReadFile(filepath.Join("..", "..", "..", "bin", "lint-rules", "explain-error.json"))
	if err != nil {
		t.Fatal(err)
	}
	dir := filepath.Join(l.Engine, "bin", "lint-rules")
	os.MkdirAll(dir, 0o755)
	os.WriteFile(filepath.Join(dir, "explain-error.json"), rules, 0o644)
	setFlixOutput(t, l, "printf 'a\\nb\\nc\\nd\\ne\\nf\\n\\033[1mPassed: \\033[32m47\\033[0m, Failed: 0\\n'\n")
	if code := l.Test(nil); code != 0 {
		t.Fatalf("code %d", code)
	}
	got := out.String()
	if strings.Contains(got, "\x1b") || strings.Count(got, "\n") != 5 || !strings.Contains(got, "Passed: 47, Failed: 0") {
		t.Fatalf("out %q", got)
	}
}

// 規約が読めない engine でも緑は止めず、今の末尾 5 行のまま出す。
func TestTestGreenWithoutRulesPrintsRawTail(t *testing.T) {
	l, _, out := newTestLauncher(t, "")
	setFlixOutput(t, l, "printf '\\033[32mok\\033[0m\\n'\n")
	if code := l.Test(nil); code != 0 || !strings.Contains(out.String(), "\x1b[32mok") {
		t.Fatalf("code %d out %q", code, out.String())
	}
}

func TestCheckRunsFlixCheckIntoTheLog(t *testing.T) {
	l, calls, _ := newTestLauncher(t, "")
	l.Check(map[string]string{"QUIET": "0"})
	if got := readCalls(t, calls); len(got) != 1 || !strings.HasPrefix(got[0], "flix check ") {
		t.Fatalf("calls %q", got)
	}
	if _, err := os.Stat(filepath.Join(l.Root, ".test-logs", "check.log")); err != nil {
		t.Fatal("check.log が無い")
	}
}

func TestLoadProjectRejectsTaskWithBothEntryAndCmd(t *testing.T) {
	root := t.TempDir()
	os.WriteFile(filepath.Join(root, "project.json"), []byte(`{"tasks": {"x": {"entry": "A.b", "cmd": ["python3"]}}}`), 0o644)
	if _, err := LoadProject(root); err == nil {
		t.Fatal("want error")
	}
}

func TestLoadProjectWithoutProjectJsonIsEmpty(t *testing.T) {
	p, err := LoadProject(t.TempDir())
	if err != nil || len(p.Tasks) != 0 || len(p.Shots) != 0 {
		t.Fatalf("%+v %v", p, err)
	}
}

func TestSplitVarsSeparatesAssignmentsFromWords(t *testing.T) {
	vars, rest := SplitVars([]string{"title", "SHOT=a b", "--all", "x=y=z", "9X=1"})
	if vars["SHOT"] != "a b" || vars["x"] != "y=z" || len(rest) != 3 || rest[2] != "9X=1" {
		t.Fatalf("%v %v", vars, rest)
	}
}

func TestTailLinesCountsLikeTail(t *testing.T) {
	if got := string(tailLines([]byte("a\nb\nc\n"), 2)); got != "b\nc\n" {
		t.Fatalf("got %q", got)
	}
	if got := string(tailLines([]byte("a\nb"), 5)); got != "a\nb" {
		t.Fatalf("got %q", got)
	}
}
