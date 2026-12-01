package main

import (
	"bufio"
	"encoding/json"
	"fmt"
	"io"
	"net"
	"net/http"
	"os"
	"path/filepath"
	"regexp"
	"strings"
	"sync"
	"time"
)

// bin/fge web-serve の受け手の状態。頁（fge-telemetry.js）との約束は docs/live-device.md。
//
// WhyNot: 命令を頁に渡した時点で消さない — 画面を消した端末の頁は JS が止まり、止まった頁の長い待ちに渡した命令は失われる（実機 T0）。
// 頁が受け取ったと返す（ack）まで行列に残し、ack の無いまま次の待ちが来たら戻して渡し直す。頁は同じ id を 1 度しか実行しない。

const (
	webServeMaxFile    = 64 << 20  // JSONL 1 本の上限（超えたら新しいファイルへ）
	webServeMaxBody    = 256 << 10 // 頁の POST 1 回の上限
	webServeMaxLine    = 32 << 10  // 1 行の上限
	webServeMaxPush    = 64 << 10  // 命令 1 件の上限
	webServeDefaultTTL = 10 * 60   // 命令の期限（秒）
	webServeMaxTTL     = 24 * 3600
	webServeResultKeep = 1000
)

var webServeSidRe = regexp.MustCompile(`^[a-z0-9]{1,32}$`)

// webServeOps は機械が置ける命令（頁の fge-telemetry.js が知っている物だけ。eval の類は置かない）。
var webServeOps = map[string]bool{"rd": true, "keys": true, "measure": true, "reload": true, "startup": true}

// jsonlWriter は 1 行 1 件の JSONL を書き、上限を超えたら次のファイル（<名前>.1.jsonl …）へ移る。
type jsonlWriter struct {
	base string
	max  int64
	idx  int
	f    *os.File
	w    *bufio.Writer
	size int64
}

func newJSONLWriter(base string, max int64) (*jsonlWriter, error) {
	j := &jsonlWriter{base: base, max: max}
	return j, j.open()
}

func (j *jsonlWriter) path() string {
	if j.idx == 0 {
		return j.base
	}
	ext := filepath.Ext(j.base)
	return strings.TrimSuffix(j.base, ext) + fmt.Sprintf(".%d", j.idx) + ext
}

func (j *jsonlWriter) open() error {
	if err := os.MkdirAll(filepath.Dir(j.base), 0o755); err != nil {
		return err
	}
	f, err := os.OpenFile(j.path(), os.O_CREATE|os.O_WRONLY|os.O_APPEND, 0o644)
	if err != nil {
		return err
	}
	st, _ := f.Stat()
	j.f, j.w, j.size = f, bufio.NewWriter(f), 0
	if st != nil {
		j.size = st.Size()
	}
	return nil
}

// writeLine は 1 行を書く（改行は足す）。
func (j *jsonlWriter) writeLine(line []byte) error {
	if j.size > 0 && j.size+int64(len(line))+1 > j.max {
		j.w.Flush()
		j.f.Close()
		j.idx++
		if err := j.open(); err != nil {
			return err
		}
	}
	j.w.Write(line)
	j.w.WriteByte('\n')
	j.size += int64(len(line)) + 1
	return j.w.Flush()
}

func (j *jsonlWriter) close() { j.w.Flush(); j.f.Close() }

type cmdState int

const (
	cmdQueued cmdState = iota
	cmdInflight
)

type webCommand struct {
	id       int64
	sid      string // 宛先（空なら最後に hello した頁）
	raw      []byte // 頁へ渡す JSON（id 入り）
	pushedAt time.Time
	ttl      time.Duration
	state    cmdState
	holder   string // inflight の間、渡した頁
}

type webPage struct {
	lastPoll time.Time
	hidden   bool
	ip       string
}

// telemetryServer は受け手の状態（記録・命令の行列・結果）。
type telemetryServer struct {
	key      string
	pollWait time.Duration
	now      func() time.Time

	mu        sync.Mutex
	out       *jsonlWriter
	tail      io.Writer
	nextID    int64
	cmds      []*webCommand
	pages     map[string]*webPage
	lastHello string
	results   map[int64][]byte
	order     []int64
	changed   chan struct{}
	watchers  map[chan []byte]string // /tail の購読（値は絞る k。空なら全部）
}

func newTelemetryServer(key string, out *jsonlWriter, tail io.Writer) *telemetryServer {
	return &telemetryServer{key: key, pollWait: 20 * time.Second, now: time.Now, out: out, tail: tail,
		pages: map[string]*webPage{}, results: map[int64][]byte{}, changed: make(chan struct{}), watchers: map[chan []byte]string{}}
}

// wake は待っている /command と /command/result を起こす（呼ぶ側は mu を持つ）。
func (s *telemetryServer) wake() {
	close(s.changed)
	s.changed = make(chan struct{})
}

// record は 1 件を JSONL へ書き、端末へ 1 行を出し、/tail の購読へ流す（呼ぶ側は mu を持つ）。
func (s *telemetryServer) record(rec map[string]any) {
	raw, err := json.Marshal(rec)
	if err != nil {
		return
	}
	if err := s.out.writeLine(raw); err != nil {
		fmt.Fprintf(os.Stderr, "[web-serve] 記録を書けない: %v\n", err)
	}
	if s.tail != nil {
		fmt.Fprintln(s.tail, telemetryOneLine(rec))
	}
	kind, _ := rec["k"].(string)
	for ch, want := range s.watchers {
		if want == "" || want == kind {
			select {
			case ch <- raw:
			default: // 読みの遅い購読で全体を止めない
			}
		}
	}
}

// ingest は頁の POST の本文（1 行 1 件の JSON）を受ける。
func (s *telemetryServer) ingest(body []byte, ip string) {
	now := s.now().Format(time.RFC3339Nano)
	s.mu.Lock()
	defer s.mu.Unlock()
	for _, line := range strings.Split(string(body), "\n") {
		if strings.TrimSpace(line) == "" {
			continue
		}
		if len(line) > webServeMaxLine {
			s.record(map[string]any{"k": "dropped", "why": "line too long", "bytes": len(line), "recv": now, "ip": ip})
			continue
		}
		var rec map[string]any
		if json.Unmarshal([]byte(line), &rec) != nil {
			continue
		}
		rec["recv"], rec["ip"] = now, ip
		sid, _ := rec["sid"].(string)
		switch rec["k"] {
		case "hello":
			if webServeSidRe.MatchString(sid) {
				s.lastHello = sid
				s.page(sid).ip = ip
				s.wake()
			}
		case "result":
			if id, ok := rec["id"].(float64); ok {
				s.storeResult(int64(id), mustJSON(rec))
			}
		}
		s.record(rec)
	}
}

func (s *telemetryServer) page(sid string) *webPage {
	p := s.pages[sid]
	if p == nil {
		p = &webPage{}
		s.pages[sid] = p
	}
	return p
}

func mustJSON(v any) []byte {
	raw, _ := json.Marshal(v)
	return raw
}

func (s *telemetryServer) storeResult(id int64, raw []byte) {
	if _, dup := s.results[id]; !dup {
		s.order = append(s.order, id)
		if len(s.order) > webServeResultKeep {
			delete(s.results, s.order[0])
			s.order = s.order[1:]
		}
	}
	s.results[id] = raw
	// 結果が来た命令は行列から外す（ack の前に結果が来る頁でも残らない）。
	s.dropCommand(id)
	s.wake()
}

func (s *telemetryServer) dropCommand(id int64) {
	for i, c := range s.cmds {
		if c.id == id {
			s.cmds = append(s.cmds[:i], s.cmds[i+1:]...)
			return
		}
	}
}

// push は命令を行列へ置いて id を返す（op が許す物でなければ誤り）。
func (s *telemetryServer) push(body []byte, sid string, ttl time.Duration) (int64, error) {
	var cmd map[string]any
	if err := json.Unmarshal(body, &cmd); err != nil || cmd == nil {
		return 0, fmt.Errorf("JSON のオブジェクトを渡す")
	}
	op, _ := cmd["op"].(string)
	if !webServeOps[op] {
		return 0, fmt.Errorf("op は rd・keys・measure・reload のどれか（%q は置けない）", op)
	}
	if sid != "" && !webServeSidRe.MatchString(sid) {
		return 0, fmt.Errorf("sid は [a-z0-9] の字")
	}
	s.mu.Lock()
	defer s.mu.Unlock()
	s.nextID++
	cmd["id"] = s.nextID
	delete(cmd, "sid")
	s.cmds = append(s.cmds, &webCommand{id: s.nextID, sid: sid, raw: mustJSON(cmd), pushedAt: s.now(), ttl: ttl})
	s.wake()
	return s.nextID, nil
}

// nextFor は頁 sid へ渡せる最初の命令（呼ぶ側は mu を持つ）。sid を持たない命令は最後に hello した頁へ。
func (s *telemetryServer) nextFor(sid string) *webCommand {
	for _, c := range s.cmds {
		if c.state != cmdQueued {
			continue
		}
		if c.sid == sid || (c.sid == "" && sid == s.lastHello) {
			return c
		}
	}
	return nil
}

// requeueUnacked は頁 sid へ渡して ack の無いままの命令を戻す（頁が次の待ちを始めた = 前の待ちは終わった）。
func (s *telemetryServer) requeueUnacked(sid string) {
	for _, c := range s.cmds {
		if c.state == cmdInflight && c.holder == sid {
			c.state = cmdQueued
			c.holder = ""
		}
	}
}

// ack は頁が受け取った命令を行列から外す。
func (s *telemetryServer) ack(sid string, id int64) bool {
	s.mu.Lock()
	defer s.mu.Unlock()
	for _, c := range s.cmds {
		if c.id == id && c.state == cmdInflight && c.holder == sid {
			s.dropCommand(id)
			s.record(map[string]any{"k": "ack", "id": id, "sid": sid, "recv": s.now().Format(time.RFC3339Nano)})
			return true
		}
	}
	return false
}

// expire は期限の過ぎた命令（頁が受け取らなかった物）を、ok:false の結果にして外す。
func (s *telemetryServer) expire() {
	s.mu.Lock()
	defer s.mu.Unlock()
	now := s.now()
	keep := s.cmds[:0]
	for _, c := range s.cmds {
		if now.Sub(c.pushedAt) < c.ttl {
			keep = append(keep, c)
			continue
		}
		rec := map[string]any{"k": "result", "id": c.id, "ok": false, "error": "expired", "src": "server", "recv": now.Format(time.RFC3339Nano)}
		if c.sid != "" {
			rec["sid"] = c.sid
		}
		s.results[c.id] = mustJSON(rec)
		s.order = append(s.order, c.id)
		s.record(rec)
	}
	s.cmds = keep
	for len(s.order) > webServeResultKeep {
		delete(s.results, s.order[0])
		s.order = s.order[1:]
	}
	s.wake()
}

// webServeClientIPOK は宛元が LAN の端末（私設・リンクローカル・ループバック）か。
func webServeClientIPOK(remote string) bool {
	host, _, err := net.SplitHostPort(remote)
	if err != nil {
		return false
	}
	ip := net.ParseIP(host)
	return ip != nil && (ip.IsLoopback() || ip.IsPrivate() || ip.IsLinkLocalUnicast())
}

// webServeHostOK は Host ヘッダが IP の字か localhost か（DNS rebinding で別の名前から呼ばれた時に断る）。
func webServeHostOK(hostHeader string) bool {
	host := hostHeader
	if h, _, err := net.SplitHostPort(hostHeader); err == nil {
		host = h
	}
	host = strings.Trim(host, "[]")
	return host == "localhost" || net.ParseIP(host) != nil
}

// webServeLoopbackCLI は機械の CLI（push・result・tail）からの要求か: ループバックの宛元・Origin なし。
func webServeLoopbackCLI(r *http.Request) bool {
	host, _, err := net.SplitHostPort(r.RemoteAddr)
	if err != nil {
		return false
	}
	ip := net.ParseIP(host)
	return ip != nil && ip.IsLoopback() && r.Header.Get("Origin") == ""
}

func webServeJSONContent(r *http.Request) bool {
	ct := r.Header.Get("Content-Type")
	media, _, _ := strings.Cut(ct, ";")
	return strings.EqualFold(strings.TrimSpace(media), "application/json")
}
