package taperun

import (
	"context"
	"io"
	"os"
	"os/exec"
	"path/filepath"
	"reflect"
	"slices"
	"strings"
	"sync"
	"testing"
	"time"
)

// 録画・書き出し・ffmpeg の代わりは、このテストの実行ファイル自身。
func TestHelper(t *testing.T) {
	kind := os.Getenv("TAPERUN_HELPER")
	args := os.Args
	if i := slices.Index(args, "--"); i >= 0 {
		args = args[i+1:]
	}
	switch kind {
	case "":
		t.Skip("ほかのテストからだけ起こす")
	case "play":
		flow, dir := os.Getenv("FLOW"), os.Getenv("FLOW_OUT")
		if strings.Contains(flow, "slow") {
			time.Sleep(30 * time.Second)
		}
		_ = os.MkdirAll(dir, 0o755)
		_ = os.WriteFile(filepath.Join(dir, "fps.txt"), []byte("30\n"), 0o644)
		_ = os.WriteFile(filepath.Join(dir, "frames.mkv"), nil, 0o644)
		if !strings.Contains(flow, "broken") {
			_ = os.WriteFile(filepath.Join(dir, "tape.json"), []byte(os.Getenv("FLOW_VIEW")+os.Getenv("EXTRA")), 0o644)
		}
		if strings.Contains(flow, "halt") {
			os.Exit(1)
		}
	case "export-ok":
		os.Stdout.WriteString("export-web: できた\n")
	case "export-bad":
		os.Stdout.WriteString("書き出しの理由\n")
		os.Exit(1)
	}
	os.Exit(0)
}

type bench struct {
	Deps
	root, web string
	out       *safeBuffer
	export    string
	pages     [][]string
}

type safeBuffer struct {
	mu sync.Mutex
	b  strings.Builder
}

func (s *safeBuffer) Write(p []byte) (int, error) {
	s.mu.Lock()
	defer s.mu.Unlock()
	return s.b.Write(p)
}

func (s *safeBuffer) String() string { s.mu.Lock(); defer s.mu.Unlock(); return s.b.String() }

func newBench(t *testing.T) *bench {
	t.Helper()
	b := &bench{root: t.TempDir(), web: t.TempDir(), out: &safeBuffer{}, export: "export-ok"}
	write := func(p, s string) {
		if err := os.WriteFile(filepath.Join(b.root, p), []byte(s), 0o644); err != nil {
			t.Fatal(err)
		}
	}
	write(".gitignore", "debug/\nbuild/\n")
	write("src.flix", "1")
	for _, args := range [][]string{{"init", "-q"}, {"add", "-A"}, {"-c", "user.name=t", "-c", "user.email=t@example.invalid", "commit", "-qm", "t"}} {
		cmd := exec.Command("git", args...)
		cmd.Dir = b.root
		if out, err := cmd.CombinedOutput(); err != nil {
			t.Fatalf("%v %s", err, out)
		}
	}
	_ = os.MkdirAll(filepath.Join(b.root, "build"), 0o755)
	write("build/game.jar", "jar")
	helper := func(kind string, env map[string]string, args ...string) *exec.Cmd {
		cmd := exec.Command(os.Args[0], append([]string{"-test.run=^TestHelper$", "--"}, args...)...)
		cmd.Dir, cmd.Env = b.root, append(os.Environ(), "TAPERUN_HELPER="+kind)
		for k, v := range env {
			cmd.Env = append(cmd.Env, k+"="+v)
		}
		return cmd
	}
	ff := filepath.Join(b.root, "build", "ffmpeg.exe")
	b.Deps = Deps{Root: b.root, Out: b.out, Err: b.out,
		FFmpeg:   func() (string, error) { return ff, nil },
		BuildJar: func() (*exec.Cmd, error) { return helper("ok", nil), nil },
		Jar:      func() string { return filepath.Join(b.root, "build", "game.jar") },
		Play:     func(env map[string]string) (*exec.Cmd, error) { return helper("play", env), nil },
		Export:   func(args []string) *exec.Cmd { return helper(b.export, nil, args...) },
		Shell:    func(string) (*exec.Cmd, error) { return helper("export-bad", nil), nil },
		Page:     func(args []string) *exec.Cmd { b.pages = append(b.pages, args); return helper("ok", nil) },
	}
	fakeFFmpeg(t, ff)
	return b
}

// fakeFFmpeg は最後の引数のファイルを作るだけの ffmpeg を path に置く。
func fakeFFmpeg(t *testing.T, path string) {
	t.Helper()
	src := filepath.Join(t.TempDir(), "main.go")
	_ = os.WriteFile(src, []byte("package main\nimport \"os\"\nfunc main() { _ = os.WriteFile(os.Args[len(os.Args)-1], []byte(\"mp4\"), 0o644) }\n"), 0o644)
	if out, err := exec.Command("go", "build", "-o", path, src).CombinedOutput(); err != nil {
		t.Skipf("偽の ffmpeg を組めない: %v %s", err, out)
	}
}

func (b *bench) run(t *testing.T, args ...string) int {
	t.Helper()
	s, err := Load(b.root, append(args, "TAPE_WEB="+b.web), func(string) string { return "" })
	if err != nil {
		t.Fatal(err)
	}
	b.pages = nil
	return Shoot(context.Background(), s, b.Deps)
}

func (b *bench) has(rel string) bool { return isFile(filepath.Join(b.root, filepath.FromSlash(rel))) }

func TestShootThenReuse(t *testing.T) {
	b := newBench(t)
	if code := b.run(t, "e2e/a.flow"); code != 0 || !b.has("debug/tape/a/video.mp4") || !b.has("debug/tape/a/.shot") {
		t.Fatalf("終了コード %d\n%s", code, b.out)
	}
	if b.has("debug/video/a-phone/fps.txt") {
		t.Fatal("束ねた後のコマが残っている")
	}
	if want := [][]string{{"--dir", "debug/tape/a", "--play", filepath.Join(b.web, "out")}}; !reflect.DeepEqual(b.pages, want) {
		t.Fatalf("頁 %v", b.pages)
	}
	if b.run(t, "e2e/a.flow"); !strings.Contains(b.out.String(), "撮らない") {
		t.Fatal("同じ入力なのに撮り直した")
	}
	before := strings.Count(b.out.String(), "撮らない")
	_ = os.WriteFile(filepath.Join(b.root, "src.flix"), []byte("2"), 0o644)
	if b.run(t, "e2e/a.flow"); strings.Count(b.out.String(), "撮らない") != before {
		t.Fatal("src が変わったのに使い回した")
	}
}

func TestTwoViewsAndExtraVariables(t *testing.T) {
	b := newBench(t)
	if code := b.run(t, "FLOWS=e2e/a.flow e2e/b.flow", "TAPE_VIEWS=phone pc", "TAPE_PLAY=0", "EXTRA=!"); code != 0 {
		t.Fatalf("終了コード %d\n%s", code, b.out)
	}
	pc, _ := os.ReadFile(filepath.Join(b.root, "debug/tape/b/tape.json"))
	phone, _ := os.ReadFile(filepath.Join(b.root, "debug/tape/b/tape-phone.json"))
	if string(pc) != "pc!" || string(phone) != "phone!" {
		t.Fatalf("pc %q phone %q", pc, phone)
	}
	if want := [][]string{{"--group", "debug/tape/a", "debug/tape/b"}}; !reflect.DeepEqual(b.pages, want) {
		t.Fatalf("頁 %v", b.pages)
	}
}

func TestHaltedFlowStillGetsAPage(t *testing.T) {
	b := newBench(t)
	if code := b.run(t, "e2e/halt.flow", "TAPE_PLAY=0"); code != 1 || len(b.pages) != 1 {
		t.Fatalf("終了コード %d・頁 %v", code, b.pages)
	}
	if b.has("debug/tape/halt/.shot") || !b.has("debug/video/halt-phone/fps.txt") {
		t.Fatal("途中で止まった動画に撮り終えの印があるか、コマが消えている")
	}
}

func TestOneBrokenFlowLetsTheOthersFinish(t *testing.T) {
	b := newBench(t)
	if code := b.run(t, "e2e/broken.flow", "e2e/a.flow"); code != 1 || len(b.pages) != 0 {
		t.Fatalf("終了コード %d・頁 %v", code, b.pages)
	}
	if !b.has("debug/tape/a/.shot") {
		t.Fatal("ほかの録画を途中で止めた")
	}
}

func TestExportFailure(t *testing.T) {
	b := newBench(t)
	b.export = "export-bad"
	if code := b.run(t, "e2e/a.flow"); code != 1 || len(b.pages) != 0 || !b.has("debug/tape/a/.shot") || !strings.Contains(b.out.String(), "書き出しの理由") {
		t.Fatalf("並べる時: 終了コード %d・頁 %v\n%s", code, b.pages, b.out)
	}
	b = newBench(t)
	b.export = "export-bad"
	if code := b.run(t, "e2e/a.flow", "TAPE_JOBS=1"); code != 1 || b.has("debug/tape/a/tape.json") {
		t.Fatalf("並べない時: 終了コード %d（録画の前に止まるはず）", code)
	}
}

func TestAfterExportFailureMakesNoPage(t *testing.T) {
	b := newBench(t)
	if code := b.run(t, "e2e/a.flow", "TAPE_AFTER_EXPORT=x"); code != 1 || len(b.pages) != 0 {
		t.Fatalf("終了コード %d・頁 %v", code, b.pages)
	}
}

func TestInterruptStopsTheShoot(t *testing.T) {
	b := newBench(t)
	s, err := Load(b.root, []string{"e2e/slow.flow", "TAPE_WEB=" + b.web}, func(string) string { return "" })
	if err != nil {
		t.Fatal(err)
	}
	ctx, cancel := context.WithTimeout(context.Background(), time.Second)
	defer cancel()
	start := time.Now()
	if code := Shoot(ctx, s, b.Deps); code != 130 || time.Since(start) > 15*time.Second {
		t.Fatalf("終了コード %d・%v", code, time.Since(start))
	}
}

func TestInterruptKeepsMoviesNotYetShot(t *testing.T) {
	b := newBench(t)
	old := filepath.Join(b.root, "debug", "tape", "later", "video.mp4")
	_ = os.MkdirAll(filepath.Dir(old), 0o755)
	_ = os.WriteFile(old, []byte("old"), 0o644)
	s, err := Load(b.root, []string{"e2e/slow.flow", "e2e/later.flow", "TAPE_JOBS=1", "TAPE_PLAY=0", "TAPE_WEB=" + b.web}, func(string) string { return "" })
	if err != nil {
		t.Fatal(err)
	}
	ctx, cancel := context.WithTimeout(context.Background(), time.Second)
	defer cancel()
	if code := Shoot(ctx, s, b.Deps); code != 130 || !isFile(old) {
		t.Fatalf("終了コード %d・撮り始めていない動画が残っているか: %v", code, isFile(old))
	}
}

func TestLinksAndNestedReposStillReuse(t *testing.T) {
	b := newBench(t)
	if err := os.Symlink("nowhere", filepath.Join(b.root, "broken-link")); err != nil {
		t.Skip(err)
	}
	b.run(t, "e2e/a.flow", "TAPE_PLAY=0")
	if b.run(t, "e2e/a.flow", "TAPE_PLAY=0"); !strings.Contains(b.out.String(), "撮らない") {
		t.Fatalf("リンクがあるだけで撮り直した\n%s", b.out)
	}
}

func TestExplicitDefaultBeatsProject(t *testing.T) {
	root := t.TempDir()
	_ = os.WriteFile(filepath.Join(root, "project.json"), []byte(`{"tape":{"TAPE_PLAY":"0"}}`), 0o644)
	s, err := Load(root, []string{"e2e/a.flow"}, func(k string) string { return map[string]string{"TAPE_PLAY": "1"}[k] })
	if err != nil || !s.Play {
		t.Fatalf("make tape TAPE_PLAY=1 が project.json に負けた（%v）", err)
	}
}

func TestPublishNeedsATape(t *testing.T) {
	b := newBench(t)
	s, _ := Load(b.root, []string{"e2e/a.flow", "TAPE_WEB=" + b.web}, func(string) string { return "" })
	if code := Publish(context.Background(), s, b.Deps); code != 2 {
		t.Fatalf("終了コード %d", code)
	}
}

func TestLoadOrder(t *testing.T) {
	root := t.TempDir()
	_ = os.WriteFile(filepath.Join(root, "project.json"), []byte(`{"tape":{"TAPE_VIEWS":"pc","TAPE_X264":"-crf '1 2'","TAPE_JOBS":"4","afterExport":"trim"}}`), 0o644)
	env := map[string]string{"TAPE_X264": defaultX264, "TAPE_JOBS": "3"}
	s, err := Load(root, []string{"FLOW=e2e/a.flow", "FLOWS=", "TAPE_VIEWS="}, func(k string) string { return env[k] })
	if err != nil {
		t.Fatal(err)
	}
	if !reflect.DeepEqual(s.Views, []string{"pc"}) || !reflect.DeepEqual(s.X264, []string{"-crf", "1 2"}) || s.Jobs != 3 || s.AfterTask != "trim" {
		t.Fatalf("%+v", s)
	}
}

func TestLoadRejects(t *testing.T) {
	for _, args := range [][]string{{}, {"FLOW=a.flow", "FLOWS=b.flow"}, {"x/a.flow", "y/a.flow"}, {"a.flow", "TAPE_VIEWS=tv"}, {"a.flow", "TAPE_JOBS=0"}} {
		if _, err := Load(t.TempDir(), args, func(string) string { return "" }); err == nil {
			t.Errorf("%v を受けた", args)
		}
	}
}

func TestIsShoot(t *testing.T) {
	for args, want := range map[string]bool{"e2e/a.flow": true, "FLOW=e2e/a.flow TAPE_PLAY=0": true, "--dir debug/tape/a": false, "publish debug/tape/a": false, "check": false, "": false, "TAPE_PLAY=0": false} {
		if got := IsShoot(strings.Fields(args)); got != want {
			t.Errorf("%q: %v", args, got)
		}
	}
}

func TestDefaultsMatchTapeMk(t *testing.T) {
	b, err := os.ReadFile(filepath.Join("..", "..", "..", "mk", "tape.mk"))
	if err != nil {
		t.Fatal(err)
	}
	for _, line := range []string{"TAPE_X264 ?= " + defaultX264, "TAPE_AAC ?= " + defaultAAC} {
		if !strings.Contains(string(b), line+"\n") {
			t.Errorf("mk/tape.mk に %q が無い", line)
		}
	}
}

var _ io.Writer = (*safeBuffer)(nil)
