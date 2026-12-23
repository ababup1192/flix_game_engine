package videoclip

import (
	"archive/zip"
	"bytes"
	"errors"
	"os"
	"path/filepath"
	"strings"
	"testing"
)

func write(t *testing.T, path, text string) {
	t.Helper()
	if err := os.MkdirAll(filepath.Dir(path), 0o755); err != nil {
		t.Fatal(err)
	}
	if err := os.WriteFile(path, []byte(text), 0o644); err != nil {
		t.Fatal(err)
	}
}

// fixture はゲームの根と engine の根を作る。
func fixture(t *testing.T) (root, engine string) {
	t.Helper()
	root, engine = t.TempDir(), t.TempDir()
	write(t, filepath.Join(root, "project.json"), "{}")
	write(t, filepath.Join(root, "e2e", "a.flow"), "wait 1\n")
	write(t, filepath.Join(root, "src", "dev", "render", "FlowVideo.flix"), "mod FlowVideo {\n    pub def play(): Unit \\ IO = ()\n}\n")
	write(t, filepath.Join(engine, "engine_full", "src", "full", "VideoOut.flix"), "// FLOW_CLIP=<mp4>\n")
	return root, engine
}

type fake struct {
	calls  []Cmd
	stdout string
	code   int
	mp4    string // 撮れたとして書く mp4（空なら書かない）
	err    error
}

func (f *fake) deps(root, engine string, out, errOut *bytes.Buffer) Deps {
	return Deps{Root: root, Engine: engine, Out: out, Err: errOut,
		Resolve: func(string, string) (string, error) { return "/x/ffmpeg", nil },
		Run: func(c Cmd) (int, error) {
			f.calls = append(f.calls, c)
			_, _ = c.Stdout.Write([]byte(f.stdout))
			if f.mp4 != "" {
				_ = os.MkdirAll(filepath.Dir(f.mp4), 0o755)
				_ = os.WriteFile(f.mp4, []byte("mp4"), 0o644)
			}
			return f.code, f.err
		}}
}

func envOf(c Cmd, key string) string {
	for _, e := range c.Env {
		if strings.HasPrefix(e, key+"=") {
			return strings.TrimPrefix(e, key+"=")
		}
	}
	return ""
}

func ok(root string) *fake {
	return &fake{stdout: "[video] clip → x\n[video] 2 区間・90 コマ（30 fps・3.0 秒）→ x\n", mp4: filepath.Join(root, "debug", "video", "a.mp4")}
}

func TestRunPassesTheClipEnvironment(t *testing.T) {
	root, engine := fixture(t)
	f := ok(root)
	var out, errOut bytes.Buffer
	if code := Run(Options{Flow: "e2e/a.flow", FPS: 30}, f.deps(root, engine, &out, &errOut)); code != 0 {
		t.Fatalf("code %d: %s", code, errOut.String())
	}
	if got := envOf(f.calls[0], "FLOW_CLIP"); got != filepath.Join(root, "debug", "video", "a.mp4") {
		t.Fatalf("FLOW_CLIP = %q", got)
	}
}

func TestRunWorkFolderIsUnderClip(t *testing.T) {
	root, engine := fixture(t)
	f := ok(root)
	var out, errOut bytes.Buffer
	Run(Options{Flow: "e2e/a.flow", FPS: 30}, f.deps(root, engine, &out, &errOut))
	if got := envOf(f.calls[0], "FLOW_OUT"); got != filepath.Join(root, "debug", "video", "clip", "a") {
		t.Fatalf("FLOW_OUT = %q", got)
	}
}

func TestRunPassesFpsAndFfmpeg(t *testing.T) {
	root, engine := fixture(t)
	f := ok(root)
	var out, errOut bytes.Buffer
	Run(Options{Flow: "e2e/a.flow", FPS: 60}, f.deps(root, engine, &out, &errOut))
	if got := envOf(f.calls[0], "FLOW_FPS") + " " + envOf(f.calls[0], "FFMPEG"); got != "60 /x/ffmpeg" {
		t.Fatalf("got %q", got)
	}
}

func TestRunWithoutCpuLeavesTheGpuAlone(t *testing.T) {
	root, engine := fixture(t)
	f := ok(root)
	var out, errOut bytes.Buffer
	Run(Options{Flow: "e2e/a.flow", FPS: 30}, f.deps(root, engine, &out, &errOut))
	if got := envOf(f.calls[0], "FGE_GPU"); got != "" {
		t.Fatalf("FGE_GPU = %q", got)
	}
}

func TestRunCpuTurnsTheGpuOff(t *testing.T) {
	root, engine := fixture(t)
	f := ok(root)
	var out, errOut bytes.Buffer
	Run(Options{Flow: "e2e/a.flow", FPS: 30, CPU: true}, f.deps(root, engine, &out, &errOut))
	if got := envOf(f.calls[0], "FGE_GPU"); got != "off" {
		t.Fatalf("FGE_GPU = %q", got)
	}
}

func TestRunOutFlagMovesTheMp4(t *testing.T) {
	root, engine := fixture(t)
	f := ok(root)
	dest := filepath.Join(t.TempDir(), "b.mp4")
	f.mp4 = dest
	var out, errOut bytes.Buffer
	code := Run(Options{Flow: "e2e/a.flow", FPS: 30, Out: dest}, f.deps(root, engine, &out, &errOut))
	if code != 0 || envOf(f.calls[0], "FLOW_CLIP") != dest {
		t.Fatalf("code %d clip %q", code, envOf(f.calls[0], "FLOW_CLIP"))
	}
}

func TestRunWithoutFfmpegStopsBeforeJava(t *testing.T) {
	root, engine := fixture(t)
	f := ok(root)
	var out, errOut bytes.Buffer
	d := f.deps(root, engine, &out, &errOut)
	d.Resolve = func(string, string) (string, error) { return "", errors.New("ffmpeg が要る") }
	if code := Run(Options{Flow: "e2e/a.flow", FPS: 30, CPU: true}, d); code != 2 || len(f.calls) != 0 {
		t.Fatalf("code %d calls %d", code, len(f.calls))
	}
}

func TestRunWithoutFlowVideoGuidesToTheTemplate(t *testing.T) {
	root, engine := fixture(t)
	_ = os.Remove(filepath.Join(root, "src", "dev", "render", "FlowVideo.flix"))
	f := ok(root)
	var out, errOut bytes.Buffer
	code := Run(Options{Flow: "e2e/a.flow", FPS: 30}, f.deps(root, engine, &out, &errOut))
	if code != 2 || len(f.calls) != 0 || !strings.Contains(errOut.String(), "FlowVideo.flix を写す") {
		t.Fatalf("code %d calls %d msg %q", code, len(f.calls), errOut.String())
	}
}

func TestRunWithoutTheFlowFileStops(t *testing.T) {
	root, engine := fixture(t)
	f := ok(root)
	var out, errOut bytes.Buffer
	if code := Run(Options{Flow: "e2e/none.flow", FPS: 30}, f.deps(root, engine, &out, &errOut)); code != 2 || len(f.calls) != 0 {
		t.Fatalf("code %d calls %d", code, len(f.calls))
	}
}

func TestRunOutsideAGameStops(t *testing.T) {
	root, engine := fixture(t)
	_ = os.Remove(filepath.Join(root, "project.json"))
	f := ok(root)
	var out, errOut bytes.Buffer
	if code := Run(Options{Flow: "e2e/a.flow", FPS: 30}, f.deps(root, engine, &out, &errOut)); code != 2 || len(f.calls) != 0 {
		t.Fatalf("code %d calls %d", code, len(f.calls))
	}
}

func TestRunWithAnOldEngineStopsBeforeJava(t *testing.T) {
	root, engine := fixture(t)
	write(t, filepath.Join(engine, "engine_full", "src", "full", "VideoOut.flix"), "// tape だけ\n")
	f := ok(root)
	var out, errOut bytes.Buffer
	if code := Run(Options{Flow: "e2e/a.flow", FPS: 30}, f.deps(root, engine, &out, &errOut)); code != 2 || len(f.calls) != 0 {
		t.Fatalf("code %d calls %d", code, len(f.calls))
	}
}

func TestEngineSupportsClipReadsTheDeliveredBundle(t *testing.T) {
	engine := t.TempDir()
	var buf bytes.Buffer
	zw := zip.NewWriter(&buf)
	w, _ := zw.Create("src/full/VideoOut.flix")
	_, _ = w.Write([]byte("FLOW_CLIP"))
	_ = zw.Close()
	write(t, filepath.Join(engine, "engine_full", "artifact", "package.fpkg"), buf.String())
	if ok, why := EngineSupportsClip(engine); !ok {
		t.Fatal(why)
	}
}

func TestRunWithoutTheClipLineIsUnsupported(t *testing.T) {
	root, engine := fixture(t)
	f := &fake{stdout: "rendered: x\n"}
	var out, errOut bytes.Buffer
	code := Run(Options{Flow: "e2e/a.flow", FPS: 30}, f.deps(root, engine, &out, &errOut))
	if code != 2 || !strings.Contains(errOut.String(), "対応していない") {
		t.Fatalf("code %d msg %q", code, errOut.String())
	}
}

func TestRunFlowFailureIsExitOneWithoutMp4(t *testing.T) {
	root, engine := fixture(t)
	f := &fake{stdout: "[video] clip → x\nFAIL e2e/a.flow:3: expect\n", code: 1}
	var out, errOut bytes.Buffer
	if code := Run(Options{Flow: "e2e/a.flow", FPS: 30}, f.deps(root, engine, &out, &errOut)); code != 1 {
		t.Fatalf("code %d", code)
	}
}

func TestRunSuccessRemovesTheWorkFolder(t *testing.T) {
	root, engine := fixture(t)
	work := filepath.Join(root, "debug", "video", "clip", "a")
	f := ok(root)
	var out, errOut bytes.Buffer
	d := f.deps(root, engine, &out, &errOut)
	inner := d.Run
	d.Run = func(c Cmd) (int, error) { write(t, filepath.Join(work, "audio.f64"), "x"); return inner(c) }
	Run(Options{Flow: "e2e/a.flow", FPS: 30}, d)
	if _, err := os.Stat(work); err == nil {
		t.Fatal("work folder should be removed")
	}
}

func TestRunKeepLeavesTheWorkFolder(t *testing.T) {
	root, engine := fixture(t)
	work := filepath.Join(root, "debug", "video", "clip", "a")
	f := ok(root)
	var out, errOut bytes.Buffer
	d := f.deps(root, engine, &out, &errOut)
	inner := d.Run
	d.Run = func(c Cmd) (int, error) { write(t, filepath.Join(work, "audio.f64"), "x"); return inner(c) }
	Run(Options{Flow: "e2e/a.flow", FPS: 30, Keep: true}, d)
	if _, err := os.Stat(work); err != nil {
		t.Fatal("work folder should stay with --keep")
	}
}

func TestRunCopiesTheSummaryLine(t *testing.T) {
	root, engine := fixture(t)
	f := ok(root)
	var out, errOut bytes.Buffer
	Run(Options{Flow: "e2e/a.flow", FPS: 30}, f.deps(root, engine, &out, &errOut))
	if !strings.Contains(out.String(), "video: debug/video/a.mp4  2 区間・90 コマ（30 fps・3.0 秒）") {
		t.Fatalf("out %q", out.String())
	}
}

func TestParseReadsTheFlags(t *testing.T) {
	o, err := Parse([]string{"e2e/a.flow", "--fps", "60", "--out", "/tmp/a.mp4", "--cpu", "--keep"})
	if err != nil || o != (Options{Flow: "e2e/a.flow", Out: "/tmp/a.mp4", FPS: 60, CPU: true, Keep: true}) {
		t.Fatalf("%+v %v", o, err)
	}
}

func TestParseRejectsAViewFlag(t *testing.T) {
	if _, err := Parse([]string{"e2e/a.flow", "--view", "phone"}); err == nil {
		t.Fatal("--view is not supported yet")
	}
}

func TestParseNeedsAFlow(t *testing.T) {
	if _, err := Parse(nil); err == nil {
		t.Fatal("a flow is required")
	}
}

func TestVideoResolutionSetsRasterScale(t *testing.T) {
	root, engine := fixture(t)
	write(t, filepath.Join(root, "project.json"), `{"designWidth":480,"designHeight":300}`)
	f := ok(root)
	o, err := Parse([]string{"e2e/a.flow", "--resolution", "1920x1200", "--fps", "60"})
	if err != nil {
		t.Fatal(err)
	}
	var out, errOut bytes.Buffer
	if code := Run(o, f.deps(root, engine, &out, &errOut)); code != 0 {
		t.Fatal(errOut.String())
	}
	if got := envOf(f.calls[0], "FGE_CAPTURE_SCALE"); got != "4" {
		t.Fatalf("scale = %q", got)
	}
}

func TestVideoResolutionRejectsOddDimensions(t *testing.T) {
	for _, s := range []string{"641x480", "640x481"} {
		if _, err := Parse([]string{"e2e/a.flow", "--resolution", s}); err == nil {
			t.Errorf("accepted %s", s)
		}
	}
}

func TestVideoResolutionRejectsInvalidScaleBeforeLaunch(t *testing.T) {
	root, engine := fixture(t)
	write(t, filepath.Join(root, "project.json"), `{"designWidth":480,"designHeight":300}`)
	f := ok(root)
	o, err := Parse([]string{"e2e/a.flow", "--resolution", "1920x1080"})
	if err != nil {
		t.Fatal(err)
	}
	var out, errOut bytes.Buffer
	if code := Run(o, f.deps(root, engine, &out, &errOut)); code != 2 || len(f.calls) != 0 {
		t.Fatalf("code %d, calls %d", code, len(f.calls))
	}
}

func TestCaptureLimits(t *testing.T) {
	for _, args := range [][]string{{"--duration", "NaN"}, {"--duration", "+Inf"}, {"--duration", "0.001"}, {"--duration", "1e20"}, {"--quality", "abc"}} {
		if _, err := Parse(append([]string{"a.flow"}, args...)); err == nil {
			t.Errorf("accepted %v", args)
		}
	}
}

func TestCaptureOptionsReachEngine(t *testing.T) {
	root, engine := fixture(t)
	f := ok(root)
	o, err := Parse([]string{"e2e/a.flow", "--duration", "0.29", "--quality", "high", "--fps", "100"})
	if err != nil {
		t.Fatal(err)
	}
	var out, errOut bytes.Buffer
	if Run(o, f.deps(root, engine, &out, &errOut)) != 0 {
		t.Fatal(errOut.String())
	}
	if got := envOf(f.calls[0], "FLOW_MAX_FRAMES") + "/" + envOf(f.calls[0], "FLOW_QUALITY"); got != "29/high" {
		t.Fatal(got)
	}
}

// narrowOf は jar の状態が status の時に、撮る子プロセスへ渡した FGE_HEADLESS_NARROW。
func narrowOf(t *testing.T, status string, hasJar bool) string {
	t.Helper()
	root, engine := fixture(t)
	if hasJar {
		write(t, filepath.Join(root, "build", "headless", "headless.jar"), "jar")
	}
	f := ok(root)
	var out, errOut bytes.Buffer
	d := f.deps(root, engine, &out, &errOut)
	shoot := d.Run
	d.Run = func(c Cmd) (int, error) {
		if c.Args[0] == "--status" {
			_, _ = c.Stdout.Write([]byte(status + "\n"))
			return 0, nil
		}
		return shoot(c)
	}
	if code := Run(Options{Flow: "e2e/a.flow", FPS: 30}, d); code != 0 {
		t.Fatalf("code %d: %s", code, errOut.String())
	}
	return envOf(f.calls[0], narrowEnv)
}

func TestStaleJarBuildsOnlyTheVideoEntry(t *testing.T) {
	if got := narrowOf(t, "stale", true); got != "FlowVideo" {
		t.Fatalf("%s = %q", narrowEnv, got)
	}
}

func TestFreshJarIsReused(t *testing.T) {
	if got := narrowOf(t, "fresh", true); got != "" {
		t.Fatalf("%s = %q", narrowEnv, got)
	}
}

func TestMissingJarBuildsTheSharedOne(t *testing.T) {
	if got := narrowOf(t, "stale", false); got != "" {
		t.Fatalf("%s = %q", narrowEnv, got)
	}
}

func TestUserChoiceOfNarrowJarIsKept(t *testing.T) {
	t.Setenv(narrowEnv, "off")
	if got := narrowOf(t, "stale", true); got != "" {
		t.Fatalf("%s = %q", narrowEnv, got)
	}
}
