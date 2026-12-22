package timelinevideo

import (
	"context"
	"errors"
	"fmt"
	"os"
	"os/exec"
	"path/filepath"
	"reflect"
	"strings"
	"testing"
	"time"
)

func TestSegmentsKeepTheSameCutsForAnyRange(t *testing.T) {
	want := []Range{{100, 144}, {144, 288}, {288, 300}}
	if got := Segments(100, 300, 24); !reflect.DeepEqual(got, want) {
		t.Fatalf("got %v", got)
	}
}

func TestParse(t *testing.T) {
	o, err := Parse([]string{"pv", "--from", "3", "--duration=4", "--quality", "draft", "MODE=night"})
	if err != nil {
		t.Fatal(err)
	}
	if o.Name != "pv" || o.From != 3 || o.To != 7 || o.Quality != "draft" || o.Vars["MODE"] != "night" {
		t.Fatalf("got %+v", o)
	}
}

func TestParseRejects(t *testing.T) {
	for _, args := range [][]string{{}, {"a", "b"}, {"a", "--to", "2", "--duration", "1"}, {"a", "--from", "5", "--to", "3"}, {"a", "--jobs", "4"},
		{"a", "--cpu"}, {"a", "--audio", "x.wav", "--no-audio"}, {"a", "--from", "NaN"}, {"a", "--fps"}, {"a", "--nope"}} {
		if _, err := Parse(args); err == nil {
			t.Errorf("%v を受けた", args)
		}
	}
}

func TestPositionalSkipsFlagValues(t *testing.T) {
	if got := Positional([]string{"--out", "x.mp4", "--cpu", "e2e/a.flow"}); got != "e2e/a.flow" {
		t.Fatalf("got %q", got)
	}
}

func TestDraftDropsSizeAndSamplesUnlessAsked(t *testing.T) {
	d := Decl{FPS: 24, Samples: 4, Size: "1920x1080", Quality: "high"}
	got, err := Options{Quality: "draft"}.merge(d)
	if err != nil || got.Samples != 1 || got.Size != "" {
		t.Fatalf("got %+v %v", got, err)
	}
	got, err = Options{Quality: "draft", Samples: 2}.merge(d)
	if err != nil || got.Samples != 2 {
		t.Fatalf("got %+v %v", got, err)
	}
}

func TestOddDesignBecomesEven(t *testing.T) {
	p := Project{DesignWidth: 540, DesignHeight: 1169}
	if w, h := p.evenSize(1); w != 540 || h != 1170 {
		t.Fatalf("%dx%d", w, h)
	}
	if w, h := p.evenSize(2); w != 1080 || h != 2338 {
		t.Fatalf("%dx%d", w, h)
	}
}

func write(t *testing.T, root, name, body string) {
	t.Helper()
	p := filepath.Join(root, filepath.FromSlash(name))
	if err := os.MkdirAll(filepath.Dir(p), 0o755); err != nil {
		t.Fatal(err)
	}
	if err := os.WriteFile(p, []byte(body), 0o755); err != nil {
		t.Fatal(err)
	}
}

const projectJSON = `{"title":"t","designWidth":96,"designHeight":54,"sounds":[],"videos":{"pv":{"entry":"Pv.play","fps":2,"audio":"assets/a.wav","inputs":["data/*.json"]}}}`

func game(t *testing.T) string {
	root := t.TempDir()
	write(t, root, "project.json", projectJSON)
	write(t, root, "assets/a.png", "png")
	write(t, root, "assets/a.wav", "wav")
	write(t, root, "data/d.json", "{}")
	write(t, root, "build/headless/jar.manifest", "m1\n")
	write(t, root, "src/Pv.flix", "mod Pv {\n    pub def play(): Unit \\ IO = ()\n}\n")
	return root
}

func keyOf(t *testing.T, root string, change func(*keyInput)) string {
	t.Helper()
	p, err := LoadProject(root)
	if err != nil {
		t.Fatal(err)
	}
	in := keyInput{Root: root, Project: p, Decl: p.Videos["pv"], Width: 96, Height: 54, JarManifest: "m1", FFmpegVersion: "v"}
	if change != nil {
		change(&in)
	}
	k, err := in.key()
	if err != nil {
		t.Fatal(err)
	}
	return k
}

func TestKeyFollowsWhatChangesThePicture(t *testing.T) {
	root := game(t)
	base := keyOf(t, root, nil)
	same := func(what string) {
		t.Helper()
		if keyOf(t, root, nil) != base {
			t.Errorf("%s で撮り直しになる", what)
		}
	}
	write(t, root, "assets/a.wav", "other sound")
	same("音のファイル")
	write(t, root, "project.json", strings.Replace(projectJSON, `"sounds":[]`, `"sounds":[1],"tasks":{}`, 1))
	same("sounds と tasks")
	for what, change := range map[string]func(*keyInput){
		"jar":       func(in *keyInput) { in.JarManifest = "m2" },
		"ffmpeg":    func(in *keyInput) { in.FFmpegVersion = "v2" },
		"画質":        func(in *keyInput) { in.Decl.Quality = "high" },
		"重ね枚数":      func(in *keyInput) { in.Decl.Samples = 2 },
		"K=V":       func(in *keyInput) { in.Vars = map[string]string{"MODE": "night"} },
		"FLIX_GE_*": func(in *keyInput) { in.Environ = []string{"FLIX_GE_X=1"} },
	} {
		if keyOf(t, root, change) == base {
			t.Errorf("%s が変わっても撮り直さない", what)
		}
	}
	write(t, root, "assets/a.png", "other")
	if keyOf(t, root, nil) == base {
		t.Error("絵が変わっても撮り直さない")
	}
	write(t, root, "assets/a.png", "png")
	write(t, root, "data/d.json", "{1}")
	if keyOf(t, root, nil) == base {
		t.Error("inputs が変わっても撮り直さない")
	}
}

func TestCheckEntry(t *testing.T) {
	root := game(t)
	write(t, root, "src/Two.flix", "mod Two {\n    pub def play(): Unit \\ IO = ()\n}\nmod Other {}\n")
	if err := CheckEntry(root, "Pv.play"); err != nil {
		t.Fatal(err)
	}
	for _, e := range []string{"Pv.plai", "Two.play", "play"} {
		if CheckEntry(root, e) == nil {
			t.Errorf("%s を受けた", e)
		}
	}
}

func TestWorkerEnvDropsResident(t *testing.T) {
	got := strings.Join(WorkerEnv([]string{"HEADLESS_RESIDENT=1", "A=1"}, map[string]string{"B": "2"}), " ")
	if strings.Contains(got, "RESIDENT") || !strings.Contains(got, "A=1") || !strings.Contains(got, "B=2") {
		t.Fatal(got)
	}
}

// TestMain は、このテストの実行ファイル自身を偽の JVM・偽の ffmpeg として起こせるようにする（sh の無い Windows でも同じテストが流れる）。
func TestMain(m *testing.M) {
	switch os.Getenv("TIMELINE_FAKE") {
	case "":
		os.Exit(m.Run())
	default:
		fakeWorker(os.Getenv("TIMELINE_FAKE"))
	}
}

func fakeWorker(mode string) {
	if len(os.Args) > 1 && strings.HasPrefix(os.Args[1], "-") {
		if os.Args[1] == "-version" {
			fmt.Println("ffmpeg fake")
			return
		}
		_ = os.WriteFile(os.Args[len(os.Args)-1], []byte(strings.Join(os.Args[1:], " ")), 0o644)
		return
	}
	fmt.Println("[backend] ほかの行")
	if mode == "nogpu" {
		fmt.Println("[timeline] unavailable GPU（WebGPU）で描けない: アダプターが無い")
		os.Exit(1)
	}
	f, _ := os.OpenFile("starts.txt", os.O_APPEND|os.O_CREATE|os.O_WRONLY, 0o644)
	fmt.Fprintln(f, "start")
	f.Close()
	fmt.Print("[timeline] ready\t20.0\t96\t54\tfake gpu\r\n")
	if mode == "newjar" {
		_ = os.WriteFile("build/headless/jar.manifest", []byte("m2\n"), 0o644)
	}
	var line string
	for {
		var b [1]byte
		n, err := os.Stdin.Read(b[:])
		if err != nil || n == 0 {
			os.Exit(3)
		}
		if b[0] != '\n' {
			line += string(b[:])
			continue
		}
		a := strings.Split(line, "\t")
		line = ""
		if a[0] == "quit" {
			return
		}
		part := a[len(a)-1]
		_ = os.WriteFile(part, []byte(a[0]), 0o644)
		frames := 1
		if a[0] == "segment" {
			var from, to int
			fmt.Sscan(a[2], &from)
			fmt.Sscan(a[3], &to)
			frames = to - from
			switch {
			case mode == "die" && from > 0:
				os.Exit(9)
			case mode == "fail" && from > 0:
				fmt.Printf("[timeline] failed\t%s\t描く途中で例外\n", a[1])
				continue
			case mode == "short" && from > 0:
				frames--
			case mode == "hang":
				time.Sleep(time.Hour)
			}
		}
		fmt.Printf("[timeline] done\t%s\t%d\n", a[1], frames)
	}
}

func deps(t *testing.T, root, mode string) (Deps, *strings.Builder) {
	self, err := os.Executable()
	if err != nil {
		t.Fatal(err)
	}
	var log strings.Builder
	zero := func() int { return 0 }
	return Deps{Root: root, Out: &log, Err: &log, Prebuild: zero, BuildJar: zero, FFmpeg: func() (string, error) { return self, nil },
		Worker: func(string, map[string]string) (*exec.Cmd, error) {
			cmd := exec.Command(self)
			cmd.Dir = root
			cmd.Env = append(os.Environ(), "TIMELINE_FAKE="+mode)
			return cmd, nil
		}}, &log
}

func shootPv(t *testing.T, root, mode string, args ...string) (int, string) {
	t.Helper()
	t.Setenv("TIMELINE_FAKE", "ffmpeg")
	o, err := Parse(append([]string{"pv"}, args...))
	if err != nil {
		t.Fatal(err)
	}
	d, log := deps(t, root, mode)
	return Run(context.Background(), o, d), log.String()
}

func segmentsOf(t *testing.T, root string) []string {
	t.Helper()
	all, _ := filepath.Glob(filepath.Join(root, "build", "video", "pv", "*", "*.mp4"))
	return all
}

func starts(root string) int {
	b, _ := os.ReadFile(filepath.Join(root, "starts.txt"))
	return strings.Count(string(b), "start")
}

func TestRunShootsThenReusesWithoutStartingTheJVM(t *testing.T) {
	root := game(t)
	if code, log := shootPv(t, root, "ok"); code != 0 {
		t.Fatal(log)
	}
	if n := len(segmentsOf(t, root)); n != 4 {
		t.Fatalf("区間 %d", n)
	}
	before := starts(root)
	write(t, root, "assets/a.wav", "other sound")
	code, log := shootPv(t, root, "ok")
	if code != 0 || starts(root) != before {
		t.Fatalf("code %d・JVM %d → %d\n%s", code, before, starts(root), log)
	}
	joined, _ := os.ReadFile(filepath.Join(root, "debug", "video", "pv.mp4"))
	if !strings.Contains(string(joined), "-c:v copy") || !strings.Contains(string(joined), "a.wav") {
		t.Fatalf("つなぎの引数: %s", joined)
	}
}

func TestFailedSegmentIsNotKeptAndIsShotAgain(t *testing.T) {
	for _, mode := range []string{"fail", "die", "short"} {
		t.Run(mode, func(t *testing.T) {
			root := game(t)
			code, log := shootPv(t, root, mode, "--jobs", "1")
			if code != 1 {
				t.Fatalf("code %d\n%s", code, log)
			}
			if n := len(segmentsOf(t, root)); n != 1 {
				t.Fatalf("残った区間 %d", n)
			}
			if _, err := os.Stat(filepath.Join(root, "debug", "video", "pv.mp4")); err == nil {
				t.Fatal("欠けた映像を書いた")
			}
			code, log = shootPv(t, root, "ok")
			if code != 0 || !strings.Contains(log, "描いた区間 3・使い回し 1") {
				t.Fatalf("続きから撮れない: %d\n%s", code, log)
			}
		})
	}
}

func TestNoGPUStops(t *testing.T) {
	code, log := shootPv(t, game(t), "nogpu")
	if code != 1 || !strings.Contains(log, "アダプターが無い") {
		t.Fatalf("code %d\n%s", code, log)
	}
}

func TestJarReplacedWhileShootingStops(t *testing.T) {
	root := game(t)
	code, log := shootPv(t, root, "newjar")
	if code != 1 || !strings.Contains(log, "src が変わり") || len(segmentsOf(t, root)) != 0 {
		t.Fatalf("code %d\n%s", code, log)
	}
}

func TestInterruptStopsWorkers(t *testing.T) {
	root := game(t)
	t.Setenv("TIMELINE_FAKE", "ffmpeg")
	o, _ := Parse([]string{"pv"})
	d, log := deps(t, root, "hang")
	ctx, cancel := context.WithCancel(context.Background())
	done := make(chan int)
	go func() { done <- Run(ctx, o, d) }()
	time.Sleep(300 * time.Millisecond)
	cancel()
	select {
	case code := <-done:
		if code != 1 || !strings.Contains(log.String(), "続きから撮る") {
			t.Fatalf("code %d\n%s", code, log)
		}
	case <-time.After(20 * time.Second):
		t.Fatal("止まらない")
	}
}

func TestStills(t *testing.T) {
	root := game(t)
	d, log := deps(t, root, "ok")
	names, err := Stills(context.Background(), "pv", []float64{4.5, 0}, "", nil, d)
	if err != nil {
		t.Fatal(err, log)
	}
	if !reflect.DeepEqual(names, []string{"at/pv_04500", "at/pv_00000"}) {
		t.Fatal(names)
	}
	if _, err := os.Stat(filepath.Join(root, "debug", "at", "pv_04500.png")); err != nil {
		t.Fatal(err)
	}
	if _, err := Stills(context.Background(), "pv", []float64{21}, "", nil, d); err == nil {
		t.Fatal("長さを超える時刻を受けた")
	}
}

func TestPruneKeepsNewestAndForeignFolders(t *testing.T) {
	base := t.TempDir()
	for i := range 6 {
		dir := filepath.Join(base, fmt.Sprintf("%032x", i))
		if err := os.Mkdir(dir, 0o755); err != nil {
			t.Fatal(err)
		}
		at := time.Now().Add(time.Duration(i) * time.Hour)
		if err := os.Chtimes(dir, at, at); err != nil {
			t.Fatal(err)
		}
	}
	if err := os.Mkdir(filepath.Join(base, "mine"), 0o755); err != nil {
		t.Fatal(err)
	}
	pruneOld(base, fmt.Sprintf("%032x", 0))
	left, _ := os.ReadDir(base)
	if len(left) != 4 {
		t.Fatalf("残り %d", len(left))
	}
	if _, err := os.Stat(filepath.Join(base, "mine")); errors.Is(err, os.ErrNotExist) {
		t.Fatal("鍵の形でないフォルダを消した")
	}
}
