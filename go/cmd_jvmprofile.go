package main

import (
	"encoding/json"
	"fmt"
	"os"
	"os/exec"
	"path/filepath"
	"regexp"
	"strconv"
	"strings"
	"time"

	"github.com/ababup1192/flix_game_engine/go/internal/javacmd"
	"github.com/ababup1192/flix_game_engine/go/internal/jvmprofile"
)

const jvmProfileUsage = "使い方: fge jvm-profile [--out <dir>] [--top N] [--thread <名前>] [--interval 10ms] [--alloc] -- <コマンド…>\n" +
	"  コマンド（例 make -C templates/game-starter-3d render SHOT=title・make test-engine・make run）を JFR を付けて流し、\n" +
	"  終わったら JVM ごとの標本を読んで、Flix の名前（Mod.fn）に直した自分の時間と含む時間の上位 N 件（既定 20）を出す\n" +
	"  --out（既定 build/jvm-profile）に rec-<pid>.jfr・collapsed.txt（flame graph 用・speedscope と flamegraph.pl で開ける）・summary.json を書く\n" +
	"  --thread は 1 つのスレッドの標本だけを数える（既定は全部）・--interval は標本の間隔（既定 10ms）\n" +
	"  --alloc は割り当て（jdk.ObjectAllocationSample）も読み、割り当てた場所と型の上位をバイトで出す（collapsed-alloc.txt・summary.json の alloc・GC の回数と停止の合計の 1 行）\n" +
	"  ブラウザ版は bin/fge web-perf --profile の役目（JIT は inline するので、JVM と wasm で重い所が違う）。知らせるだけで門ではない"

func init() {
	registerEngineOnly("jvm-profile",
		"コマンドを JFR 付きで流し、JVM の自分の時間と含む時間の上位を Flix の名前で出す（collapsed stacks も書く・知らせるだけ）",
		func(out, errOut *strings.Builder, rest []string, _ bool) int {
			return cmdJvmProfile(out, errOut, rest)
		})
}

type jvmProfileOptions struct {
	Out, Thread string
	Alloc       bool
	Top         int
	Interval    time.Duration
	Command     []string
}

func parseJvmProfileArgs(args []string) (jvmProfileOptions, error) {
	o := jvmProfileOptions{Out: filepath.Join("build", "jvm-profile"), Top: 20, Interval: 10 * time.Millisecond}
	for i := 0; i < len(args); i++ {
		a := args[i]
		if a == "--alloc" {
			o.Alloc = true
			continue
		}
		if a == "--" {
			o.Command = args[i+1:]
			break
		}
		switch a {
		case "--out", "--top", "--thread", "--interval":
			if i+1 >= len(args) {
				return o, fmt.Errorf("%s の値がありません", a)
			}
			v := args[i+1]
			i++
			switch a {
			case "--out":
				o.Out = v
			case "--thread":
				o.Thread = v
			case "--top":
				n, err := strconv.Atoi(v)
				if err != nil || n <= 0 {
					return o, fmt.Errorf("--top は正の数: %q", v)
				}
				o.Top = n
			case "--interval":
				d, err := time.ParseDuration(v)
				if err != nil || d < time.Millisecond {
					return o, fmt.Errorf("--interval は 1ms 以上の時間（例 10ms）: %q", v)
				}
				o.Interval = d
			}
		default:
			return o, fmt.Errorf("知らない引数 %q（流すコマンドは -- の後ろへ）", a)
		}
	}
	if len(o.Command) == 0 {
		return o, fmt.Errorf("流すコマンドがありません（-- の後ろへ）")
	}
	return o, nil
}

// jvmProfileEnv は env の JAVA_TOOL_OPTIONS の後ろへ JFR の旗を足した env。既にある物は残す。
// WhyNot: 旗を先頭へ足さない — 既にある旗（-Xmx など）の後ろに付けても動くが、ユーザーが指した JFR の旗を上書きしてしまう。
func jvmProfileEnv(env []string, outAbs string, interval time.Duration) []string {
	flags := fmt.Sprintf("-XX:StartFlightRecording=filename=%s,settings=profile,jdk.ExecutionSample#period=%dms -XX:FlightRecorderOptions=stackdepth=256 -Xlog:jfr+startup=off",
		filepath.Join(outAbs, "rec-%p.jfr"), interval.Milliseconds())
	out := make([]string, 0, len(env)+2)
	existing, headless := "", ""
	for _, e := range env {
		if v, ok := strings.CutPrefix(e, "JAVA_TOOL_OPTIONS="); ok {
			existing = v
			continue
		}
		if v, ok := strings.CutPrefix(e, "HEADLESS_JAVA_OPTS="); ok {
			headless = v
			continue
		}
		out = append(out, e)
	}
	// WhyNot: JAVA_TOOL_OPTIONS だけに頼らない — mk/game.mk の HEADLESS_RUN（make render ほか）はこれを "-Djava.awt.headless=true" で
	// 置き換えるので、描き出しの JVM には旗が届かない。bin/headless-run が java の旗へ足す HEADLESS_JAVA_OPTS にも同じ物を渡す。
	// 同じ filename を 2 度指しても JFR は 1 つのファイルへ書くので、標本は倍にならない。
	opts := flags
	if existing != "" {
		opts = existing + " " + flags
	}
	if headless != "" {
		flags = headless + " " + flags
	}
	return append(out, "JAVA_TOOL_OPTIONS="+opts, "HEADLESS_JAVA_OPTS="+flags)
}

// withoutJavaToolOptions は env から JAVA_TOOL_OPTIONS を外す。
// WhyNot: jfr print を同じ env で起こさない — jfr 自身の JVM まで記録を始め、rec-<pid>.jfr が増え続ける。
func withoutJavaToolOptions(env []string) []string {
	var out []string
	for _, e := range env {
		if !strings.HasPrefix(e, "JAVA_TOOL_OPTIONS=") {
			out = append(out, e)
		}
	}
	return out
}

// jfrToolPath は java（javacmd.Resolve の決め方）の隣の jfr。
// WhyNot: PATH の jfr を先に引かない — macOS の /usr/bin の java は入口だけで、jfr も無いか別の JDK の物になる。
func jfrToolPath() (string, error) {
	java, err := javacmd.Resolve(engineDirOf(repoRoot()))
	if err != nil {
		return "", err
	}
	if !strings.ContainsRune(java, filepath.Separator) {
		if java, err = exec.LookPath(java); err != nil {
			return "", err
		}
	}
	if resolved, err := filepath.EvalSymlinks(java); err == nil {
		// devbox の bin の java は nix store への symlink で、jfr も同じ bin に並ぶ。先の bin にも並ぶ。
		for _, dir := range []string{filepath.Dir(java), filepath.Dir(resolved)} {
			if p := filepath.Join(dir, "jfr"); fileExists(p) {
				return p, nil
			}
		}
	}
	// macOS の /usr/bin/java は symlink でない入口で、実際に起こす JDK は java_home が決める。隣を見ても jfr は無いので、
	// 同じ java に java.home を聞き、その bin の jfr を使う（記録する JVM と読む jfr の版が揃う）。JVM を 1 本起こすのはこの時だけ。
	if home := javaHomeOf(java); home != "" {
		if p := filepath.Join(home, "bin", "jfr"); fileExists(p) {
			return p, nil
		}
	}
	return "", fmt.Errorf("java（%s）の隣にも java.home の bin にも jfr がありません（JDK でなく JRE では？ JAVA で JDK の java を名指しできる）", java)
}

// javaHomeOf は java -XshowSettings:properties -version の java.home（読めなければ空）。
func javaHomeOf(java string) string {
	b, err := exec.Command(java, "-XshowSettings:properties", "-version").CombinedOutput()
	if err != nil {
		return ""
	}
	return javaHomeFromSettings(string(b))
}

// javaHomeFromSettings は -XshowSettings:properties の出力から java.home の値を抜く。
func javaHomeFromSettings(s string) string {
	for _, line := range strings.Split(s, "\n") {
		if k, v, ok := strings.Cut(strings.TrimSpace(line), "="); ok && strings.TrimSpace(k) == "java.home" {
			return strings.TrimSpace(v)
		}
	}
	return ""
}

var jfrFileName = regexp.MustCompile(`^rec-(\d+)\.jfr$`)

func cmdJvmProfile(out, errOut *strings.Builder, args []string) int {
	o, err := parseJvmProfileArgs(args)
	if err != nil {
		fmt.Fprintf(errOut, "jvm-profile: %v\n%s\n", err, jvmProfileUsage)
		return 2
	}
	outAbs, err := filepath.Abs(o.Out)
	if err != nil || strings.ContainsAny(outAbs, " \t\"'") {
		fmt.Fprintf(errOut, "jvm-profile: --out の絶対パスに空白や引用符は使えません（JAVA_TOOL_OPTIONS が空白で切れる）: %s\n", outAbs)
		return 2
	}
	jfr, err := jfrToolPath()
	if err != nil {
		fmt.Fprintf(errOut, "jvm-profile: %v\n", err)
		return 2
	}
	if old, _ := filepath.Glob(filepath.Join(outAbs, "rec-*.jfr")); len(old) > 0 {
		for _, f := range old {
			os.Remove(f)
		}
	}
	if err := os.MkdirAll(outAbs, 0o755); err != nil {
		fmt.Fprintf(errOut, "jvm-profile: %v\n", err)
		return 1
	}
	cmd := exec.Command(o.Command[0], o.Command[1:]...)
	cmd.Env = jvmProfileEnv(os.Environ(), outAbs, o.Interval)
	cmd.Stdin, cmd.Stdout, cmd.Stderr = os.Stdin, os.Stdout, os.Stderr
	runErr := cmd.Run()
	exit := 0
	if runErr != nil {
		if ee, ok := runErr.(*exec.ExitError); ok {
			exit = ee.ExitCode()
		} else {
			fmt.Fprintf(errOut, "jvm-profile: %v\n", runErr)
			return 2
		}
	}
	recs, _ := filepath.Glob(filepath.Join(outAbs, "rec-*.jfr"))
	var samples []jvmprofile.Sample
	var allocs []jvmprofile.Alloc
	var gc jvmprofile.GCStats
	infos := map[int]jvmprofile.JVMInfo{}
	for _, rec := range recs {
		m := jfrFileName.FindStringSubmatch(filepath.Base(rec))
		if m == nil {
			continue
		}
		pid, _ := strconv.Atoi(m[1])
		got, err := printJfr(jfr, rec, pid, o.Alloc)
		if err != nil {
			fmt.Fprintf(errOut, "jvm-profile: %s: %v\n", rec, err)
			continue
		}
		samples = append(samples, got.Samples...)
		allocs = append(allocs, got.Allocs...)
		gc.Count += got.GC.Count
		gc.Pauses += got.GC.Pauses
		if got.Info != nil {
			infos[pid] = *got.Info
		}
	}
	if len(samples) == 0 {
		fmt.Fprintf(errOut, "jvm-profile: 標本が 0 個です（JFR の記録 %d 個。コマンドが java を起こさなかった・JAVA_TOOL_OPTIONS を上書きした・すぐ終わった可能性）\n", len(recs))
		if exit == 0 {
			exit = 1
		}
		return exit
	}
	rep := jvmprofile.Build(samples, infos, o.Thread, o.Top, jvmprofile.MinSamples)
	rep.Interval = o.Interval.String()
	if o.Alloc {
		rep.Alloc = jvmprofile.BuildAlloc(allocs, gc, o.Thread, o.Top)
	}
	if rep.Samples == 0 {
		fmt.Fprintf(errOut, "jvm-profile: スレッド %q の標本が 0 個です\n", o.Thread)
	}
	summary, err := json.MarshalIndent(rep, "", " ")
	if err == nil {
		err = writeFileMkdir(filepath.Join(outAbs, "summary.json"), append(summary, '\n'))
	}
	if err == nil {
		err = writeFileMkdir(filepath.Join(outAbs, "collapsed.txt"), []byte(jvmprofile.Collapsed(samples, o.Thread)))
	}
	if err == nil && o.Alloc {
		err = writeFileMkdir(filepath.Join(outAbs, "collapsed-alloc.txt"), []byte(jvmprofile.CollapsedAlloc(allocs, o.Thread)))
	}
	if err != nil {
		fmt.Fprintf(errOut, "jvm-profile: %v\n", err)
		return 1
	}
	out.WriteString(jvmprofile.Text(rep))
	fmt.Fprintf(out, "\n書いた物: %s/{collapsed.txt, summary.json, rec-<pid>.jfr}\n", o.Out)
	if exit != 0 {
		fmt.Fprintf(errOut, "jvm-profile: コマンドは終了コード %d で終わりました\n", exit)
	}
	return exit
}

// printJfr は jfr print --json で JFR の標本と JVM の情報を読む（標準出力を流しながら読む）。
func printJfr(jfr, rec string, pid int, alloc bool) (jvmprofile.Recording, error) {
	events := "jdk.ExecutionSample,jdk.JVMInformation"
	if alloc {
		events += ",jdk.ObjectAllocationSample,jdk.GarbageCollection"
	}
	cmd := exec.Command(jfr, "print", "--json", "--stack-depth", "256", "--events", events, rec)
	cmd.Env = withoutJavaToolOptions(os.Environ())
	pipe, err := cmd.StdoutPipe()
	if err != nil {
		return jvmprofile.Recording{}, err
	}
	if err := cmd.Start(); err != nil {
		return jvmprofile.Recording{}, err
	}
	got, readErr := jvmprofile.Read(pipe, pid)
	// 読み終えてから待つ（読み残しがあると jfr が書き込みで止まる）。
	if readErr != nil {
		_ = cmd.Process.Kill()
	}
	waitErr := cmd.Wait()
	if readErr != nil {
		return got, readErr
	}
	return got, waitErr
}
