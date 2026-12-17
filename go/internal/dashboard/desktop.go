package dashboard

import (
	"encoding/json"
	"fmt"
	"net/http"
	"os/exec"
	"runtime"
	"strings"
	"sync"
	"time"
)

type DesktopState struct {
	Starting bool   `json:"starting,omitempty"`
	Running  bool   `json:"running"`
	Error    string `json:"error"`
}

type desktopManager struct {
	mu       sync.Mutex
	running  map[string]*exec.Cmd
	starting map[string]bool
	errors   map[string]string
	closed   bool
	wait     sync.WaitGroup
}

func (m *desktopManager) state(dir string) DesktopState {
	m.mu.Lock()
	defer m.mu.Unlock()
	return DesktopState{Starting: m.starting[dir], Running: m.running[dir] != nil, Error: m.errors[dir]}
}

func (m *desktopManager) start(w http.ResponseWriter, r *http.Request) {
	if r.Method != http.MethodPost {
		http.Error(w, "POST だけです", http.StatusMethodNotAllowed)
		return
	}
	var req struct{ Name string }
	if json.NewDecoder(http.MaxBytesReader(w, r.Body, 4096)).Decode(&req) != nil {
		http.Error(w, "ゲーム名を指定してください", http.StatusBadRequest)
		return
	}
	g, ok := findGame(req.Name)
	if !ok {
		http.NotFound(w, r)
		return
	}
	exe, err := fgeFor(runtime.GOOS, g.Dir)
	if err == nil {
		err = m.launch(g.Dir, exec.Command(exe, "run"))
	}
	if err != nil {
		http.Error(w, err.Error(), http.StatusConflict)
		return
	}
	writeJSON(w, m.state(g.Dir))
}

// ゲームは長時間動くので、ログ全体をメモリに残さない。
type desktopTail []byte

func (b *desktopTail) Write(p []byte) (int, error) {
	const limit = 4096
	n := len(p)
	if n > limit {
		p = p[n-limit:]
	}
	*b = append(*b, p...)
	if len(*b) > limit {
		*b = (*b)[len(*b)-limit:]
	}
	return n, nil
}

func (m *desktopManager) launch(dir string, cmd *exec.Cmd) error {
	m.mu.Lock()
	defer m.mu.Unlock()
	if m.closed {
		return fmt.Errorf("ダッシュボードを終了しています")
	}
	if m.running[dir] != nil {
		return fmt.Errorf("ゲームはすでに起動しています")
	}
	if m.running == nil {
		m.running = make(map[string]*exec.Cmd)
		m.starting = make(map[string]bool)
		m.errors = make(map[string]string)
	}
	var log desktopTail
	cmd.Dir = dir
	output := &launchOutput{log: &log, ready: func() { m.mu.Lock(); defer m.mu.Unlock(); delete(m.starting, dir) }}
	cmd.Stdout, cmd.Stderr = output, output
	cmd.WaitDelay = 2 * time.Second
	if err := cmd.Start(); err != nil {
		m.errors[dir] = err.Error()
		return err
	}
	delete(m.errors, dir)
	m.running[dir] = cmd
	m.starting[dir] = true
	m.wait.Add(1)
	go func() {
		defer m.wait.Done()
		err := cmd.Wait()
		m.mu.Lock()
		defer m.mu.Unlock()
		delete(m.running, dir)
		delete(m.starting, dir)
		if err != nil && !m.closed {
			m.errors[dir] = fmt.Sprintf("ゲームが異常終了しました（%v）\n%s", err, strings.TrimSpace(string(log)))
		}
	}()
	return nil
}

func (m *desktopManager) close() {
	m.mu.Lock()
	m.closed = true
	for _, cmd := range m.running {
		_ = cmd.Process.Kill()
	}
	m.mu.Unlock()
	m.wait.Wait()
}

type launchOutput struct {
	log   *desktopTail
	ready func()
}

func (o *launchOutput) Write(p []byte) (int, error) {
	n, err := o.log.Write(p)
	if o.ready != nil && (strings.Contains(string(*o.log), "Initializing audio") || strings.Contains(string(*o.log), "[gamepad]")) {
		o.ready()
		o.ready = nil
	}
	return n, err
}
