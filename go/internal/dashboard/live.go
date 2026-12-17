package dashboard

import (
	"context"
	"encoding/json"
	"fmt"
	"net"
	"net/http"
	"os"
	"os/exec"
	"path/filepath"
	"runtime"
	"strings"
	"sync"
	"time"

	"github.com/ababup1192/flix_game_engine/go/internal/fgehome"
	"github.com/ababup1192/flix_game_engine/go/internal/status"
)

// LiveEditor binds the game and editor assets to a loopback-only handler.
type LiveEditor func(dir, exe string, generation func() int64) (http.Handler, error)

type LiveState struct {
	URL     string `json:"url,omitempty"`
	Busy    bool   `json:"busy,omitempty"`
	Error   string `json:"error,omitempty"`
	Message string `json:"message,omitempty"`
}

type liveSession struct {
	LiveState
	server     *http.Server
	ctx        context.Context
	cancel     context.CancelFunc
	pending    bool
	generation int64
}

type liveManager struct {
	mu       sync.Mutex
	builds   sync.Mutex
	bundles  sync.Mutex
	sessions map[string]*liveSession
	editor   LiveEditor
	build    func(context.Context, string) error
	render   func(context.Context, string) error
	closed   bool
}

func (m *liveManager) state(dir string) LiveState {
	m.mu.Lock()
	defer m.mu.Unlock()
	if e := m.sessions[dir]; e != nil {
		return e.LiveState
	}
	return LiveState{}
}

func (m *liveManager) close() {
	m.mu.Lock()
	defer m.mu.Unlock()
	m.closed = true
	for _, e := range m.sessions {
		e.stop()
	}
}

func (e *liveSession) stop() {
	if e.cancel != nil {
		e.cancel()
	}
	if e.server != nil {
		_ = e.server.Close()
	}
}

func (s *Server) liveAction(w http.ResponseWriter, r *http.Request) {
	if r.Method != http.MethodPost {
		http.Error(w, "POST だけです", 405)
		return
	}
	var req struct{ Name string }
	if json.NewDecoder(http.MaxBytesReader(w, r.Body, 4096)).Decode(&req) != nil {
		http.Error(w, "ゲーム名を指定してください", 400)
		return
	}
	game, ok := findGame(req.Name)
	if !ok {
		http.NotFound(w, r)
		return
	}
	op := strings.TrimPrefix(r.URL.Path, "/_api/live/")
	if op != "start" && op != "stop" && op != "build" {
		http.NotFound(w, r)
		return
	}
	if err := s.live.action(game.Dir, op); err != nil {
		http.Error(w, err.Error(), 409)
		return
	}
	writeJSON(w, s.live.state(game.Dir))
}

func (m *liveManager) action(dir, op string) error {
	m.mu.Lock()
	defer m.mu.Unlock()
	if m.closed {
		return fmt.Errorf("ダッシュボードを終了しています")
	}
	if m.sessions == nil {
		m.sessions = make(map[string]*liveSession)
	}
	e := m.sessions[dir]
	if op == "stop" {
		if e != nil {
			e.stop()
			delete(m.sessions, dir)
		}
		return nil
	}
	if e == nil {
		e = &liveSession{}
		m.sessions[dir] = e
	}
	if op == "start" && e.server != nil {
		return nil
	}
	if e.Busy {
		return fmt.Errorf("処理中です。完了までお待ちください")
	}
	if _, err := os.Stat(filepath.Join(dir, "project.json")); err != nil {
		return fmt.Errorf("ゲームの project.json が見つかりません")
	}
	if op == "start" {
		if m.editor == nil {
			return fmt.Errorf("エディタを起動できません")
		}
		ctx, cancel := context.WithCancel(context.Background())
		e.ctx, e.cancel = ctx, cancel
		e.LiveState = LiveState{Busy: true, Message: "ライブエディタを準備しています…"}
		go m.start(ctx, dir, e)
	} else {
		if e.server == nil {
			e.ctx, e.cancel = context.WithCancel(context.Background())
		}
		m.rebuild(e.ctx, dir, e)
	}
	return nil
}

func (m *liveManager) start(ctx context.Context, dir string, e *liveSession) {
	exe, err := fgeFor(runtime.GOOS, dir)
	var h http.Handler
	if err == nil {
		// 初回は同じエディタのキャッシュを展開するのでゲーム間で直列化する。
		m.bundles.Lock()
		if ctx.Err() == nil {
			h, err = m.editor(dir, exe, func() int64 { m.mu.Lock(); defer m.mu.Unlock(); return e.generation })
		}
		m.bundles.Unlock()
	}
	m.mu.Lock()
	defer m.mu.Unlock()
	if ctx.Err() != nil {
		return
	}
	var ln net.Listener
	var last time.Time
	if err == nil {
		last, err = ensureRefreshMarker(dir)
	}
	if err == nil {
		ln, err = net.Listen("tcp4", "127.0.0.1:0")
	}
	if err != nil {
		e.LiveState = LiveState{Error: err.Error()}
		e.cancel()
		return
	}
	srv := &http.Server{Handler: h, ReadHeaderTimeout: 10 * time.Second, BaseContext: func(net.Listener) context.Context { return ctx }}
	e.server = srv
	e.URL = "http://" + ln.Addr().String() + "/"
	go func() {
		if err := srv.Serve(ln); err != nil && err != http.ErrServerClosed {
			m.mu.Lock()
			defer m.mu.Unlock()
			e.cancel()
			e.server = nil
			e.LiveState = LiveState{Error: err.Error()}
		}
	}()
	go m.watch(ctx, dir, e, last)
	m.rebuild(ctx, dir, e)
}

// The Stop hook only signals. The dashboard owns the expensive work and coalesces overlapping turns.
func refreshPath(dir string) string { return filepath.Join(dir, "build", "live-refresh") }

func NotifyLive(dir string) {
	path := refreshPath(dir)
	if fi, err := os.Lstat(path); err == nil && fi.Mode().IsRegular() {
		now := time.Now()
		_ = os.Chtimes(path, now, now)
	}
}

func ensureRefreshMarker(dir string) (time.Time, error) {
	path := refreshPath(dir)
	if err := os.MkdirAll(filepath.Dir(path), 0755); err != nil {
		return time.Time{}, err
	}
	f, err := os.OpenFile(path, os.O_CREATE|os.O_EXCL|os.O_WRONLY, 0600)
	if err == nil {
		f.Close()
	} else if !os.IsExist(err) {
		return time.Time{}, err
	}
	info, err := os.Lstat(path)
	if err != nil {
		return time.Time{}, err
	}
	if !info.Mode().IsRegular() {
		return time.Time{}, fmt.Errorf("%s は通常のファイルではありません", path)
	}
	return info.ModTime(), nil
}

func (m *liveManager) watch(ctx context.Context, dir string, e *liveSession, last time.Time) {
	path := refreshPath(dir)
	tick := time.NewTicker(time.Second)
	defer tick.Stop()
	for {
		select {
		case <-ctx.Done():
			return
		case <-tick.C:
			info, err := os.Lstat(path)
			if os.IsNotExist(err) {
				last, err = ensureRefreshMarker(dir)
				if err != nil {
					continue
				}
			} else {
				if err != nil || info.ModTime().Equal(last) {
					continue
				}
				last = info.ModTime()
			}
			m.mu.Lock()
			if ctx.Err() == nil {
				if e.Busy {
					e.pending = true
				} else {
					m.rebuild(ctx, dir, e)
				}
			}
			m.mu.Unlock()
		}
	}
}

func (m *liveManager) rebuild(ctx context.Context, dir string, e *liveSession) {
	e.Busy = true
	e.Error = ""
	e.Message = "Web ビルドを更新しています…"
	go func() {
		// TeaVM の JVM を複数のゲームで同時に立ち上げない。停止直後の再起動も前回の終了を待つ。
		m.builds.Lock()
		defer m.builds.Unlock()
		if ctx.Err() != nil {
			return
		}
		index := filepath.Join(dir, "build", "web-telemetry", "index.html")
		before, _ := os.Stat(index)
		err := m.build(ctx, dir)
		after, readErr := os.Stat(index)
		m.mu.Lock()
		defer m.mu.Unlock()
		if ctx.Err() != nil {
			return
		}
		e.Busy = false
		e.Message = ""
		if err != nil {
			e.Error = err.Error()
		} else if readErr != nil {
			e.Error = "Web ビルドの index.html がありません"
		} else {
			if before == nil || !before.ModTime().Equal(after.ModTime()) {
				e.generation++
				stamp(dir, "last-web-build")
			}
			e.Message = "Web ビルドは最新です"
			if m.render != nil && coverStale(dir, after.ModTime()) {
				e.Busy = true
				e.Message = "サムネイルを更新しています…"
				m.mu.Unlock()
				renderErr := m.render(ctx, dir)
				m.mu.Lock()
				if ctx.Err() != nil {
					return
				}
				e.Busy = false
				e.Message = "Web ビルドは最新です"
				if renderErr != nil {
					e.Error = "Web ビルドは完了しましたが、サムネイルを更新できませんでした。" + renderErr.Error()
				}
			}
		}
		if e.pending {
			e.pending = false
			m.rebuild(ctx, dir, e)
		} else if e.server == nil {
			e.cancel()
		}
	}()
}

// 配布版にはソースがないので make sync-engine-full-web では復旧できない。
func checkLiveEngine(dir string) error {
	version := fgehome.ReadGameEngineVersion(dir)
	engine, _ := status.ResolveEngineDir(dir)
	if version == "" || engine != fgehome.EngineDir(version) {
		return nil
	}
	for _, file := range []string{"build/engine_full_web/artifact/package.fpkg", "build/engine_full_web/flix.toml", "engine_web/js/fge-web.js", "engine_web/js/index.html", "build/web-jar/fge-web-" + version + ".jar", "build/web-jar/fge-web-tools-" + version + ".jar", "build/web-jar/shader-bake-" + version + ".jar"} {
		if info, err := os.Stat(filepath.Join(engine, file)); err != nil || !info.Mode().IsRegular() || info.Size() == 0 {
			return fmt.Errorf("engine %s に Web 用の %s がありません。ゲームのフォルダで fge engines install latest を実行し、bin/fge engine-upgrade TO=<インストールした版> で 0.137.0 以降へ更新してください", version, file)
		}
	}
	return nil
}

func buildLive(ctx context.Context, dir string) error {
	if err := checkLiveEngine(dir); err != nil {
		return err
	}
	exe, err := fgeFor(runtime.GOOS, dir)
	if err != nil {
		return err
	}
	ctx, cancel := context.WithTimeout(ctx, 15*time.Minute)
	defer cancel()
	cmd := exec.CommandContext(ctx, exe, "export-web", ".", "--telemetry", "--no-browser-check", "--reuse")
	cmd.Dir = dir
	// A failed export may leave a partial directory that the next export refuses to overwrite.
	// Never move an existing, unrecognized directory.
	preview := filepath.Join(dir, "build", "web-telemetry")
	manifest := filepath.Join(preview, "bundle.json")
	_, prior := os.Lstat(preview)
	_, known := os.Stat(manifest)
	out, err := cmd.CombinedOutput()
	if err != nil {
		if _, missing := os.Stat(manifest); os.IsNotExist(missing) && (os.IsNotExist(prior) || known == nil) {
			if fi, statErr := os.Lstat(preview); statErr == nil && fi.IsDir() {
				backup := fmt.Sprintf("%s-incomplete-%d", preview, time.Now().UnixNano())
				if moveErr := os.Rename(preview, backup); moveErr != nil {
					return fmt.Errorf("未完了の Web ビルドを退避できません: %w", moveErr)
				}
			}
		}
		lines := strings.Split(strings.TrimSpace(string(out)), "\n")
		if len(lines) > 6 {
			lines = lines[len(lines)-6:]
		}
		return fmt.Errorf("Web ビルドに失敗しました（%v）\n%s", err, strings.Join(lines, "\n"))
	}
	return nil
}

func coverStale(dir string, built time.Time) bool {
	for _, name := range []string{"main.png", "title.png"} {
		if f, err := os.Stat(filepath.Join(dir, "build", "shots", name)); err == nil {
			return f.ModTime().Before(built)
		}
	}
	return true
}

func renderCover(ctx context.Context, dir string) error {
	exe, err := fgeFor(runtime.GOOS, dir)
	if err != nil {
		return err
	}
	ctx, cancel := context.WithTimeout(ctx, 5*time.Minute)
	defer cancel()
	cmd := exec.CommandContext(ctx, exe, "render", "--all")
	cmd.Dir = dir
	var log desktopTail
	cmd.Stdout, cmd.Stderr = &log, &log
	if err := cmd.Run(); err != nil {
		return fmt.Errorf("%w: %s", err, strings.TrimSpace(string(log)))
	}
	return nil
}
