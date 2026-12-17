package dashboard

import (
	"context"
	"errors"
	"net/http"
	"net/http/httptest"
	"os"
	"path/filepath"
	"runtime"
	"strings"
	"testing"
	"time"
)

func TestLiveOnlyControlsRegisteredGamesFromDashboard(t *testing.T) {
	setup(t, true)
	srv, _ := newTestServer()
	defer srv.Close()
	for _, tc := range []struct {
		method, origin string
		code           int
	}{
		{"GET", "", 405}, {"POST", "https://example.com", 403}, {"POST", "http://127.0.0.1:8790", 404},
	} {
		req := httptest.NewRequest(tc.method, "http://127.0.0.1:8790/_api/live/start", strings.NewReader(`{"name":"../unknown"}`))
		req.Header.Set("Origin", tc.origin)
		rec := httptest.NewRecorder()
		srv.ServeHTTP(rec, req)
		if rec.Code != tc.code {
			t.Fatalf("%s %s: %d", tc.method, tc.origin, rec.Code)
		}
	}
}

func TestLiveRefreshAfterStopHookAndManualRetry(t *testing.T) {
	root := setup(t, true)
	dir := filepath.Join(root, "game")
	write(t, filepath.Join(dir, "project.json"), "{}")
	exe := "fge-go"
	if runtime.GOOS == "windows" {
		exe += ".exe"
	}
	write(t, filepath.Join(dir, "bin", exe), "")
	index := filepath.Join(dir, "build", "web-telemetry", "index.html")
	write(t, index, "game")
	srv, _ := newTestServer()
	defer srv.Close()
	m := &srv.live
	m.render = nil
	m.editor = func(string, string, func() int64) (http.Handler, error) { return http.NotFoundHandler(), nil }
	starts := make(chan struct{}, 4)
	finish := make(chan error, 4)
	m.build = func(ctx context.Context, dir string) error {
		starts <- struct{}{}
		select {
		case <-ctx.Done():
			return ctx.Err()
		case err := <-finish:
			return err
		}
	}
	action := func(op string) {
		t.Helper()
		if err := m.action(dir, op); err != nil {
			t.Fatal(err)
		}
	}
	wait := func(ok func() bool) {
		t.Helper()
		deadline := time.Now().Add(5 * time.Second)
		for !ok() {
			if time.Now().After(deadline) {
				t.Fatalf("timeout: %+v", m.state(dir))
			}
			time.Sleep(10 * time.Millisecond)
		}
	}
	action("start")
	wait(func() bool { _, err := os.Stat(refreshPath(dir)); return err == nil && len(starts) == 1 })
	url := m.state(dir).URL
	action("start")
	if url == "" || m.state(dir).URL != url || m.action(dir, "build") == nil {
		t.Fatal("duplicate start or build")
	}
	NotifyLive(dir)
	wait(func() bool { m.mu.Lock(); defer m.mu.Unlock(); return m.sessions[dir].pending })
	finish <- nil
	wait(func() bool { return len(starts) == 2 })
	finish <- errors.New("build failed")
	wait(func() bool { return m.state(dir).Error == "build failed" })
	action("build")
	finish <- nil
	wait(func() bool { return !m.state(dir).Busy })
	if state := m.state(dir); state.Error != "" || state.URL != url {
		t.Fatal(state)
	}
	if err := os.Remove(refreshPath(dir)); err != nil {
		t.Fatal(err)
	}
	wait(func() bool { return len(starts) == 4 })
	finish <- nil
	wait(func() bool { return !m.state(dir).Busy })
	action("stop")
	NotifyLive(dir)
	if m.state(dir) != (LiveState{}) {
		t.Fatal("editor remained active")
	}
	if resp, err := http.Get(url); err == nil {
		resp.Body.Close()
		t.Fatal("server still reachable")
	}
}

func TestCoverFollowsNewerBuildAndGameTitle(t *testing.T) {
	dir := t.TempDir()
	write(t, filepath.Join(dir, "project.json"), `{"title":"Sunset Trail"}`)
	index := time.Now()
	if !coverStale(dir, index) || gameTitle(dir) != "Sunset Trail" {
		t.Fatal("missing initial render or title")
	}
	shot := filepath.Join(dir, "build", "shots", "main.png")
	write(t, shot, "preview")
	info, err := os.Stat(shot)
	if err != nil {
		t.Fatal(err)
	}
	if coverStale(dir, info.ModTime()) || !coverStale(dir, info.ModTime().Add(time.Second)) {
		t.Fatal("render only when the Web build is newer")
	}
}

func TestOldLiveBundleExplainsUpgrade(t *testing.T) {
	t.Setenv("FGE_HOME", t.TempDir())
	t.Setenv("ENGINE", "")
	dir := t.TempDir()
	if err := os.WriteFile(filepath.Join(dir, "flix.toml"), []byte(`[dependencies]
"github:ababup1192/flix_game_engine" = { version = "0.130.0", mount = "fge" }
`), 0644); err != nil {
		t.Fatal(err)
	}
	if err := checkLiveEngine(dir); err == nil || !strings.Contains(err.Error(), "engine-upgrade") {
		t.Fatal(err)
	}
	t.Setenv("ENGINE", t.TempDir())
	if err := checkLiveEngine(dir); err != nil {
		t.Fatal(err)
	}
}
