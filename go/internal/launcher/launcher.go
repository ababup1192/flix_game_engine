// Package launcher は、ゲームの make の run・debug・render・render-all・check・test・flow とゲーム固有の作業が流していた物を
// Go から流す（plans/windows.md の 5 節 #4〜#6）。engine の sh のスクリプト（bin/headless-run・bin/flix・bin/with-sample-tests）は
// shellrun で起こすので、Windows でも Git Bash の上で同じスクリプトが走る。
//
// 流す中身（環境変数・入口・ログの置き場）は mk/game.mk の同じターゲットにそろえる。make のターゲットはこれを呼ぶ 1 行の別名。
package launcher

import (
	"bytes"
	"context"
	"fmt"
	"io"
	"os"
	"os/exec"
	"path/filepath"
	"regexp"
	"slices"
	"strings"
	"time"

	"github.com/ababup1192/flix_game_engine/go/internal/checkfp"
	"github.com/ababup1192/flix_game_engine/go/internal/explainerror"
	"github.com/ababup1192/flix_game_engine/go/internal/fontgate"
	"github.com/ababup1192/flix_game_engine/go/internal/plugins"
	"github.com/ababup1192/flix_game_engine/go/internal/proctree"
	"github.com/ababup1192/flix_game_engine/go/internal/shellrun"
	"github.com/ababup1192/flix_game_engine/go/internal/shotsdir"
	"github.com/ababup1192/flix_game_engine/go/internal/status"
	"github.com/ababup1192/flix_game_engine/go/internal/toolfind"
)

// Launcher は 1 つのゲームの根で流す物。
type Launcher struct {
	Root, Engine string
	// Self は fge-go の実行ファイル（explain-error・resident stop を同じ版で呼ぶ）。
	Self           string
	Project        Project
	Stdout, Stderr io.Writer
	// explainTestCmd は赤の test.log を要約する子を作る（テストが差し替える。nil なら自分自身の explain-error --test）。
	explainTestCmd func(code int) *exec.Cmd
}

// New はゲームの根 root の Launcher。engine の場所は make の ENGINE と同じ決まり（status.ResolveEngineDir）。
func New(root string) (*Launcher, error) {
	engine, _ := status.ResolveEngineDir(root)
	if engine == "" {
		return nil, fmt.Errorf("engine が見つかりません（%s）。flix.toml の版の engine を fge engines install で入れるか、local.mk に ENGINE := <engine の場所> を書く", root)
	}
	if abs, err := filepath.Abs(engine); err == nil {
		engine = abs
	}
	if _, err := os.Stat(filepath.Join(engine, "bin", "headless-run")); err != nil {
		return nil, fmt.Errorf("engine %s に bin/headless-run がありません。配った engine なら fge engines install <flix.toml の版> で入れる", engine)
	}
	p, err := LoadProject(root)
	if err != nil {
		return nil, err
	}
	// 子（explain-error・headless-run の中の fge-go）が同じ engine を引くように渡す。
	os.Setenv("ENGINE", engine)
	self, err := os.Executable()
	if err != nil {
		return nil, err
	}
	return &Launcher{Root: root, Engine: engine, Self: self, Project: p, Stdout: os.Stdout, Stderr: os.Stderr}, nil
}

var varNameRe = regexp.MustCompile(`^[A-Za-z_][A-Za-z0-9_]*$`)

// SplitVars は引数を K=V（環境変数として渡す物）とそれ以外に分ける。
func SplitVars(args []string) (vars map[string]string, rest []string) {
	vars = map[string]string{}
	for _, a := range args {
		if k, v, ok := strings.Cut(a, "="); ok && varNameRe.MatchString(k) {
			vars[k] = v
			continue
		}
		rest = append(rest, a)
	}
	return vars, rest
}

// withEnv は env の上に vars を重ねた物（同じ名前は vars が勝つ）。
func withEnv(env []string, vars map[string]string) []string {
	out := make([]string, 0, len(env)+len(vars))
	for _, kv := range env {
		k, _, _ := strings.Cut(kv, "=")
		if _, over := vars[k]; !over {
			out = append(out, kv)
		}
	}
	for k, v := range vars {
		out = append(out, k+"="+v)
	}
	return out
}

func (l *Launcher) script(name string) string { return filepath.Join(l.Engine, "bin", name) }

func (l *Launcher) wire(cmd *exec.Cmd) *exec.Cmd {
	cmd.Dir = l.Root
	cmd.Stdin, cmd.Stdout, cmd.Stderr = os.Stdin, l.Stdout, l.Stderr
	return cmd
}

// HeadlessVars はヘッドレスで流す時に足す環境変数（mk/game.mk の HEADLESS_RUN と同じ）。
func HeadlessVars() map[string]string {
	return map[string]string{"JAVA_TOOL_OPTIONS": "-Djava.awt.headless=true"}
}

// headless は bin/headless-run を entry で流す。window ならウィンドウあり（--window）。vars は環境変数として渡す。
func (l *Launcher) headless(entry string, window bool, vars map[string]string) int {
	args := []string{entry}
	if window {
		args = []string{"--window", entry}
	}
	cmd, err := shellrun.Command(l.script("headless-run"), args...)
	if err != nil {
		fmt.Fprintln(l.Stderr, err)
		return 2
	}
	cmd.Env = withEnv(os.Environ(), vars)
	return shellrun.Run(l.wire(cmd), "bin/headless-run")
}

// Headless はヘッドレスの入口を 1 つ流す（bin/fge headless）。
func (l *Launcher) Headless(entry string, vars map[string]string) int {
	return l.headless(entry, false, merge(HeadlessVars(), vars))
}

// BuildHeadlessJar は描き出しの入口の jar を新しくするだけで流さない（bin/headless-run --build-only）。
func (l *Launcher) BuildHeadlessJar() int {
	cmd, err := shellrun.Command(l.script("headless-run"), "--build-only")
	if err != nil {
		fmt.Fprintln(l.Stderr, err)
		return 2
	}
	return shellrun.Run(l.wire(cmd), "bin/headless-run")
}

// HeadlessCommand は入口 entry を流す形だけを作る（標準入出力と環境は呼ぶ側が決める）。
func (l *Launcher) HeadlessCommand(entry string) (*exec.Cmd, error) {
	cmd, err := shellrun.Command(l.script("headless-run"), entry)
	if err != nil {
		return nil, err
	}
	cmd.Dir = l.Root
	return cmd, nil
}

// Play はゲームをウィンドウありで起こす（make run・debug と同じ: 描き出しの jar から main を流し、jar を作れない時は flix run で続ける）。
// shot が空でなければ、その場面の World から F8 で止めた状態で開く。
func (l *Launcher) Play(shot string, debug bool, vars map[string]string) int {
	if code := l.fontGate(l.Stderr); code != 0 {
		return code
	}
	if code := l.RunPrebuild(); code != 0 {
		return code
	}
	base := map[string]string{"FGE_HEADLESS_FALLBACK": "1"}
	if debug {
		base["DEBUG"] = "true"
	}
	if shot != "" {
		base["START"] = "shot:" + shot
		base["DEBUG"] = "1"
	}
	if path, ok := l.shaderVariantsPath(); ok {
		base["FLIX_GE_SHADER_VARIANTS"] = path
	}
	return l.headless("main", true, merge(base, vars))
}

// shaderVariantsPath はブラウザ版を出すゲーム（web/WebMain.flix がある）の、3D の描き手が使ったシェーダーの鍵を記録するファイルの道。
// 書き出し（bin/fge export-web）はこの記録の分だけシェーダーの字を前もって作る。
// WhyNot: ゲームの Makefile で旗を立てない — Makefile を通らない外のゲームと Studio から走らせた時に記録が漏れる。
// WhyNot: web/ の無い 3D のゲームでも書かない — ブラウザに出さないゲームのフォルダに使わないファイルが増える。
func (l *Launcher) shaderVariantsPath() (string, bool) {
	if _, err := os.Stat(filepath.Join(l.Root, "web", "WebMain.flix")); err != nil {
		return "", false
	}
	abs, err := filepath.Abs(filepath.Join(l.Root, "web", "shader-variants.json"))
	if err != nil {
		return "", false
	}
	return abs, true
}

// Render は場面を 1 枚ずつ debug/<場面>.png へ GPU で描き出す（make render SHOT=）。GPU が使えなければ止める。
//
// WhyNot: GPU が使えない時に CPU で描かない — 絵が別物になり、それを見て直すと本番と合わない。CPU が要る時は人が FGE_GPU=off と書く。
func (l *Launcher) Render(shots []string, vars map[string]string) int {
	if code := l.fontGate(l.Stderr); code != 0 {
		return code
	}
	if code := l.RunPrebuild(); code != 0 {
		return code
	}
	code := l.Headless("SceneRender.one", merge(viewVars(shots), vars))
	if code != 0 {
		return code
	}
	// WhyNot: 並べる失敗で描き出しを落とさない — 個々の PNG はもう書けている。
	if path, names, err := WriteSheet(l.Root, shots); err != nil {
		fmt.Fprintf(l.Stderr, "[fge] 並べた 1 枚を書けません: %v\n", err)
	} else if path != "" {
		fmt.Fprintln(l.Stderr, SheetNote(path, names))
	}
	return code
}

// viewVars は見る 1 枚を描く時の環境変数。FGE_GPU を人が決めていなければ GPU だけにする。
func viewVars(shots []string) map[string]string {
	vars := map[string]string{"SHOT": strings.Join(shots, " ")}
	if os.Getenv("FGE_GPU") == "" {
		vars["FGE_GPU"] = "on"
	}
	return vars
}

// RenderAll は比べる全場面を build/shots/ へ描き出し、成否にかかわらずヘッドレスのゲームの常駐を止める（make render-all）。
//
// WhyNot: 描く前に build/shots/ を空にするのは、途中で落ちた回の絵が前の回の絵と混ざって比べられないように。
// gallery/ を空にしないのは、人が置いた絵が混ざりうるから。
func (l *Launcher) RenderAll(vars map[string]string) int {
	if code := l.fontGate(l.Stderr); code != 0 {
		return code
	}
	if code := l.RunPrebuild(); code != 0 {
		return code
	}
	if err := os.RemoveAll(filepath.Join(l.Root, filepath.FromSlash(shotsdir.Dir))); err != nil {
		fmt.Fprintf(l.Stderr, "[fge] %s/ を空にできません: %v\n", shotsdir.Dir, err)
		return 2
	}
	code := l.Headless("SceneRender.all", vars)
	l.stopResident()
	return code
}

// Flow は flow を画面なしで最後まで流す（make flow FLOW=）。
func (l *Launcher) Flow(flow string, vars map[string]string) int {
	if code := l.RunPrebuild(); code != 0 {
		return code
	}
	return l.Headless("E2e.play", merge(map[string]string{"FLOW": flow, "FLOW_MODE": "run"}, vars))
}

// stopResident はヘッドレスのゲームの常駐（HEADLESS_RESIDENT=1 の時に headless-run が起こす物）を止める。居なければ何もしない。
func (l *Launcher) stopResident() {
	cmd := l.wire(exec.Command(l.Self, "resident", "stop", "--dir", "."))
	_ = cmd.Run()
}

// RunPrebuild は project.json の prebuild のうち、入力が出力より新しい物を作り直す。
func (l *Launcher) RunPrebuild() int {
	for _, pb := range l.Project.Prebuild {
		stale, err := pb.Stale(l.Root)
		if err != nil {
			fmt.Fprintln(l.Stderr, err)
			return 2
		}
		if !stale {
			continue
		}
		fmt.Fprintf(l.Stderr, "[fge] %s を作り直す（%s）\n", pb.Out, pb.Entry)
		if code := l.Headless(pb.Entry, nil); code != 0 {
			return code
		}
		// WhyNot: 時刻を新しくする — 入口は中身が同じなら書き直さないので、そのままだと入力より古いまま毎回作り直す。
		now := time.Now()
		_ = os.Chtimes(filepath.Join(l.Root, pb.Out), now, now)
	}
	return 0
}

// Task はゲーム固有の作業 name を流す。vars は project.json の env の既定と外の環境変数を上書きする。
func (l *Launcher) Task(name string, vars map[string]string) int {
	t, ok := l.Project.Tasks[name]
	if !ok {
		fmt.Fprintf(l.Stderr, "task: project.json の tasks に %q がありません\n", name)
		l.ListTasks(l.Stderr)
		return 2
	}
	env := merge(t.defaults(), vars)
	if t.Entry != "" {
		if t.Window {
			return l.headless(t.Entry, true, env)
		}
		return l.Headless(t.Entry, env)
	}
	if len(t.Steps) > 0 {
		return l.runSteps(name, t.Steps, env)
	}
	cmd, err := l.taskCommand(t.Cmd)
	if err != nil {
		fmt.Fprintln(l.Stderr, err)
		return 2
	}
	cmd.Env = withEnv(os.Environ(), env)
	return shellrun.Run(l.wire(cmd), t.Cmd[0])
}

// TaskIn は Task と同じ作業を、ctx が閉じたら子孫ごと止める形で流す（録画の後の作業など、ほかの仕事の途中で流す時）。
func (l *Launcher) TaskIn(ctx context.Context, name string, vars map[string]string) error {
	if _, ok := l.Project.Tasks[name]; !ok {
		return fmt.Errorf("project.json の tasks に %q がありません", name)
	}
	return (&stepRun{l: l}).task(ctx, name, vars, false)
}

// taskCommand は cmd の並びを起こす形。先頭が外のツールの名前（blender・ffmpeg・ffprobe・python3）なら、OS ごとの場所を探して置き換える。
func (l *Launcher) taskCommand(argv []string) (*exec.Cmd, error) {
	if toolfind.Known(argv[0]) {
		head, err := toolfind.Native().Find(argv[0], l.Root, l.Engine)
		if err != nil {
			return nil, err
		}
		full := append(slices.Clone(head), argv[1:]...)
		return exec.Command(full[0], full[1:]...), nil
	}
	return exec.Command(argv[0], argv[1:]...), nil
}

// ListTasks は tasks の名前と説明を w へ出す。
func (l *Launcher) ListTasks(w io.Writer) {
	names := l.Project.TaskNames()
	if len(names) == 0 {
		fmt.Fprintln(w, "  （project.json に tasks がありません）")
		return
	}
	for _, n := range names {
		t := l.Project.Tasks[n]
		fmt.Fprintf(w, "  %-14s %s\n", n, t.About)
	}
}

// Check は型検査だけを流す（make check）。全文は .test-logs/check.log・画面には explain-error の要約。
// 流すのは素の bin/flix check（1 回きりの JVM）。vars の QUIET=0 で全文を出す（外の環境変数でも同じ）。
// 入力（checkfp.Sig）が前の check と同じなら流さず前の結果を返す（FRESH=1 で流し直す）。
func (l *Launcher) Check(vars map[string]string) int {
	code := l.typeCheck(vars)
	if gate := l.fontGate(l.Stdout); code == 0 {
		return gate
	}
	return code
}

// fontGate は書体が未選択なら字を出して 1 を返す。知らせは出すだけで止めない。
func (l *Launcher) fontGate(w io.Writer) int {
	r := fontgate.Check(l.Root)
	for _, n := range r.Notices {
		fmt.Fprintf(w, "[font] %s\n", n)
	}
	if !r.Blocks(false) {
		return 0
	}
	fmt.Fprintf(w, "[font] %s\n", r.Message(false))
	return 1
}

func (l *Launcher) typeCheck(vars map[string]string) int {
	if e := plugins.VerifySelection(l.Root, l.Engine, ""); e != nil {
		fmt.Fprintln(l.Stderr, e)
		return 1
	}
	quiet := lookup(vars, "QUIET") != "0"
	fresh := lookup(vars, "FRESH") == "1"
	fp := checkfp.Scan(l.Root, nil)
	sig := checkfp.Sig(l.Root, fp, l.checkBin())
	if !fresh {
		if rec := l.reusable(sig, quiet); rec != nil {
			return l.replay(rec, quiet)
		}
	}
	lock, rec := l.takeCheckLock(sig, quiet, fresh)
	if rec != nil {
		return l.replay(rec, quiet)
	}
	defer lock.Release()
	logPath := l.checkLogPath()
	if err := os.MkdirAll(filepath.Dir(logPath), 0o755); err != nil {
		fmt.Fprintln(l.Stderr, err)
		return 2
	}
	code, started := l.runCheck(logPath, nil)
	if started && lookup(nil, "FGE_MAX_RAM_PERCENT") == "" && hitHeapLimit(code, logPath) {
		fmt.Fprintln(l.Stdout, "[check] "+widenNotice)
		code, started = l.runCheck(logPath, map[string]string{"FGE_MAX_RAM_PERCENT": widePercent})
	}
	if !started {
		return 2
	}
	if code != 0 {
		keepFailedCheckLog(logPath)
	}
	// 要約は QUIET の別なく作って記録へ書く（次の QUIET な呼びが使い回せるように）。
	summary := l.explainTo(code, logPath)
	// WhyNot: メモリ不足は記録しない — 入力の fingerprint に上限の値が無いので、上限を上げて打ち直しても前の赤を返してしまう。
	if !hitHeapLimit(code, logPath) {
		l.writeCheckRecord(fp, sig, code, summary)
	}
	if !quiet {
		b, _ := os.ReadFile(logPath)
		l.Stdout.Write(b)
		return code
	}
	fmt.Fprint(l.Stdout, summary)
	return code
}

// runCheck は flix check を 1 回流してログへ書く。起こせなければ started が false。
func (l *Launcher) runCheck(logPath string, env map[string]string) (code int, started bool) {
	cmd, err := shellrun.Command(l.script("flix"), "check")
	if err != nil {
		fmt.Fprintln(l.Stderr, err)
		return 0, false
	}
	log, err := os.Create(logPath)
	if err != nil {
		fmt.Fprintln(l.Stderr, err)
		return 0, false
	}
	defer log.Close()
	cmd.Dir = l.Root
	cmd.Env = withEnv(os.Environ(), env)
	cmd.Stdout, cmd.Stderr = log, log
	return runCode(cmd), true
}

// testJobs はゲームのテストを同時に流す数の既定。
// WhyNot: もっと増やさない — 8 では 6 GB の上限を超えて落ちるゲームがあり、4 からの縮みも小さい。
const testJobs = "4"

// Test はテストを headless で流す（make test）。出力は .test-logs/test.log に落とし、緑なら色を消した末尾 5 行・赤なら
// 落ちた test の要約（名前・場所・期待と実際。読めなければ末尾 40 行）と .test-logs/test.fail（make status が読む）。
func (l *Launcher) Test(vars map[string]string) int {
	logs := filepath.Join(l.Root, ".test-logs")
	if err := os.MkdirAll(logs, 0o755); err != nil {
		fmt.Fprintln(l.Stderr, err)
		return 2
	}
	failMark := filepath.Join(logs, "test.fail")
	_ = os.Remove(failMark)
	logPath := filepath.Join(logs, "test.log")
	code, started := l.runTests(logPath, vars)
	if !started {
		return 2
	}
	b, _ := os.ReadFile(logPath)
	if lookup(vars, "FGE_MAX_RAM_PERCENT") == "" && hitHeapLimit(code, logPath) {
		fmt.Fprintln(l.Stdout, "[test] "+widenNotice)
		wide := map[string]string{"FGE_MAX_RAM_PERCENT": widePercent}
		// WhyNot: 同時に流す数を保たない — 物理メモリが 12 GB より小さい機械では既定の上限がもう 50% で、数を減らさないと同じ所で落ちる。
		if lookup(vars, "FGE_TEST_JOBS") == "" {
			wide["FGE_TEST_JOBS"] = "1"
		}
		if code, started = l.runTests(logPath, merge(vars, wide)); !started {
			return 2
		}
		b, _ = os.ReadFile(logPath)
	}
	if code == 0 {
		l.Stdout.Write(l.withoutAnsi(tailLines(b, 5)))
		return 0
	}
	_ = os.WriteFile(failMark, nil, 0o644)
	if summary := l.explainTestTo(code, logPath); summary != "" {
		fmt.Fprint(l.Stdout, summary, runnerNotes(b))
		return 1
	}
	l.Stdout.Write(tailLines(b, 40))
	return 1
}

// bin/flix の JVM がメモリ不足で終わった時の終了コード（-XX:+ExitOnOutOfMemoryError）と、その時にログへ書く知らせの頭。
const (
	oomExitCode = 3
	oomNotice   = "[flix] メモリの上限"
)

// メモリの既定の上限に届いた時に、流し直しで使う上限（物理メモリの何 %）と、その知らせ。
const (
	widePercent = "50"
	widenNotice = "メモリの既定の上限に届いたので、物理メモリの 50% まで広げて流し直します（次から初めに付ける: FGE_MAX_RAM_PERCENT=50）"
)

// hitHeapLimit は、logPath へ書いた bin/flix の JVM がメモリの上限に届いて終わったか。
func hitHeapLimit(code int, logPath string) bool {
	if code != oomExitCode {
		return false
	}
	b, _ := os.ReadFile(logPath)
	return bytes.Contains(b, []byte(oomNotice))
}

// runTests は flix test を 1 回流してログへ書く。起こせなければ started が false。
func (l *Launcher) runTests(logPath string, vars map[string]string) (code int, started bool) {
	flix := l.script("flix")
	var cmd *exec.Cmd
	var err error
	if sample := l.script("with-sample-tests"); shellrun.IsRunnable(sample) {
		cmd, err = shellrun.Command(sample, ".", filepath.ToSlash(flix), "test")
	} else {
		cmd, err = shellrun.Command(flix, "test")
	}
	if err != nil {
		fmt.Fprintln(l.Stderr, err)
		return 0, false
	}
	log, err := os.Create(logPath)
	if err != nil {
		fmt.Fprintln(l.Stderr, err)
		return 0, false
	}
	cmd.Dir = l.Root
	env := merge(HeadlessVars(), vars)
	// WhyNot: シェーダーの記録を集める回は同時に流さない — どのテストも 1 つの記録へ書き足す。
	if lookup(vars, "FGE_TEST_JOBS") == "" && lookup(vars, "FLIX_GE_SHADER_VARIANTS") == "" {
		env["FGE_TEST_JOBS"] = testJobs
	}
	cmd.Env = withEnv(os.Environ(), env)
	cmd.Stdout, cmd.Stderr = log, log
	code = shellrun.Run(cmd, "flix test")
	log.Close()
	return code, true
}

// runnerNotes は、テストを同時に流す TestRunner（bin/flix-test-runner）が最後に書いた知らせと、メモリの上限に届いた知らせの行。
func runnerNotes(log []byte) string {
	var notes strings.Builder
	for line := range strings.Lines(string(log)) {
		if strings.HasPrefix(line, "[flix-test] ") || strings.HasPrefix(line, oomNotice) {
			notes.WriteString(line)
		}
	}
	return notes.String()
}

// withoutAnsi は色の制御文字を消す（`grep Passed: 47` が当たるように）。規約が読めない時は何もしない。
//
// WhyNot: 子の explain-error へ緑も渡さない。緑は毎回で、子を 1 回起こす時間だけ遅くなるため。
func (l *Launcher) withoutAnsi(b []byte) []byte {
	r, err := explainerror.LoadRules(l.Engine)
	if err != nil {
		return b
	}
	return r.Ansi.ReplaceAll(b, nil)
}

// explainTestTo は赤の test.log の要約を作る。子が落ちた時・要約が空の時は空（呼び手が末尾 40 行へ戻る）。
func (l *Launcher) explainTestTo(code int, logPath string) string {
	in, err := os.Open(logPath)
	if err != nil {
		return ""
	}
	defer in.Close()
	build := l.explainTestCmd
	if build == nil {
		build = l.defaultExplainTestCmd
	}
	var buf bytes.Buffer
	explain := build(code)
	explain.Stdin, explain.Stdout, explain.Stderr = in, &buf, l.Stderr
	if err := explain.Run(); err != nil {
		return ""
	}
	return buf.String()
}

func (l *Launcher) defaultExplainTestCmd(code int) *exec.Cmd {
	c := exec.Command(l.Self, "explain-error", "--test", "--status", fmt.Sprint(code), "--log", filepath.Join(".test-logs", "test.log"))
	c.Dir = l.Root
	return c
}

func runCode(cmd *exec.Cmd) int {
	if err := cmd.Run(); err != nil {
		if _, ok := err.(*exec.ExitError); ok {
			return proctree.ExitCode(err)
		}
		fmt.Fprintf(cmd.Stderr, "%s を起動できません: %v\n", cmd.Path, err)
		return 2
	}
	return 0
}

// lookup は vars の値、無ければ外の環境変数。
func lookup(vars map[string]string, k string) string {
	if v, ok := vars[k]; ok {
		return v
	}
	return os.Getenv(k)
}

func merge(base, over map[string]string) map[string]string {
	out := map[string]string{}
	for k, v := range base {
		out[k] = v
	}
	for k, v := range over {
		out[k] = v
	}
	return out
}

// tailLines は b の最後の n 行（tail -n と同じく、最後の改行の後ろの字も 1 行と数える）。
func tailLines(b []byte, n int) []byte {
	trimmed := bytes.TrimSuffix(b, []byte("\n"))
	cut := len(trimmed)
	for i := 0; i < n; i++ {
		j := bytes.LastIndexByte(trimmed[:cut], '\n')
		if j < 0 {
			return b
		}
		cut = j
	}
	return b[cut+1:]
}
