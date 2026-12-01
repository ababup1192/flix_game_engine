package main

import (
	"bytes"
	"encoding/json"
	"io"
	"net/http"
	"net/http/httptest"
	"os"
	"path/filepath"
	"strconv"
	"strings"
	"testing"
	"time"
)

const testServeKey = "k3j9x0a7q2m4z8w1"

// newTestServe は web-serve の受け手を httptest で立てる（記録は一時フォルダの JSONL）。
func newTestServe(t *testing.T) (*telemetryServer, *httptest.Server, string) {
	t.Helper()
	dir := t.TempDir()
	if err := os.WriteFile(filepath.Join(dir, "index.html"), []byte("<html>page</html>"), 0o644); err != nil {
		t.Fatal(err)
	}
	jw, err := newJSONLWriter(filepath.Join(dir, "out.jsonl"), webServeMaxFile)
	if err != nil {
		t.Fatal(err)
	}
	t.Cleanup(jw.close)
	s := newTelemetryServer(testServeKey, jw, io.Discard)
	s.pollWait = 300 * time.Millisecond
	ts := httptest.NewServer(s.handler(dir))
	t.Cleanup(ts.Close)
	return s, ts, filepath.Join(dir, "out.jsonl")
}

func doReq(t *testing.T, method, url, body string, headers map[string]string) *http.Response {
	t.Helper()
	req, err := http.NewRequest(method, url, strings.NewReader(body))
	if err != nil {
		t.Fatal(err)
	}
	for k, v := range headers {
		if strings.EqualFold(k, "Host") {
			req.Host = v
			continue
		}
		req.Header.Set(k, v)
	}
	resp, err := http.DefaultClient.Do(req)
	if err != nil {
		t.Fatal(err)
	}
	t.Cleanup(func() { resp.Body.Close() })
	return resp
}

func readJSONL(t *testing.T, path string) []map[string]any {
	t.Helper()
	raw, _ := os.ReadFile(path)
	var out []map[string]any
	for _, line := range strings.Split(strings.TrimSpace(string(raw)), "\n") {
		if line == "" {
			continue
		}
		var m map[string]any
		if err := json.Unmarshal([]byte(line), &m); err != nil {
			t.Fatalf("JSONL に JSON でない行: %q", line)
		}
		out = append(out, m)
	}
	return out
}

func pushCmd(t *testing.T, ts *httptest.Server, query, body string) int64 {
	t.Helper()
	resp := doReq(t, "POST", ts.URL+"/command/push"+query, body, map[string]string{"Content-Type": "application/json"})
	data, _ := io.ReadAll(resp.Body)
	if resp.StatusCode != 200 {
		t.Fatalf("push が %d: %s", resp.StatusCode, data)
	}
	var r struct{ ID int64 }
	json.Unmarshal(data, &r)
	return r.ID
}

func TestWebServeTelemetryNeedsKey(t *testing.T) {
	_, ts, _ := newTestServe(t)
	if r := doReq(t, "POST", ts.URL+"/telemetry", `{"k":"hello","sid":"a1"}`, nil); r.StatusCode != 403 {
		t.Errorf("鍵の無い POST は 403 のはず: %d", r.StatusCode)
	}
	if r := doReq(t, "POST", ts.URL+"/telemetry?k=wrong", `{"k":"hello","sid":"a1"}`, nil); r.StatusCode != 403 {
		t.Errorf("鍵が違う POST は 403 のはず: %d", r.StatusCode)
	}
	if r := doReq(t, "POST", ts.URL+"/telemetry?k="+testServeKey, `{"k":"hello","sid":"a1"}`, nil); r.StatusCode != 204 {
		t.Errorf("鍵が合う POST は 204 のはず: %d", r.StatusCode)
	}
}

func TestWebServeRejectsForeignHostHeader(t *testing.T) {
	_, ts, _ := newTestServe(t)
	r := doReq(t, "POST", ts.URL+"/telemetry?k="+testServeKey, `{"k":"hello","sid":"a1"}`, map[string]string{"Host": "evil.example.com"})
	if r.StatusCode != 403 {
		t.Errorf("Host が名前の要求（DNS rebinding）は 403 のはず: %d", r.StatusCode)
	}
	if r := doReq(t, "GET", ts.URL+"/index.html", "", map[string]string{"Host": "evil.example.com"}); r.StatusCode != 403 {
		t.Errorf("静的な頁も Host が名前なら 403 のはず: %d", r.StatusCode)
	}
	if r := doReq(t, "GET", ts.URL+"/index.html", "", map[string]string{"Host": "localhost:8000"}); r.StatusCode != 200 {
		t.Errorf("Host が localhost なら通るはず: %d", r.StatusCode)
	}
}

func TestWebServeHostAndClientRules(t *testing.T) {
	for host, want := range map[string]bool{"127.0.0.1:80": true, "192.168.1.5:9": true, "[::1]:80": true, "localhost": true, "x.example.com": false, "192.168.1.5.nip.io:80": false} {
		if got := webServeHostOK(host); got != want {
			t.Errorf("Host %q は %v のはず", host, want)
		}
	}
	for addr, want := range map[string]bool{"127.0.0.1:1": true, "192.168.0.7:1": true, "10.0.0.2:1": true, "169.254.1.1:1": true, "8.8.8.8:1": false, "[2001:db8::1]:1": false} {
		if got := webServeClientIPOK(addr); got != want {
			t.Errorf("宛元 %q は %v のはず", addr, want)
		}
	}
}

func TestWebServePushRules(t *testing.T) {
	_, ts, _ := newTestServe(t)
	json := map[string]string{"Content-Type": "application/json"}
	if r := doReq(t, "POST", ts.URL+"/command/push", `{"op":"measure","seconds":1}`, nil); r.StatusCode != 403 {
		t.Errorf("Content-Type が application/json でない push は 403 のはず: %d", r.StatusCode)
	}
	if r := doReq(t, "POST", ts.URL+"/command/push", `{"op":"measure"}`, map[string]string{"Content-Type": "text/plain"}); r.StatusCode != 403 {
		t.Errorf("text/plain の push（simple request）は 403 のはず: %d", r.StatusCode)
	}
	if r := doReq(t, "POST", ts.URL+"/command/push", `{"op":"measure"}`, map[string]string{"Content-Type": "application/json", "Origin": "https://evil.example"}); r.StatusCode != 403 {
		t.Errorf("Origin 付きの push は 403 のはず: %d", r.StatusCode)
	}
	if r := doReq(t, "POST", ts.URL+"/command/push", `{"op":"eval","code":"alert(1)"}`, json); r.StatusCode != 400 {
		t.Errorf("知らない op（eval）は 400 のはず: %d", r.StatusCode)
	}
	if r := doReq(t, "POST", ts.URL+"/command/push", `[1]`, json); r.StatusCode != 400 {
		t.Errorf("オブジェクトでない JSON は 400 のはず: %d", r.StatusCode)
	}
	if r := doReq(t, "POST", ts.URL+"/command/push?ttl=0", `{"op":"measure"}`, json); r.StatusCode != 400 {
		t.Errorf("ttl 0 は 400 のはず: %d", r.StatusCode)
	}
	if r := doReq(t, "POST", ts.URL+"/command/push", `{"op":"rd","raw":"`+strings.Repeat("x", webServeMaxPush)+`"}`, json); r.StatusCode != 413 {
		t.Errorf("上限を超える push は 413 のはず: %d", r.StatusCode)
	}
	if r := doReq(t, "POST", ts.URL+"/command/push", `{"op":"rd","raw":"GET /state"}`, json); r.StatusCode != 200 {
		t.Errorf("正しい push は 200 のはず: %d", r.StatusCode)
	}
}

func TestWebServeTelemetryBodyLimitAndLongLine(t *testing.T) {
	_, ts, out := newTestServe(t)
	if r := doReq(t, "POST", ts.URL+"/telemetry?k="+testServeKey, strings.Repeat("a", webServeMaxBody+1), nil); r.StatusCode != 413 {
		t.Errorf("本文の上限を超えたら 413 のはず: %d", r.StatusCode)
	}
	long := `{"k":"sample","sid":"a1","pad":"` + strings.Repeat("x", webServeMaxLine) + `"}`
	body := long + "\nnot json\n" + `{"k":"sample","sid":"a1","fps":60}`
	if r := doReq(t, "POST", ts.URL+"/telemetry?k="+testServeKey, body, nil); r.StatusCode != 204 {
		t.Fatalf("204 のはず: %d", r.StatusCode)
	}
	recs := readJSONL(t, out)
	if len(recs) != 2 || recs[0]["k"] != "dropped" || recs[1]["fps"] != 60.0 {
		t.Errorf("長い行は dropped の 1 行になり、JSON でない行は捨て、残りは書くはず: %v", recs)
	}
	if recs[1]["recv"] == nil || recs[1]["ip"] == nil {
		t.Errorf("受けた時刻と宛元を足すはず: %v", recs[1])
	}
}

func TestWebServeCommandReachesLatestHelloPage(t *testing.T) {
	_, ts, _ := newTestServe(t)
	doReq(t, "POST", ts.URL+"/telemetry?k="+testServeKey, `{"k":"hello","sid":"aaaa"}`+"\n"+`{"k":"hello","sid":"bbbb"}`, nil)
	id := pushCmd(t, ts, "", `{"op":"rd","raw":"GET /state"}`)
	if r := doReq(t, "GET", ts.URL+"/command?k="+testServeKey+"&sid=aaaa", "", nil); r.StatusCode != 204 {
		t.Errorf("sid を省いた命令は最後に hello した頁（bbbb）だけが受け取るはず: %d", r.StatusCode)
	}
	r := doReq(t, "GET", ts.URL+"/command?k="+testServeKey+"&sid=bbbb", "", nil)
	var cmd map[string]any
	json.NewDecoder(r.Body).Decode(&cmd)
	if r.StatusCode != 200 || int64(cmd["id"].(float64)) != id || cmd["op"] != "rd" {
		t.Errorf("bbbb が受け取るはず: %d %v", r.StatusCode, cmd)
	}
}

func TestWebServeCommandWithSidGoesToThatPage(t *testing.T) {
	_, ts, _ := newTestServe(t)
	doReq(t, "POST", ts.URL+"/telemetry?k="+testServeKey, `{"k":"hello","sid":"aaaa"}`+"\n"+`{"k":"hello","sid":"bbbb"}`, nil)
	pushCmd(t, ts, "?sid=aaaa", `{"op":"measure","seconds":1}`)
	if r := doReq(t, "GET", ts.URL+"/command?k="+testServeKey+"&sid=bbbb", "", nil); r.StatusCode != 204 {
		t.Errorf("--sid aaaa の命令を bbbb が受け取らないはず: %d", r.StatusCode)
	}
	if r := doReq(t, "GET", ts.URL+"/command?k="+testServeKey+"&sid=aaaa", "", nil); r.StatusCode != 200 {
		t.Errorf("--sid aaaa の命令は aaaa が受け取るはず: %d", r.StatusCode)
	}
}

func TestWebServeCommandStaysUntilAckAndReturnsOnNextPoll(t *testing.T) {
	s, ts, _ := newTestServe(t)
	doReq(t, "POST", ts.URL+"/telemetry?k="+testServeKey, `{"k":"hello","sid":"aaaa"}`, nil)
	id := pushCmd(t, ts, "", `{"op":"rd","raw":"GET /state"}`)
	poll := ts.URL + "/command?k=" + testServeKey + "&sid=aaaa"
	if r := doReq(t, "GET", poll, "", nil); r.StatusCode != 200 {
		t.Fatalf("1 回目は渡るはず: %d", r.StatusCode)
	}
	// 画面が消えて頁が止まり、ack が返らないまま次の待ちが来る。
	if r := doReq(t, "GET", poll, "", nil); r.StatusCode != 200 {
		t.Errorf("ack の無い命令は次の待ちへ戻して渡すはず: %d", r.StatusCode)
	}
	if r := doReq(t, "POST", ts.URL+"/command/ack?k="+testServeKey+"&sid=aaaa&id="+itoa(id), "", nil); r.StatusCode != 204 {
		t.Fatalf("ack は 204 のはず: %d", r.StatusCode)
	}
	if r := doReq(t, "GET", poll, "", nil); r.StatusCode != 204 {
		t.Errorf("ack の後は渡さないはず: %d", r.StatusCode)
	}
	s.mu.Lock()
	left := len(s.cmds)
	s.mu.Unlock()
	if left != 0 {
		t.Errorf("ack した命令は行列から消えるはず: %d", left)
	}
}

func itoa(n int64) string { return strconv.FormatInt(n, 10) }

func TestWebServeAckNeedsKeyAndRightPage(t *testing.T) {
	_, ts, _ := newTestServe(t)
	doReq(t, "POST", ts.URL+"/telemetry?k="+testServeKey, `{"k":"hello","sid":"aaaa"}`, nil)
	id := pushCmd(t, ts, "", `{"op":"rd","raw":"GET /state"}`)
	doReq(t, "GET", ts.URL+"/command?k="+testServeKey+"&sid=aaaa", "", nil)
	if r := doReq(t, "POST", ts.URL+"/command/ack?sid=aaaa&id="+itoa(id), "", nil); r.StatusCode != 403 {
		t.Errorf("鍵の無い ack は 403 のはず: %d", r.StatusCode)
	}
	doReq(t, "POST", ts.URL+"/command/ack?k="+testServeKey+"&sid=bbbb&id="+itoa(id), "", nil)
	if r := doReq(t, "GET", ts.URL+"/command?k="+testServeKey+"&sid=aaaa", "", nil); r.StatusCode != 200 {
		t.Errorf("別の頁の ack では消えないはず: %d", r.StatusCode)
	}
}

func TestWebServeCommandPollNeedsKey(t *testing.T) {
	_, ts, _ := newTestServe(t)
	if r := doReq(t, "GET", ts.URL+"/command?sid=aaaa", "", nil); r.StatusCode != 403 {
		t.Errorf("鍵の無い待ちは 403 のはず: %d", r.StatusCode)
	}
}

func TestWebServeExpiredCommandBecomesFailedResult(t *testing.T) {
	s, ts, out := newTestServe(t)
	now := time.Now()
	s.now = func() time.Time { return now }
	id := pushCmd(t, ts, "?ttl=5", `{"op":"measure","seconds":1}`)
	s.expire()
	s.mu.Lock()
	_, early := s.results[id]
	s.mu.Unlock()
	if early {
		t.Fatal("期限の前には結果にしないはず")
	}
	now = now.Add(6 * time.Second)
	s.expire()
	resp := doReq(t, "GET", ts.URL+"/command/result?id="+itoa(id)+"&wait=1", "", nil)
	var res map[string]any
	json.NewDecoder(resp.Body).Decode(&res)
	if resp.StatusCode != 200 || res["ok"] != false || res["error"] != "expired" {
		t.Errorf("期限を過ぎた命令は ok:false の結果になるはず: %d %v", resp.StatusCode, res)
	}
	recs := readJSONL(t, out)
	if len(recs) != 1 || recs[0]["k"] != "result" || recs[0]["src"] != "server" {
		t.Errorf("期限の結果は JSONL にも書くはず: %v", recs)
	}
}

func TestWebServeResultWaitReturnsPageResult(t *testing.T) {
	_, ts, _ := newTestServe(t)
	doReq(t, "POST", ts.URL+"/telemetry?k="+testServeKey, `{"k":"hello","sid":"aaaa"}`, nil)
	id := pushCmd(t, ts, "", `{"op":"rd","raw":"GET /state"}`)
	go func() {
		time.Sleep(50 * time.Millisecond)
		doReq(t, "POST", ts.URL+"/telemetry?k="+testServeKey, `{"k":"result","sid":"aaaa","id":`+itoa(id)+`,"ok":true,"text":"ok frame=3"}`, nil)
	}()
	resp := doReq(t, "GET", ts.URL+"/command/result?id="+itoa(id)+"&wait=5", "", nil)
	var res map[string]any
	json.NewDecoder(resp.Body).Decode(&res)
	if resp.StatusCode != 200 || res["text"] != "ok frame=3" {
		t.Errorf("頁の結果の行がそのまま返るはず: %d %v", resp.StatusCode, res)
	}
	if r := doReq(t, "GET", ts.URL+"/command/result?id=999&wait=0", "", nil); r.StatusCode != 202 {
		t.Errorf("来ていない結果は 202 のはず: %d", r.StatusCode)
	}
	if r := doReq(t, "GET", ts.URL+"/command/result?id=1", "", map[string]string{"Origin": "https://evil.example"}); r.StatusCode != 403 {
		t.Errorf("Origin 付きの結果の読みは 403 のはず: %d", r.StatusCode)
	}
}

func TestJSONLWriterMovesToNextFileOverLimit(t *testing.T) {
	base := filepath.Join(t.TempDir(), "x.telemetry.jsonl")
	w, err := newJSONLWriter(base, 40)
	if err != nil {
		t.Fatal(err)
	}
	for i := 0; i < 4; i++ {
		if err := w.writeLine([]byte(`{"k":"sample","n":` + itoa(int64(i)) + `}`)); err != nil {
			t.Fatal(err)
		}
	}
	w.close()
	for _, name := range []string{"x.telemetry.jsonl", "x.telemetry.1.jsonl"} {
		if _, err := os.Stat(filepath.Join(filepath.Dir(base), name)); err != nil {
			t.Errorf("上限を超えたら %s へ移るはず: %v", name, err)
		}
	}
}

func TestWebServeKeyIsLowercaseAlnumAndReadableByPageFlag(t *testing.T) {
	key, err := webServeKey()
	if err != nil || !webTelemetryKeyRe.MatchString(key) {
		t.Fatalf("鍵は [a-z0-9] の字のはず: %q %v", key, err)
	}
	s, err := parseWebDevWords("telemetry:" + key)
	if err != nil || s.Telemetry != key {
		t.Errorf("頁の旗として読めるはず: %v %v", s, err)
	}
	if _, err := parseWebDevWords("telemetry"); err == nil {
		t.Error("鍵の無い telemetry は知らない語のはず")
	}
}

func TestParseWebServeArgs(t *testing.T) {
	o, err := parseWebServeArgs([]string{"build/web-telemetry", "--lan", "--tls", "--port", "9100", "--out", "x.jsonl"})
	if err != nil || o.dir != "build/web-telemetry" || !o.lan || !o.tls || o.port != 9100 || o.out != "x.jsonl" {
		t.Errorf("読めるはず: %+v %v", o, err)
	}
	if _, err := parseWebServeArgs([]string{"--port", "x"}); err == nil {
		t.Error("--port が数でなければ誤りのはず")
	}
	if _, err := parseWebServeArgs(nil); err == nil {
		t.Error("フォルダが無ければ誤りのはず")
	}
}

func TestQREncodeHasFinderPatternsAndFormat(t *testing.T) {
	m := qrEncode("https://192.168.0.12:8000/index.html?fge=telemetry:k3j9x0a7q2m4z8w1abcdefgh")
	if m == nil {
		t.Fatal("QR にできるはず")
	}
	n := len(m)
	if (n-17)%4 != 0 {
		t.Fatalf("大きさは 17+4v のはず: %d", n)
	}
	for _, c := range [][2]int{{0, 0}, {n - 7, 0}, {0, n - 7}} {
		for dy := 0; dy < 7; dy++ {
			for dx := 0; dx < 7; dx++ {
				edge := dx == 0 || dy == 0 || dx == 6 || dy == 6
				core := dx >= 2 && dx <= 4 && dy >= 2 && dy <= 4
				if m[c[1]+dy][c[0]+dx] != (edge || core) {
					t.Fatalf("finder の模様が崩れている: %v %d,%d", c, dx, dy)
				}
			}
		}
	}
	if !m[n-8][8] {
		t.Error("黒の 1 モジュールが無い")
	}
	if qrEncode(strings.Repeat("a", 400)) != nil {
		t.Error("入りきらない字は nil のはず")
	}
}

func TestWebServeTailStreamsFilteredRecords(t *testing.T) {
	_, ts, _ := newTestServe(t)
	req, _ := http.NewRequest("GET", ts.URL+"/tail?k=result", nil)
	resp, err := http.DefaultClient.Do(req)
	if err != nil {
		t.Fatal(err)
	}
	defer resp.Body.Close()
	go func() {
		time.Sleep(50 * time.Millisecond)
		doReq(t, "POST", ts.URL+"/telemetry?k="+testServeKey, `{"k":"sample","sid":"aaaa","fps":60}`+"\n"+`{"k":"result","sid":"aaaa","id":7,"ok":true}`, nil)
	}()
	buf := make([]byte, 4096)
	resp.Body.(io.Reader).Read(buf)
	got := strings.TrimRight(string(bytes.TrimRight(buf, "\x00")), "\n")
	if !strings.Contains(got, `"k":"result"`) || strings.Contains(got, `"k":"sample"`) {
		t.Errorf("--k result の流れには result だけが来るはず: %q", got)
	}
}
