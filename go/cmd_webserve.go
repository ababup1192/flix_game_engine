package main

import (
	"bufio"
	"bytes"
	"crypto/ecdsa"
	"crypto/elliptic"
	"crypto/rand"
	"crypto/subtle"
	"crypto/tls"
	"crypto/x509"
	"crypto/x509/pkix"
	"encoding/json"
	"errors"
	"fmt"
	"io"
	"math/big"
	"net"
	"net/http"
	"net/url"
	"os"
	"path/filepath"
	"strconv"
	"strings"
	"time"
)

const webServeUsage = `使い方:
  fge web-serve <書き出したフォルダ> [--lan] [--tls] [--port <数>] [--out <jsonl>]
      bin/fge export-web --telemetry の書き出しを配り、頁が送る telemetry を JSONL へ書く（スマホで遊んだ様子を開発の機械で読む）
      --lan   0.0.0.0 で待つ（同じ Wi-Fi のスマホから開く。受けるのは私設・ループバックの宛元だけ）。無ければ 127.0.0.1 だけ
      --tls   使い捨ての自己署名の証明書で https にする（http の LAN の IP は secure context でなく WebGPU が使えない。端末は警告を 1 回許す）
      --out   記録の置き場（既定は書き出したフォルダの隣の <フォルダ>.telemetry.jsonl。64 MB を超えたら次のファイル）
  fge web-serve push [--port <数>] [--sid <頁>] [--wait <秒>] [--ttl <秒>] '<命令の JSON>'
      実機の頁へ命令を置く。--wait は結果の行が来るまで待って、そのまま出す。sid を省くと最後に hello した頁
      例: push --wait 30 '{"op":"rd","raw":"GET /state"}'   push --wait 20 '{"op":"measure","seconds":8}'
  fge web-serve tail [--port <数>] [--k sample|result|error|hello|startup…] [--json]
      流れてくる記録を 1 行ずつ出す（--k で種類を絞る。startup は数行の要約にする・--json で生の JSON のまま）
  起動した web-serve は <記録>.server.json に口を書く。push・tail はそれを探す（見つからなければ --port）`

// webServeAlphabet は鍵の字（頁の旗の読み手が語を小文字にして読むので、小文字と数字だけ）。
const webServeAlphabet = "abcdefghijklmnopqrstuvwxyz0123456789"

func init() {
	register("web-serve",
		"実機の頁（export-web --telemetry の書き出し）を配り、頁が流す fps・CPU・誤りを JSONL へ受け、命令を置く (docs/live-device.md)",
		func(out, errOut *strings.Builder, rest []string, _ bool) int {
			if len(rest) > 0 {
				switch rest[0] {
				case "push":
					return cmdWebServePush(out, errOut, rest[1:])
				case "tail":
					return cmdWebServeTail(errOut, rest[1:])
				}
			}
			return cmdWebServe(errOut, rest)
		})
}

type webServeOptions struct {
	dir, out string
	lan, tls bool
	port     int
}

func parseWebServeArgs(args []string) (webServeOptions, error) {
	var o webServeOptions
	for i := 0; i < len(args); i++ {
		switch a := args[i]; a {
		case "--lan":
			o.lan = true
		case "--tls":
			o.tls = true
		case "--port", "--out":
			if i+1 >= len(args) {
				return o, fmt.Errorf("%s の値がありません", a)
			}
			i++
			if a == "--out" {
				o.out = args[i]
				continue
			}
			n, err := strconv.Atoi(args[i])
			if err != nil || n < 0 || n > 65535 {
				return o, fmt.Errorf("--port は 0〜65535: %q", args[i])
			}
			o.port = n
		default:
			if strings.HasPrefix(a, "--") || o.dir != "" {
				return o, fmt.Errorf("知らない引数: %s", a)
			}
			o.dir = a
		}
	}
	if o.dir == "" {
		return o, errors.New("書き出したフォルダを渡してください")
	}
	return o, nil
}

// webServeKey は起動ごとの使い捨ての鍵（[a-z0-9] の 24 字）。
func webServeKey() (string, error) {
	out := make([]byte, 24)
	for i := range out {
		n, err := rand.Int(rand.Reader, big.NewInt(int64(len(webServeAlphabet))))
		if err != nil {
			return "", err
		}
		out[i] = webServeAlphabet[n.Int64()]
	}
	return string(out), nil
}

func cmdWebServe(errOut *strings.Builder, args []string) int {
	o, err := parseWebServeArgs(args)
	if err != nil {
		fmt.Fprintf(errOut, "web-serve: %v\n%s\n", err, webServeUsage)
		return 2
	}
	dir, err := filepath.Abs(o.dir)
	if err != nil {
		fmt.Fprintf(errOut, "web-serve: %v\n", err)
		return 2
	}
	if _, err := os.Stat(filepath.Join(dir, "index.html")); err != nil {
		fmt.Fprintf(errOut, "web-serve: %s に index.html が無い（bin/fge export-web --telemetry の出力のフォルダを渡す）\n", dir)
		return 2
	}
	if b, err := loadWebBundle(dir); err == nil && !b.Telemetry {
		fmt.Fprintln(os.Stderr, "[web-serve] 注意: この書き出しは --telemetry ではない（頁は telemetry を送らない）。bin/fge export-web --telemetry で書き出す")
	}
	if o.out == "" {
		o.out = strings.TrimRight(dir, "/") + ".telemetry.jsonl"
	}
	key, err := webServeKey()
	if err != nil {
		fmt.Fprintf(errOut, "web-serve: 鍵を作れない: %v\n", err)
		return 1
	}
	jw, err := newJSONLWriter(o.out, webServeMaxFile)
	if err != nil {
		fmt.Fprintf(errOut, "web-serve: %v\n", err)
		return 1
	}
	defer jw.close()
	host := "127.0.0.1"
	if o.lan {
		host = "0.0.0.0"
	}
	ln, err := net.Listen("tcp", net.JoinHostPort(host, strconv.Itoa(o.port)))
	if err != nil {
		fmt.Fprintf(errOut, "web-serve: %v\n", err)
		return 1
	}
	s := newTelemetryServer(key, jw, os.Stdout)
	srv := &http.Server{Handler: s.handler(dir), ReadHeaderTimeout: 10 * time.Second}
	scheme := "http"
	if o.tls {
		cert, err := selfSignedCert(lanAddrs())
		if err != nil {
			fmt.Fprintf(errOut, "web-serve: 証明書を作れない: %v\n", err)
			return 1
		}
		srv.TLSConfig = &tls.Config{Certificates: []tls.Certificate{cert}}
		ln = tls.NewListener(ln, srv.TLSConfig)
		scheme = "https"
	}
	_, port, _ := net.SplitHostPort(ln.Addr().String())
	infoPath := strings.TrimSuffix(o.out, ".jsonl") + ".server.json"
	if raw, err := json.Marshal(map[string]any{"port": port, "scheme": scheme, "pid": os.Getpid(), "out": o.out, "dir": dir}); err == nil {
		os.WriteFile(infoPath, raw, 0o644)
		defer os.Remove(infoPath)
	}
	go func() {
		for range time.Tick(time.Second) {
			s.expire()
		}
	}()
	pageQuery := "/index.html?fge=telemetry:" + key
	fmt.Fprintf(os.Stderr, "[web-serve] %s を配る / 記録 %s\n", dir, o.out)
	fmt.Fprintf(os.Stderr, "  この機械:   %s://127.0.0.1:%s%s\n", scheme, port, pageQuery)
	if o.lan {
		ips := lanAddrs()
		for _, ip := range ips {
			fmt.Fprintf(os.Stderr, "  同じ Wi-Fi: %s://%s:%s%s\n", scheme, ip, port, pageQuery)
		}
		if len(ips) > 0 {
			fmt.Fprintln(os.Stderr, qrText(fmt.Sprintf("%s://%s:%s%s", scheme, ips[0], port, pageQuery)))
			fmt.Fprintf(os.Stderr, "  （QR は %s の URL。スマホのカメラで読む）\n", ips[0])
		}
		if !o.tls {
			fmt.Fprintln(os.Stderr, "  注意: http の LAN の IP は secure context でない（WebGPU は使えず WebGL2 で動く）。確かめるなら --tls")
		} else {
			fmt.Fprintln(os.Stderr, "  注意: --tls は自己署名。端末のブラウザの警告を 1 回許す")
		}
		fmt.Fprintln(os.Stderr, "  OS: macOS は 0.0.0.0 で待つと受けの許可の窓が出る・Windows は Defender のファイアウォールが「パブリック」の網で止める")
	}
	fmt.Fprintf(os.Stderr, "  命令: bin/fge web-serve push --wait 30 '{\"op\":\"rd\",\"raw\":\"GET /state\"}'   流れ: bin/fge web-serve tail\n")
	if err := srv.Serve(ln); err != nil && err != http.ErrServerClosed {
		fmt.Fprintf(errOut, "web-serve: %v\n", err)
		return 1
	}
	return 0
}

// handler は静的な頁と、鍵の要る /telemetry・/command と、機械の CLI だけの口を 1 つの mux にする。
// 外から来る要求は全部 Host が IP の字か localhost・宛元が LAN の端末の時だけ受ける（DNS rebinding・外の回線を断る）。
func (s *telemetryServer) handler(dir string) http.Handler {
	mux := http.NewServeMux()
	// WhyNot: 配る頁に cache を許さない — 書き出し直した頁を端末が古いまま遊ぶと、計った数が前の版の物になる。
	files := staticDirHandler(dir)
	mux.Handle("/", http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		w.Header().Set("Cache-Control", "no-store")
		files.ServeHTTP(w, r)
	}))
	mux.HandleFunc("/telemetry", s.handleTelemetry)
	mux.HandleFunc("/command", s.handleCommand)
	mux.HandleFunc("/command/ack", s.handleAck)
	mux.HandleFunc("/command/push", s.handlePush)
	mux.HandleFunc("/command/result", s.handleResult)
	mux.HandleFunc("/tail", s.handleTail)
	return http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		if !webServeHostOK(r.Host) || !webServeClientIPOK(r.RemoteAddr) {
			http.Error(w, "forbidden", http.StatusForbidden)
			return
		}
		mux.ServeHTTP(w, r)
	})
}

// keyOK は URL のクエリの鍵が合うか（sendBeacon はヘッダを付けられないので、鍵は URL に載せる）。
func (s *telemetryServer) keyOK(r *http.Request) bool {
	return subtle.ConstantTimeCompare([]byte(r.URL.Query().Get("k")), []byte(s.key)) == 1
}

func (s *telemetryServer) handleTelemetry(w http.ResponseWriter, r *http.Request) {
	if r.Method != http.MethodPost || !s.keyOK(r) {
		http.Error(w, "forbidden", http.StatusForbidden)
		return
	}
	body, err := io.ReadAll(http.MaxBytesReader(w, r.Body, webServeMaxBody))
	if err != nil {
		http.Error(w, "too large", http.StatusRequestEntityTooLarge)
		return
	}
	host, _, _ := net.SplitHostPort(r.RemoteAddr)
	s.ingest(body, host)
	w.WriteHeader(http.StatusNoContent)
}

func (s *telemetryServer) handleCommand(w http.ResponseWriter, r *http.Request) {
	sid := r.URL.Query().Get("sid")
	if r.Method != http.MethodGet || !s.keyOK(r) || !webServeSidRe.MatchString(sid) {
		http.Error(w, "forbidden", http.StatusForbidden)
		return
	}
	host, _, _ := net.SplitHostPort(r.RemoteAddr)
	s.mu.Lock()
	p := s.page(sid)
	p.lastPoll, p.hidden, p.ip = s.now(), r.URL.Query().Get("hidden") == "1", host
	s.requeueUnacked(sid)
	s.wake()
	s.mu.Unlock()
	deadline := time.After(s.pollWait)
	for {
		s.mu.Lock()
		c := s.nextFor(sid)
		ch := s.changed
		if c != nil {
			c.state, c.holder = cmdInflight, sid
			raw := c.raw
			s.mu.Unlock()
			w.Header().Set("Content-Type", "application/json")
			w.Write(raw)
			return
		}
		s.mu.Unlock()
		select {
		case <-ch:
		case <-deadline:
			w.WriteHeader(http.StatusNoContent)
			return
		case <-r.Context().Done():
			return
		}
	}
}

func (s *telemetryServer) handleAck(w http.ResponseWriter, r *http.Request) {
	sid := r.URL.Query().Get("sid")
	id, err := strconv.ParseInt(r.URL.Query().Get("id"), 10, 64)
	if r.Method != http.MethodPost || !s.keyOK(r) || !webServeSidRe.MatchString(sid) || err != nil {
		http.Error(w, "forbidden", http.StatusForbidden)
		return
	}
	s.ack(sid, id)
	w.WriteHeader(http.StatusNoContent)
}

// handlePush は機械の CLI が命令を置く口。ループバックの宛元・Content-Type が application/json・Origin ヘッダ無しの時だけ
// （開発の機械のブラウザで開いた別のサイトから、simple request で命令を置かれない。CLI は Origin を付けない）。
func (s *telemetryServer) handlePush(w http.ResponseWriter, r *http.Request) {
	if r.Method != http.MethodPost || !webServeLoopbackCLI(r) || !webServeJSONContent(r) {
		http.Error(w, "forbidden", http.StatusForbidden)
		return
	}
	body, err := io.ReadAll(http.MaxBytesReader(w, r.Body, webServeMaxPush))
	if err != nil {
		http.Error(w, "too large", http.StatusRequestEntityTooLarge)
		return
	}
	ttl := time.Duration(webServeDefaultTTL) * time.Second
	if v := r.URL.Query().Get("ttl"); v != "" {
		n, err := strconv.Atoi(v)
		if err != nil || n <= 0 || n > webServeMaxTTL {
			http.Error(w, "ttl は 1〜86400 秒", http.StatusBadRequest)
			return
		}
		ttl = time.Duration(n) * time.Second
	}
	id, err := s.push(body, r.URL.Query().Get("sid"), ttl)
	if err != nil {
		http.Error(w, err.Error(), http.StatusBadRequest)
		return
	}
	fmt.Fprintf(w, "{\"id\":%d}\n", id)
}

// handleResult は結果の行を返す（wait 秒まで待つ。来なければ 202）。
func (s *telemetryServer) handleResult(w http.ResponseWriter, r *http.Request) {
	if r.Method != http.MethodGet || !webServeLoopbackCLI(r) {
		http.Error(w, "forbidden", http.StatusForbidden)
		return
	}
	id, err := strconv.ParseInt(r.URL.Query().Get("id"), 10, 64)
	if err != nil {
		http.Error(w, "id が要る", http.StatusBadRequest)
		return
	}
	wait, _ := strconv.Atoi(r.URL.Query().Get("wait"))
	deadline := time.After(time.Duration(wait) * time.Second)
	for {
		s.mu.Lock()
		raw, ok := s.results[id]
		ch := s.changed
		s.mu.Unlock()
		if ok {
			w.Header().Set("Content-Type", "application/json")
			w.Write(append(append([]byte{}, raw...), '\n'))
			return
		}
		select {
		case <-ch:
		case <-deadline:
			w.WriteHeader(http.StatusAccepted)
			fmt.Fprintf(w, "{\"id\":%d,\"pending\":true}\n", id)
			return
		case <-r.Context().Done():
			return
		}
	}
}

// handleTail は記録を 1 行ずつ流す（CLI の tail）。
func (s *telemetryServer) handleTail(w http.ResponseWriter, r *http.Request) {
	if r.Method != http.MethodGet || !webServeLoopbackCLI(r) {
		http.Error(w, "forbidden", http.StatusForbidden)
		return
	}
	fl, ok := w.(http.Flusher)
	if !ok {
		http.Error(w, "flush できない", http.StatusInternalServerError)
		return
	}
	ch := make(chan []byte, 256)
	s.mu.Lock()
	s.watchers[ch] = r.URL.Query().Get("k")
	s.mu.Unlock()
	defer func() { s.mu.Lock(); delete(s.watchers, ch); s.mu.Unlock() }()
	w.Header().Set("Content-Type", "application/x-ndjson")
	w.WriteHeader(http.StatusOK)
	fl.Flush()
	for {
		select {
		case raw := <-ch:
			w.Write(append(raw, '\n'))
			fl.Flush()
		case <-r.Context().Done():
			return
		}
	}
}

// telemetryOneLine は記録 1 件を、端末で流し読みする 1 行にする。
func telemetryOneLine(rec map[string]any) string {
	str := func(k string) string { v, _ := rec[k].(string); return v }
	sid := str("sid")
	switch kind := str("k"); kind {
	case "sample":
		line := fmt.Sprintf("[%s] %v fps  %s", sid, rec["fps"], str("backend"))
		if cpu, ok := rec["cpu"].(map[string]any); ok {
			line += fmt.Sprintf("  cpu %v/%v ms", cpu["median"], cpu["max"])
		}
		if w, ok := rec["wasm"].(map[string]any); ok {
			line += fmt.Sprintf("  frame %v  %v", w["frame"], w["status"])
		}
		if h, _ := rec["hidden"].(bool); h {
			line += "  (hidden)"
		}
		if e, ok := rec["errors"].([]any); ok {
			line += fmt.Sprintf("  ERRORS %d", len(e))
		}
		return line
	case "hello":
		return fmt.Sprintf("[%s] hello %s  gl=%s", sid, str("ua"), str("gl"))
	case "startup":
		return fmt.Sprintf("[%s] startup(%s) %s  %s", sid, str("why"), str("backend"), startupTotalsLine(rec))
	case "result":
		return fmt.Sprintf("[%s] result id=%v ok=%v %s", sid, rec["id"], rec["ok"], str("error"))
	default:
		return fmt.Sprintf("[%s] %s", sid, kind)
	}
}

// ── CLI（push・tail） ──

// webServeInfo は起動した web-serve が書いた口の記録。
type webServeInfo struct {
	Port   string `json:"port"`
	Scheme string `json:"scheme"`
	Out    string `json:"out"`
}

// findWebServe は push・tail の相手を探す（--port があればそれ・無ければ cwd と build/ の *.server.json の新しい物）。
func findWebServe(port string) (webServeInfo, error) {
	if port != "" {
		return webServeInfo{Port: port, Scheme: "http"}, nil
	}
	var best string
	var bestTime time.Time
	for _, pattern := range []string{"*.telemetry.server.json", filepath.Join("build", "*.telemetry.server.json")} {
		matches, _ := filepath.Glob(pattern)
		for _, m := range matches {
			if st, err := os.Stat(m); err == nil && st.ModTime().After(bestTime) {
				best, bestTime = m, st.ModTime()
			}
		}
	}
	if best == "" {
		return webServeInfo{}, errors.New("動いている web-serve が見つからない（cwd か build/ の *.telemetry.server.json）。--port <数> で渡す")
	}
	raw, err := os.ReadFile(best)
	if err != nil {
		return webServeInfo{}, err
	}
	var info webServeInfo
	if err := json.Unmarshal(raw, &info); err != nil || info.Port == "" {
		return webServeInfo{}, fmt.Errorf("%s を読めない", best)
	}
	return info, nil
}

func (i webServeInfo) url(path string) string {
	scheme := i.Scheme
	if scheme == "" {
		scheme = "http"
	}
	return scheme + "://127.0.0.1:" + i.Port + path
}

// webServeClient は自己署名（--tls）の 127.0.0.1 へ繋ぐ client。Origin は付けない。
func webServeClient(timeout time.Duration) *http.Client {
	return &http.Client{Timeout: timeout, Transport: &http.Transport{TLSClientConfig: &tls.Config{InsecureSkipVerify: true}}}
}

func cmdWebServePush(out, errOut *strings.Builder, args []string) int {
	port, sid, wait, ttl, body := "", "", 0, 0, ""
	for i := 0; i < len(args); i++ {
		a := args[i]
		switch a {
		case "--port", "--sid", "--wait", "--ttl":
			if i+1 >= len(args) {
				fmt.Fprintf(errOut, "%s の値がありません\n", a)
				return 2
			}
			i++
			switch a {
			case "--port":
				port = args[i]
			case "--sid":
				sid = args[i]
			default:
				n, err := strconv.Atoi(args[i])
				if err != nil || n < 0 {
					fmt.Fprintf(errOut, "%s は 0 以上の秒: %q\n", a, args[i])
					return 2
				}
				if a == "--wait" {
					wait = n
				} else {
					ttl = n
				}
			}
		default:
			if body != "" {
				fmt.Fprintf(errOut, "命令の JSON は 1 つだけ: %s\n", a)
				return 2
			}
			body = a
		}
	}
	if body == "" {
		fmt.Fprintln(errOut, "命令の JSON を渡してください\n"+webServeUsage)
		return 2
	}
	info, err := findWebServe(port)
	if err != nil {
		fmt.Fprintf(errOut, "web-serve push: %v\n", err)
		return 2
	}
	q := url.Values{}
	if sid != "" {
		q.Set("sid", sid)
	}
	if ttl > 0 {
		q.Set("ttl", strconv.Itoa(ttl))
	}
	pushURL := info.url("/command/push")
	if len(q) > 0 {
		pushURL += "?" + q.Encode()
	}
	resp, err := webServeClient(15*time.Second).Post(pushURL, "application/json", bytes.NewReader([]byte(body)))
	if err != nil {
		fmt.Fprintf(errOut, "web-serve push: %v\n", err)
		return 1
	}
	defer resp.Body.Close()
	data, _ := io.ReadAll(resp.Body)
	if resp.StatusCode != http.StatusOK {
		fmt.Fprintf(errOut, "web-serve push: %d %s\n", resp.StatusCode, strings.TrimSpace(string(data)))
		return 1
	}
	var pushed struct {
		ID int64 `json:"id"`
	}
	if json.Unmarshal(data, &pushed) != nil {
		fmt.Fprintf(errOut, "web-serve push: 答えを読めない: %s\n", data)
		return 1
	}
	if wait == 0 {
		out.Write(data)
		return 0
	}
	res, err := webServeClient(time.Duration(wait+10) * time.Second).Get(info.url(fmt.Sprintf("/command/result?id=%d&wait=%d", pushed.ID, wait)))
	if err != nil {
		fmt.Fprintf(errOut, "web-serve push: 結果を取れない: %v\n", err)
		return 1
	}
	defer res.Body.Close()
	line, _ := io.ReadAll(res.Body)
	out.Write(line)
	if res.StatusCode != http.StatusOK {
		fmt.Fprintf(errOut, "web-serve push: %d 秒待ったが結果が来ない（頁が裏か止まっている・命令は期限まで行列に残る）\n", wait)
		return 1
	}
	var result struct {
		OK bool `json:"ok"`
	}
	if json.Unmarshal(line, &result) != nil || !result.OK {
		return 1
	}
	return 0
}

func cmdWebServeTail(errOut *strings.Builder, args []string) int {
	port, kind, raw := "", "", false
	for i := 0; i < len(args); i++ {
		switch a := args[i]; a {
		case "--json":
			raw = true
		case "--port", "--k":
			if i+1 >= len(args) {
				fmt.Fprintf(errOut, "%s の値がありません\n", a)
				return 2
			}
			i++
			if a == "--port" {
				port = args[i]
			} else {
				kind = args[i]
			}
		default:
			fmt.Fprintf(errOut, "知らない引数: %s\n", a)
			return 2
		}
	}
	info, err := findWebServe(port)
	if err != nil {
		fmt.Fprintf(errOut, "web-serve tail: %v\n", err)
		return 2
	}
	path := "/tail"
	if kind != "" {
		path += "?k=" + url.QueryEscape(kind)
	}
	resp, err := webServeClient(0).Get(info.url(path))
	if err != nil {
		fmt.Fprintf(errOut, "web-serve tail: %v\n", err)
		return 1
	}
	defer resp.Body.Close()
	if resp.StatusCode != http.StatusOK {
		fmt.Fprintf(errOut, "web-serve tail: %d\n", resp.StatusCode)
		return 1
	}
	// 流れは長く続くので、行ごとにその場で書く（out にためない）。startup の行だけは数行の要約にする（--json で生のまま）。
	sc := bufio.NewScanner(resp.Body)
	sc.Buffer(make([]byte, 0, 64*1024), 256*1024)
	for sc.Scan() {
		line := sc.Bytes()
		var rec map[string]any
		if !raw && json.Unmarshal(line, &rec) == nil && rec["k"] == "startup" {
			fmt.Fprintln(os.Stdout, startupReport(rec))
			continue
		}
		os.Stdout.Write(append(append([]byte{}, line...), '\n'))
	}
	return 0
}

// lanAddrs はこの機械の私設の IPv4（Wi-Fi・有線）。
func lanAddrs() []string {
	var out []string
	addrs, _ := net.InterfaceAddrs()
	for _, a := range addrs {
		if n, ok := a.(*net.IPNet); ok && n.IP.To4() != nil && n.IP.IsPrivate() {
			out = append(out, n.IP.String())
		}
	}
	return out
}

// selfSignedCert は localhost と LAN の IP を持つ使い捨ての自己署名の証明書（頁を secure context にするだけ。端末は警告を 1 度許す）。
func selfSignedCert(ips []string) (tls.Certificate, error) {
	key, err := ecdsa.GenerateKey(elliptic.P256(), rand.Reader)
	if err != nil {
		return tls.Certificate{}, err
	}
	tpl := &x509.Certificate{
		SerialNumber: big.NewInt(time.Now().UnixNano()), Subject: pkix.Name{CommonName: "fge web-serve"},
		NotBefore: time.Now().Add(-time.Hour), NotAfter: time.Now().Add(7 * 24 * time.Hour),
		KeyUsage: x509.KeyUsageDigitalSignature, ExtKeyUsage: []x509.ExtKeyUsage{x509.ExtKeyUsageServerAuth},
		DNSNames: []string{"localhost"}, IPAddresses: []net.IP{net.ParseIP("127.0.0.1")},
	}
	for _, ip := range ips {
		tpl.IPAddresses = append(tpl.IPAddresses, net.ParseIP(ip))
	}
	der, err := x509.CreateCertificate(rand.Reader, tpl, tpl, &key.PublicKey, key)
	if err != nil {
		return tls.Certificate{}, err
	}
	return tls.Certificate{Certificate: [][]byte{der}, PrivateKey: key}, nil
}
