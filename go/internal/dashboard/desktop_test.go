package dashboard

import (
	"net/http/httptest"
	"os"
	"os/exec"
	"path/filepath"
	"strings"
	"testing"
	"time"
)

func TestDesktopStartRequiresRegisteredGame(t *testing.T) {
	setup(t, true)
	var m desktopManager
	defer m.close()
	for method, want := range map[string]int{"GET": 405, "POST": 404} {
		w := httptest.NewRecorder()
		m.start(w, httptest.NewRequest(method, "/_api/desktop/start", strings.NewReader(`{"name":"missing"}`)))
		if w.Code != want {
			t.Fatalf("%s: %d", method, w.Code)
		}
	}
}

func TestDesktopProcess(t *testing.T) {
	if mode := os.Getenv("FGE_TEST_DESKTOP_CHILD"); mode != "" {
		control := os.Getenv("FGE_WINDOW_CONTROL")
		if !filepath.IsAbs(control) {
			t.Fatalf("制御用ディレクトリが絶対パスではない: %q", control)
		}
		if mode == "legacy" {
			waitForDesktopFile(t, "manual-close")
			return
		}
		write(t, filepath.Join(control, "started"), "")
		if mode == "incomplete" {
			write(t, "control", control)
			return
		}
		waitForDesktopFile(t, filepath.Join(control, "stop"))
		write(t, filepath.Join(control, "done"), "")
		write(t, "closed", control)
		return
	}
	var m desktopManager
	defer m.close()
	dir := t.TempDir()
	exe, err := os.Executable()
	if err != nil {
		t.Fatal(err)
	}
	child := func() *exec.Cmd { return exec.Command(exe, "-test.run=^TestDesktopProcess$") }
	if err := m.launch(dir, exec.Command(exe, "-invalid-desktop-flag")); err != nil {
		t.Fatal(err)
	}
	m.wait.Wait()
	if s := m.state(dir); s.Running || s.Error == "" {
		t.Fatalf("異常終了後 %+v", s)
	}
	if err := m.launch(dir, exec.Command(exe, "-test.run=^$")); err != nil {
		t.Fatal(err)
	}
	m.wait.Wait()
	if s := m.state(dir); s.Running || s.Error != "" {
		t.Fatalf("正常終了後 %+v", s)
	}
	t.Setenv("FGE_TEST_DESKTOP_CHILD", "1")
	if err := m.launch(dir, child()); err != nil {
		t.Fatal(err)
	}
	if !m.state(dir).Running || m.launch(dir, child()) == nil {
		t.Fatal("重複起動")
	}
	m.close()
	if s := m.state(dir); s.Running || s.Error != "" || m.launch(dir, child()) == nil {
		t.Fatalf("終了後の状態 %+v", s)
	}
	control, err := os.ReadFile(filepath.Join(dir, "closed"))
	if err != nil {
		t.Fatal(err)
	}
	if _, err := os.Stat(string(control)); !os.IsNotExist(err) {
		t.Fatalf("終了後の制御用ディレクトリ %s: %v", control, err)
	}
}

func waitForDesktopFile(t *testing.T, name string) {
	t.Helper()
	deadline := time.Now().Add(10 * time.Second)
	for time.Now().Before(deadline) {
		if _, err := os.Stat(name); err == nil {
			return
		}
		time.Sleep(10 * time.Millisecond)
	}
	t.Fatalf("%s が来ない", name)
}

func TestDesktopMissingDoneBlocksRelaunch(t *testing.T) {
	t.Setenv("FGE_TEST_DESKTOP_CHILD", "incomplete")
	var m desktopManager
	defer m.close()
	dir := t.TempDir()
	exe, err := os.Executable()
	if err != nil {
		t.Fatal(err)
	}
	if err := m.launch(dir, exec.Command(exe, "-test.run=^TestDesktopProcess$")); err != nil {
		t.Fatal(err)
	}
	m.wait.Wait()
	if s := m.state(dir); s.Running || !strings.Contains(s.Error, "描画終了") {
		t.Fatalf("解放を確認できない時の状態 %+v", s)
	}
	control, err := os.ReadFile(filepath.Join(dir, "control"))
	if err != nil {
		t.Fatal(err)
	}
	defer os.RemoveAll(string(control))
	if _, err := os.Stat(filepath.Join(string(control), "stop")); err != nil {
		t.Fatalf("残ったゲームが終了要求を読めない: %v", err)
	}
	if err := m.launch(dir, exec.Command(exe, "-test.run=^$")); err == nil {
		t.Fatal("解放を確認できないまま起動")
	}
}

func TestDesktopLegacyWaitIsBounded(t *testing.T) {
	t.Setenv("FGE_TEST_DESKTOP_CHILD", "legacy")
	var m desktopManager
	dir := t.TempDir()
	exe, err := os.Executable()
	if err != nil {
		t.Fatal(err)
	}
	if err := m.launch(dir, exec.Command(exe, "-test.run=^TestDesktopProcess$")); err != nil {
		t.Fatal(err)
	}
	m.mu.Lock()
	control := m.running[dir]
	m.mu.Unlock()
	// 子がまだ起動準備中でも終了要求を残し、手動で閉じるまでは起動中と扱う。
	m.closeWithin(20 * time.Millisecond)
	if s := m.state(dir); !s.Running || !strings.Contains(s.Error, "手動") {
		t.Errorf("未対応の子の状態 %+v", s)
	}
	if _, err := os.Stat(filepath.Join(control, "stop")); err != nil {
		t.Errorf("終了を待ち切る前に stop が消えた: %v", err)
	}
	write(t, filepath.Join(dir, "manual-close"), "")
	m.wait.Wait()
	if _, err := os.Stat(control); !os.IsNotExist(err) {
		t.Errorf("手動終了後の制御用ディレクトリ %s: %v", control, err)
	}
	if m.state(dir).Running || m.launch(dir, exec.Command(exe, "-test.run=^$")) == nil {
		t.Fatal("終了後に起動")
	}
}
