package dashboard

import (
	"net/http/httptest"
	"os"
	"os/exec"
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
	if os.Getenv("FGE_TEST_DESKTOP_CHILD") == "1" {
		time.Sleep(time.Minute)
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
	if m.state(dir).Running || m.launch(dir, child()) == nil {
		t.Fatal("終了後に起動")
	}
}
