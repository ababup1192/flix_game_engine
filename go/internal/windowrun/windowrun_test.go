package windowrun

import (
	"bytes"
	"os"
	"os/exec"
	"path/filepath"
	"testing"
	"time"
)

// ゲームの代わりは、このテストの実行ファイル自身。
func TestHelper(t *testing.T) {
	kind := os.Getenv("WINDOWRUN_HELPER")
	if kind == "" {
		t.Skip("ほかのテストからだけ起こす")
	}
	dir := os.Getenv(ControlEnv)
	touch := func(p string) { _ = os.WriteFile(p, nil, 0o644) }
	switch kind {
	case "old":
		os.Exit(0)
	case "broken":
		os.Exit(3)
	case "building":
		time.Sleep(20 * time.Second)
	case "boot":
		time.Sleep(200 * time.Millisecond)
	}
	touch(filepath.Join(dir, "started"))
	if kind == "missing" {
		os.Exit(0)
	}
	for end := time.Now().Add(6 * time.Second); time.Now().Before(end); time.Sleep(10 * time.Millisecond) {
		if _, err := os.Stat(filepath.Join(dir, "stop")); err == nil {
			break
		}
	}
	if kind == "late" {
		time.Sleep(500 * time.Millisecond)
	}
	touch(filepath.Join(dir, "done"))
	touch(os.Getenv("WINDOWRUN_MARK"))
	if kind == "failed" {
		os.Exit(7)
	}
	os.Exit(0)
}

func runCase(t *testing.T, kind string, o Options) (code int, mark string, left []string) {
	t.Helper()
	tmp := t.TempDir()
	t.Setenv("TMPDIR", tmp)
	t.Setenv("TMP", tmp)
	mark = filepath.Join(tmp, "mark")
	cmd := exec.Command(os.Args[0], "-test.run=^TestHelper$")
	cmd.Env = append(os.Environ(), "WINDOWRUN_HELPER="+kind, "WINDOWRUN_MARK="+mark)
	o.Err = &bytes.Buffer{}
	code = Run(cmd, o)
	left, _ = filepath.Glob(filepath.Join(tmp, "fge-window-*"))
	return code, mark, left
}

func TestExitCodes(t *testing.T) {
	soon := Options{After: 100 * time.Millisecond}
	closed := make(chan struct{})
	close(closed)
	signal := make(chan os.Signal, 1)
	signal <- os.Interrupt
	for _, c := range []struct {
		name, kind string
		o          Options
		code, left int
	}{
		{"時間が来たら後片付けを待って 0", "normal", soon, 0, 0},
		{"起動の途中で時間が来ても届く", "boot", soon, 0, 0},
		{"約束を知らない古いゲームの正常終了", "old", Options{}, 0, 0},
		{"起動の前の失敗は子の終了コード", "broken", Options{}, 3, 0},
		{"後片付けの後の失敗は子の終了コード", "failed", soon, 7, 0},
		{"後片付けをせずに終わった", "missing", Options{}, Unfinished, 1},
		{"Ctrl-C", "normal", Options{Signals: signal}, 130, 0},
		{"呼んだ物が死んだ", "normal", Options{ParentGone: closed}, 143, 0},
		{"呼ぶ側の都合", "normal", Options{Stop: closed}, 0, 0},
	} {
		code, _, left := runCase(t, c.kind, c.o)
		if code != c.code || len(left) != c.left {
			t.Errorf("%s: 終了コード %d（%d のはず）・残ったフォルダ %v", c.name, code, c.code, left)
		}
	}
}

func TestInterruptWhileBuildingStopsAtOnce(t *testing.T) {
	signals := make(chan os.Signal, 1)
	signals <- os.Interrupt
	began := time.Now()
	code, _, left := runCase(t, "building", Options{Signals: signals})
	if took := time.Since(began); code != 130 || len(left) != 0 || took > 10*time.Second {
		t.Fatalf("終了コード %d・残ったフォルダ %v・%v", code, left, took)
	}
}

func TestInterruptAfterTimeUpStillStopsBuild(t *testing.T) {
	signals := make(chan os.Signal, 1)
	time.AfterFunc(500*time.Millisecond, func() { signals <- os.Interrupt })
	began := time.Now()
	code, _, _ := runCase(t, "building", Options{After: 100 * time.Millisecond, Signals: signals})
	if took := time.Since(began); code != 130 || took > 10*time.Second {
		t.Fatalf("終了コード %d・%v", code, took)
	}
}

func TestInterruptAfterStartWaitsForCleanup(t *testing.T) {
	signals := make(chan os.Signal, 1)
	time.AfterFunc(time.Second, func() { signals <- os.Interrupt })
	code, mark, left := runCase(t, "late", Options{Signals: signals})
	if _, err := os.Stat(mark); code != 130 || err != nil || len(left) != 0 {
		t.Fatalf("終了コード %d・後片付け %v・残ったフォルダ %v", code, err, left)
	}
}

func TestLateGameIsLeftToFinish(t *testing.T) {
	code, mark, _ := runCase(t, "late", Options{After: 100 * time.Millisecond, Grace: 100 * time.Millisecond})
	if code != Unfinished {
		t.Fatalf("終了コード %d", code)
	}
	for i := 0; i < 150; i++ {
		if _, err := os.Stat(mark); err == nil {
			return
		}
		time.Sleep(20 * time.Millisecond)
	}
	t.Fatal("遅れているゲームを途中で止めた")
}
