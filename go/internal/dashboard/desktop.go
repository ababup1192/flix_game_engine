package dashboard

import (
	"encoding/json"
	"fmt"
	"net/http"
	"os"
	"os/exec"
	"path/filepath"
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
	running  map[string]string // ゲームのディレクトリ → この起動だけの制御用ディレクトリ
	starting map[string]bool
	errors   map[string]string
	blocked  map[string]bool
	closed   bool
	wait     sync.WaitGroup
}

func (m *desktopManager) state(dir string) DesktopState {
	m.mu.Lock()
	defer m.mu.Unlock()
	return DesktopState{Starting: m.starting[dir], Running: m.running[dir] != "", Error: m.errors[dir]}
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
	if m.blocked[dir] {
		return fmt.Errorf("%s", m.errors[dir])
	}
	if m.running[dir] != "" {
		return fmt.Errorf("ゲームはすでに起動しています")
	}
	if m.running == nil {
		m.running = make(map[string]string)
		m.starting = make(map[string]bool)
		m.errors = make(map[string]string)
		m.blocked = make(map[string]bool)
	}
	tmp, err := filepath.Abs(os.TempDir())
	if err != nil {
		return err
	}
	control, err := os.MkdirTemp(tmp, "fge-window-")
	if err != nil {
		return err
	}
	var log desktopTail
	cmd.Dir = dir
	cmd.Env = append(cmd.Environ(), "FGE_WINDOW_CONTROL="+control)
	isolateDesktop(cmd)
	output := &launchOutput{log: &log, ready: func() { m.mu.Lock(); defer m.mu.Unlock(); delete(m.starting, dir) }}
	cmd.Stdout, cmd.Stderr = output, output
	cmd.WaitDelay = 2 * time.Second
	if err := cmd.Start(); err != nil {
		_ = os.RemoveAll(control)
		m.errors[dir] = err.Error()
		return err
	}
	delete(m.errors, dir)
	m.running[dir] = control
	m.starting[dir] = true
	m.wait.Add(1)
	go func() {
		defer m.wait.Done()
		err := cmd.Wait()
		m.mu.Lock()
		defer m.mu.Unlock()
		delete(m.running, dir)
		delete(m.starting, dir)
		// WhyNot: fge-go の終了だけでは GPU の解放を確認できない。古いゲームは started を書かない。
		_, startErr := os.Stat(filepath.Join(control, "started"))
		done, doneErr := os.Stat(filepath.Join(control, "done"))
		if !os.IsNotExist(startErr) && (startErr != nil || doneErr != nil || !done.Mode().IsRegular()) {
			m.blocked[dir] = true
			m.errors[dir] = "ゲームの描画終了を確認できないため、再起動を保留しました。ゲームを閉じてからダッシュボードを開き直してください。"
			// 孫の Java がまだ動いていたら、終了要求を読めるように残す。
			requestWindowStop(control)
		} else {
			_ = os.RemoveAll(control)
		}
		if err != nil {
			if m.errors[dir] != "" {
				m.errors[dir] += "\n"
			}
			m.errors[dir] += fmt.Sprintf("ゲームが異常終了しました（%v）\n%s", err, strings.TrimSpace(string(log)))
		}
		if m.closed && m.errors[dir] != "" {
			fmt.Fprintf(os.Stderr, "[fge dashboard] %s: %s\n", dir, m.errors[dir])
		}
	}()
	return nil
}

func (m *desktopManager) close() {
	m.closeWithin(5 * time.Second)
}

func requestWindowStop(control string) {
	f, err := os.OpenFile(filepath.Join(control, "stop"), os.O_CREATE|os.O_EXCL|os.O_WRONLY, 0600)
	if err == nil {
		err = f.Close()
	}
	if err != nil && !os.IsExist(err) {
		fmt.Fprintf(os.Stderr, "[fge dashboard] %s: ゲームに終了を要求できません: %v\n", control, err)
	}
}

func (m *desktopManager) closeWithin(limit time.Duration) {
	m.mu.Lock()
	if m.closed || len(m.running) == 0 {
		m.closed = true
		m.mu.Unlock()
		return
	}
	m.closed = true
	for _, control := range m.running {
		// WhyNot: started を待つと、ビルド中に届いた終了要求を取りこぼす。
		requestWindowStop(control)
	}
	m.mu.Unlock()
	stopped := make(chan struct{})
	go func() {
		m.wait.Wait()
		close(stopped)
	}()
	select {
	case <-stopped:
	case <-time.After(limit):
		// WhyNot: fge-go を強制終了すると孫の Java だけが残り得る。制御用ディレクトリは Wait 側で片付ける。
		m.mu.Lock()
		defer m.mu.Unlock()
		for dir := range m.running {
			m.errors[dir] = "ゲームの終了を確認できません。ゲームのウィンドウを手動で閉じてください。"
			fmt.Fprintf(os.Stderr, "[fge dashboard] %s: %s\n", dir, m.errors[dir])
		}
	}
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
