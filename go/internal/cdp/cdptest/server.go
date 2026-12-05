// Package cdptest は本物の Chrome を起こさずに cdp を試す偽物を持つ。
//
// 偽の CDP サーバ（Server）と、それにつながるだけの偽の Chrome の実行ファイル（UseFakeChrome）。
// 偽は「送った CDP の中身」と「返事を受けた後の Go 側の動き」だけを守る。頁の JS・CSS・画素は動かない。
//
// WhyNot: cdp を import しない。cdp の内部テスト（package cdp）がこの package を import できなくなるため。
package cdptest

import (
	"encoding/json"
	"net"
	"net/http"
	"net/http/httptest"
	"strings"
	"sync"
	"testing"

	"github.com/ababup1192/flix_game_engine/go/internal/cdp/expr"
)

// BrowserPath は DevToolsActivePort の 2 行目に書く道。
const BrowserPath = "/devtools/browser/fake"

const pagePath = "/devtools/page/fake"

// Ready は readyProbe（window.fgeCaptureReady と fgeCaptureError）の返し方。零値は「すぐ ready」。
type Ready struct {
	kind int
	msg  string
}

// PageError は頁が fgeCaptureError を出した動き。
func PageError(msg string) Ready { return Ready{kind: 1, msg: msg} }

// Never は ready にも error にもならない動き。
func Never() Ready { return Ready{kind: 2} }

// Event は命令の返事の前後に偽が出す CDP の event。
type Event struct {
	Method string
	Params json.RawMessage
	// Blocks は返事より前に出し、Page.handleJavaScriptDialog が来るまで返事を保つ（alert の最中の頁と同じ順）。
	Blocks bool
}

// Script は偽の頁の台本。
type Script struct {
	Ready Ready
	// Payload は expr.CaptureExpr の返す値（JSON）。空なら null。
	Payload json.RawMessage
	// Eval は Capture の opt.Eval など、呼び手が渡した式の字 → 返す値（JSON）。無い字は値なし。
	Eval map[string]json.RawMessage
	// Events は メソッド名 → その命令に返事した後（Blocks なら前）に出す event。
	Events map[string][]Event
}

// Call は偽が受けた CDP の命令 1 つ。
type Call struct {
	Method string
	Params json.RawMessage
}

// Server は 1 テスト 1 台の偽の CDP サーバ。
type Server struct {
	script Script
	srv    *httptest.Server

	mu         sync.Mutex
	calls      []Call
	chromeArgs [][]string
	conns      []net.Conn
	noPage     bool

	holds     chan struct{}
	holdsOnce sync.Once
}

// NewServer は偽サーバを立てる。後始末は t.Cleanup で、holds を閉じる → 接続を切る → srv.Close の順。
//
// WhyNot: この順にしないと、httptest.Server.Close が動いている /_fake/hold の handler を待ち続ける
// （Browser.close が届かないまま子が死んだ時・テストが途中で落ちた時）。
func NewServer(t testing.TB, script Script) *Server {
	s := &Server{script: script, holds: make(chan struct{})}
	mux := http.NewServeMux()
	mux.HandleFunc("/json/list", s.handleList)
	mux.HandleFunc("/json/version", s.handleVersion)
	mux.HandleFunc(BrowserPath, s.handleWS)
	mux.HandleFunc(pagePath, s.handleWS)
	mux.HandleFunc("/_fake/hold", s.handleHold)
	s.srv = httptest.NewServer(mux)
	t.Cleanup(func() {
		s.closeHolds()
		s.srv.CloseClientConnections()
		s.mu.Lock()
		for _, c := range s.conns {
			c.Close()
		}
		s.mu.Unlock()
		s.srv.Close()
	})
	return s
}

// Port は偽サーバの番地。
func (s *Server) Port() int { return s.srv.Listener.Addr().(*net.TCPAddr).Port }

// Calls は受けた命令を受けた順に返す。
func (s *Server) Calls() []Call {
	s.mu.Lock()
	defer s.mu.Unlock()
	return append([]Call(nil), s.calls...)
}

// ChromeArgs は偽の Chrome の子が名乗った引数（起動 1 回につき 1 つ）。
func (s *Server) ChromeArgs() [][]string {
	s.mu.Lock()
	defer s.mu.Unlock()
	return append([][]string(nil), s.chromeArgs...)
}

func (s *Server) closeHolds() { s.holdsOnce.Do(func() { close(s.holds) }) }

func (s *Server) hidePage() {
	s.mu.Lock()
	s.noPage = true
	s.mu.Unlock()
}

func (s *Server) handleList(w http.ResponseWriter, r *http.Request) {
	s.mu.Lock()
	noPage := s.noPage
	s.mu.Unlock()
	targets := []map[string]string{}
	if !noPage {
		targets = append(targets, map[string]string{
			"id": "fake", "type": "page", "url": "about:blank",
			"webSocketDebuggerUrl": "ws://" + r.Host + pagePath,
		})
	}
	_ = json.NewEncoder(w).Encode(targets)
}

func (s *Server) handleVersion(w http.ResponseWriter, r *http.Request) {
	_ = json.NewEncoder(w).Encode(map[string]string{
		"Browser":              "FakeChrome/1.0",
		"webSocketDebuggerUrl": "ws://" + r.Host + BrowserPath,
	})
}

// handleHold は偽の Chrome の子がつなぐ口。応答を終えないまま Browser.close か後始末を待つ。
func (s *Server) handleHold(w http.ResponseWriter, r *http.Request) {
	if raw := r.URL.Query().Get("args"); raw != "" {
		var args []string
		if json.Unmarshal([]byte(raw), &args) == nil {
			s.mu.Lock()
			s.chromeArgs = append(s.chromeArgs, args)
			s.mu.Unlock()
		}
	}
	// WhyNot: Connection: close を付ける。付けないと handler が返っても接続が残り、子が EOF を受けられない。
	w.Header().Set("Connection", "close")
	w.WriteHeader(http.StatusOK)
	w.(http.Flusher).Flush()
	select {
	case <-s.holds:
	case <-r.Context().Done():
	}
}

func (s *Server) handleWS(w http.ResponseWriter, r *http.Request) {
	c, err := upgrade(w, r)
	if err != nil {
		return
	}
	s.mu.Lock()
	s.conns = append(s.conns, c.conn)
	s.mu.Unlock()
	defer c.conn.Close()
	for {
		raw, err := c.readText()
		if err != nil {
			return
		}
		var req request
		if json.Unmarshal(raw, &req) != nil {
			return
		}
		s.record(req)
		if !s.answer(c, req) {
			return
		}
	}
}

type request struct {
	ID     int64           `json:"id"`
	Method string          `json:"method"`
	Params json.RawMessage `json:"params"`
}

func (s *Server) record(req request) {
	s.mu.Lock()
	s.calls = append(s.calls, Call{Method: req.Method, Params: req.Params})
	s.mu.Unlock()
}

func (s *Server) answer(c *serverConn, req request) bool {
	events := s.script.Events[req.Method]
	for _, ev := range events {
		if !ev.Blocks {
			continue
		}
		if !sendEvent(c, ev) || !s.waitDialogAnswer(c) {
			return false
		}
	}
	reply := map[string]any{"id": req.ID, "result": s.result(req)}
	if req.Method == "Browser.close" {
		s.closeHolds()
	}
	if !send(c, reply) {
		return false
	}
	for _, ev := range events {
		if !ev.Blocks && !sendEvent(c, ev) {
			return false
		}
	}
	return true
}

// waitDialogAnswer は Page.handleJavaScriptDialog が来るまで、ほかの命令に空の返事をしながら待つ。
func (s *Server) waitDialogAnswer(c *serverConn) bool {
	for {
		raw, err := c.readText()
		if err != nil {
			return false
		}
		var req request
		if json.Unmarshal(raw, &req) != nil {
			return false
		}
		s.record(req)
		if !send(c, map[string]any{"id": req.ID, "result": map[string]any{}}) {
			return false
		}
		if req.Method == "Page.handleJavaScriptDialog" {
			return true
		}
	}
}

func (s *Server) result(req request) any {
	switch req.Method {
	case "Browser.getVersion":
		return map[string]string{"product": "FakeChrome/1.0"}
	case "Page.navigate":
		return map[string]string{"frameId": "fake"}
	case "Runtime.evaluate":
		var p struct {
			Expression string `json:"expression"`
		}
		_ = json.Unmarshal(req.Params, &p)
		return map[string]any{"result": s.evalObject(p.Expression)}
	}
	// WhyNot: 知らない命令は空の result を返す（Page.enable・Emulation.* ・Page.bringToFront など設定の命令が通る）。
	return map[string]any{}
}

func (s *Server) evalObject(expression string) map[string]any {
	var value json.RawMessage
	switch expression {
	case expr.ReadyProbe:
		value = s.readyValue()
	case expr.CaptureExpr:
		value = s.script.Payload
		if len(value) == 0 {
			value = json.RawMessage("null")
		}
	default:
		value = s.script.Eval[expression]
	}
	if len(value) == 0 {
		return map[string]any{"type": "undefined"}
	}
	return map[string]any{"type": "object", "value": value}
}

func (s *Server) readyValue() json.RawMessage {
	switch s.script.Ready.kind {
	case 1:
		return mustJSON(map[string]any{"ready": false, "error": s.script.Ready.msg, "state": "loading"})
	case 2:
		return mustJSON(map[string]any{"ready": false, "error": "", "state": "loading"})
	}
	return mustJSON(map[string]any{"ready": true, "error": "", "state": "complete"})
}

func mustJSON(v any) json.RawMessage {
	b, err := json.Marshal(v)
	if err != nil {
		panic(err)
	}
	return b
}

func send(c *serverConn, v any) bool {
	b, err := json.Marshal(v)
	return err == nil && c.writeText(b) == nil
}

func sendEvent(c *serverConn, ev Event) bool {
	params := ev.Params
	if len(params) == 0 {
		params = json.RawMessage("{}")
	}
	return send(c, map[string]any{"method": ev.Method, "params": params})
}

// Has は受けた命令の中に method があるかを返す（テストの読みやすさのため）。
func Has(calls []Call, method string) bool {
	for _, c := range calls {
		if c.Method == method {
			return true
		}
	}
	return false
}

// Methods は受けた命令のメソッド名だけを順に返す。
func Methods(calls []Call) string {
	names := make([]string, len(calls))
	for i, c := range calls {
		names[i] = c.Method
	}
	return strings.Join(names, ",")
}
