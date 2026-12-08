package main

import (
	"bytes"
	"encoding/json"
	"fmt"
	"io"
	"net"
	"net/http"
	"os"
	"path/filepath"
	"regexp"
	"strings"
	"time"

	"github.com/ababup1192/flix_game_engine/go/internal/cdp"
)

const webTelemetryCheckUsage = `使い方: fge web-telemetry-check <bin/fge export-web --telemetry で書き出したフォルダ> [--fge <?fge= の語（既定 webgl2。WebGPU は webgpu）>]
  その書き出しを受け手（web-serve と同じ物）の中で配り、ヘッドレスの Chrome で 2 頁開いて、telemetry の往復を確かめる:
  hello と sample（backend・F3・World の 1 行・コマ番号・buildMs・置いた物の内訳）・rd の往復（GET /state・GET /diag）・keys と measure の結果・--sid で 2 頁目を指せる・
  診断を切る measure・鍵の無い POST と Origin 付きの push が 403。engine のリポだけの門（make web-telemetry-check）`

func init() {
	registerEngineOnly("web-telemetry-check",
		"--telemetry の書き出しをヘッドレスの Chrome 2 頁で開き、telemetry の往復（hello・sample・rd・keys・measure・--sid・鍵と Origin の 403）を確かめる",
		func(out, errOut *strings.Builder, rest []string, _ bool) int {
			return cmdWebTelemetryCheck(out, errOut, rest)
		})
}

// webTelemetryAllowedErrors は数えない頁の誤り（WebFs が書き出しに無い Doc を読もうとした知らせ。ブラウザ版の作りの通り）。
var webTelemetryAllowedErrors = regexp.MustCompile(`^WebFs fail-open: `)

type telemetryCheck struct {
	out    *strings.Builder
	failed []string
	base   string
	client *http.Client
}

func (c *telemetryCheck) expect(name string, ok bool, detail string) {
	if ok {
		fmt.Fprintf(c.out, "  OK   %s\n", name)
		return
	}
	fmt.Fprintf(c.out, "  NG   %s — %s\n", name, detail)
	c.failed = append(c.failed, name)
}

// push は機械の CLI と同じ形（ループバック・application/json・Origin 無し）で命令を置き、結果の行を待つ。
func (c *telemetryCheck) push(sid, body string, wait int) (map[string]any, error) {
	url := c.base + "/command/push"
	if sid != "" {
		url += "?sid=" + sid
	}
	resp, err := c.client.Post(url, "application/json", strings.NewReader(body))
	if err != nil {
		return nil, err
	}
	defer resp.Body.Close()
	data, _ := io.ReadAll(resp.Body)
	var pushed struct{ ID int64 }
	if resp.StatusCode != 200 || json.Unmarshal(data, &pushed) != nil {
		return nil, fmt.Errorf("push が %d: %s", resp.StatusCode, data)
	}
	res, err := c.client.Get(fmt.Sprintf("%s/command/result?id=%d&wait=%d", c.base, pushed.ID, wait))
	if err != nil {
		return nil, err
	}
	defer res.Body.Close()
	line, _ := io.ReadAll(res.Body)
	if res.StatusCode != 200 {
		return nil, fmt.Errorf("%d 秒待っても結果が来ない（命令 %d）", wait, pushed.ID)
	}
	var m map[string]any
	err = json.Unmarshal(line, &m)
	return m, err
}

func cmdWebTelemetryCheck(out, errOut *strings.Builder, args []string) int {
	words := "webgl2"
	if len(args) == 3 && args[1] == "--fge" {
		words, args = args[2], args[:1]
	}
	if len(args) != 1 {
		fmt.Fprintln(errOut, webTelemetryCheckUsage)
		return 2
	}
	dir, err := filepath.Abs(args[0])
	if err != nil {
		fmt.Fprintf(errOut, "web-telemetry-check: %v\n", err)
		return 2
	}
	if b, err := loadWebBundle(dir); err != nil || !b.Telemetry {
		fmt.Fprintf(errOut, "web-telemetry-check: %s は bin/fge export-web --telemetry の書き出しでない\n", dir)
		return 2
	}
	if _, err := cdp.FindChrome(); err != nil {
		fmt.Fprintf(errOut, "web-telemetry-check: Chrome が見つからない: %v\n", err)
		return 1
	}
	key, err := webServeKey()
	if err != nil {
		fmt.Fprintf(errOut, "web-telemetry-check: %v\n", err)
		return 1
	}
	tmp, err := os.MkdirTemp("", "fge-telemetry-check-")
	if err != nil {
		fmt.Fprintf(errOut, "web-telemetry-check: %v\n", err)
		return 1
	}
	defer os.RemoveAll(tmp)
	jsonl := filepath.Join(tmp, "telemetry.jsonl")
	jw, err := newJSONLWriter(jsonl, webServeMaxFile)
	if err != nil {
		fmt.Fprintf(errOut, "web-telemetry-check: %v\n", err)
		return 1
	}
	defer jw.close()
	s := newTelemetryServer(key, jw, nil)
	ln, err := net.Listen("tcp", "127.0.0.1:0")
	if err != nil {
		fmt.Fprintf(errOut, "web-telemetry-check: %v\n", err)
		return 1
	}
	srv := &http.Server{Handler: s.handler(dir), ReadHeaderTimeout: 10 * time.Second}
	go srv.Serve(ln)
	defer srv.Close()
	go func() {
		for range time.Tick(time.Second) {
			s.expire()
		}
	}()
	c := &telemetryCheck{out: out, base: "http://" + ln.Addr().String(), client: &http.Client{Timeout: 90 * time.Second}}
	fmt.Fprintf(out, "[web-telemetry-check] %s を %s で配る\n", dir, c.base)

	pageURL := c.base + "/index.html?fge=telemetry:" + key + "," + words
	var pages []*cdp.Page
	for i := 0; i < 2; i++ {
		page, err := openReadyPage(pageURL, "", webMeasureConditions{}, 90*time.Second)
		if err != nil {
			fmt.Fprintf(errOut, "web-telemetry-check: 頁 %d を開けない: %v\n", i+1, err)
			return 1
		}
		defer page.Close()
		if err := page.PressKey("Enter", 0); err != nil {
			fmt.Fprintf(errOut, "web-telemetry-check: %v\n", err)
			return 1
		}
		if err := page.WaitFor(`!fgeAfterTap.showing && fgeFrameNo > 30`, 90*time.Second); err != nil {
			fmt.Fprintf(errOut, "web-telemetry-check: 頁 %d の押した後にコマが進まない: %v\n", i+1, err)
			return 1
		}
		pages = append(pages, page)
	}

	// 1. hello と sample
	var sids []string
	var sample map[string]any
	deadline := time.Now().Add(40 * time.Second)
	for time.Now().Before(deadline) {
		sids, sample = nil, nil
		for _, rec := range readJSONLFile(jsonl) {
			switch rec["k"] {
			case "hello":
				sid, _ := rec["sid"].(string)
				sids = append(sids, sid)
			case "sample":
				if w, ok := rec["wasm"].(map[string]any); ok && w["frame"] != nil {
					sample = rec
				}
			}
		}
		if len(sids) >= 2 && sample != nil {
			break
		}
		time.Sleep(500 * time.Millisecond)
	}
	c.expect("2 頁の hello が JSONL に来る", len(sids) >= 2, fmt.Sprintf("hello %d 件", len(sids)))
	hello := firstRecord(jsonl, "hello")
	c.expect("hello に UA・画面・GPU の名前がある", hello != nil && hello["ua"] != nil && hello["screen"] != nil && hello["gl"] != nil, fmt.Sprint(hello))
	c.expect("hello の URL のクエリに鍵を残さない", hello != nil && !strings.Contains(fmt.Sprint(hello), key), "鍵が JSONL に出ている")
	c.expect("sample に backend・fps・F3 の数・World の要約・コマ番号がある", sample != nil && sample["backend"] != nil && sample["fps"] != nil && hasWasmFields(sample),
		fmt.Sprint(sample))
	c.checkStartup(jsonl, hello)
	var badErrors []string
	for _, rec := range readJSONLFile(jsonl) {
		if rec["k"] != "sample" {
			continue
		}
		if list, ok := rec["errors"].([]any); ok {
			for _, e := range list {
				if text, _ := e.(string); !webTelemetryAllowedErrors.MatchString(text) {
					badErrors = append(badErrors, text)
				}
			}
		}
	}
	c.expect("頁の誤りが 0 件（WebFs の既知の知らせを除く）", len(badErrors) == 0, strings.Join(badErrors, " / "))
	if len(sids) < 2 {
		return c.finish(errOut)
	}

	// 2. rd の往復
	r, err := c.push("", `{"op":"rd","raw":"GET /state"}`, 30)
	text, _ := r["text"].(string)
	c.expect("push --wait の rd GET /state が結果の行で返る（sid を省くと最後に hello した頁）", err == nil && r["ok"] == true && strings.HasPrefix(text, "ok frame="), fmt.Sprint(err, r))
	lastSid, _ := r["sid"].(string)
	// GET /diag は RemoteDebug でなく頁の telemetry の組が答える JSON 1 行（frame・diag の内訳・timing の buildMs）。
	var diagReply map[string]any
	rd, derr := c.push("", `{"op":"rd","raw":"GET /diag"}`, 30)
	dtext, _ := rd["text"].(string)
	jerr := json.Unmarshal([]byte(dtext), &diagReply)
	c.expect("rd GET /diag が JSON で返り、frame・内訳・buildMs がある", derr == nil && rd["ok"] == true && jerr == nil && diagReply["frame"] != nil &&
		hasInstanceKinds(diagReply["diag"]) && diagReply["timing"] != nil && !strings.Contains(dtext, "no route"), fmt.Sprint(derr, jerr, rd))
	c.expect("sid を省いた命令は最後に hello した頁へ渡る", lastSid == sids[len(sids)-1], fmt.Sprintf("結果の sid %s・hello の並び %v", lastSid, sids))
	// 3. keys と measure
	r, err = c.push("", `{"op":"keys","steps":[{"s":0.5,"code":"ArrowUp"},{"s":0.5}],"measure":3}`, 40)
	c.expect("keys の結果に frames・interval・cpu の欄がある", err == nil && r["ok"] == true && num(r["frames"]) > 0 && r["intervalMedian"] != nil && num(r["cpuFrames"]) > 0 && r["cpuMedian"] != nil, fmt.Sprint(err, r))
	// 診断あり・なしの差（情報だけ。docs/live-device.md の数）: 交互に 3 回ずつ測り、cpuMedian の中央値を並べる。
	var onCPU, offCPU []float64
	for i := 0; i < 3; i++ {
		on, _ := c.push("", `{"op":"measure","seconds":3}`, 40)
		off, _ := c.push("", `{"op":"measure","seconds":3,"diagnostics":false}`, 40)
		onCPU, offCPU = append(onCPU, num(on["cpuMedian"])), append(offCPU, num(off["cpuMedian"]))
		r = off
	}
	c.expect("診断を切った measure が返る（diagnostics:false）", r["ok"] == true && r["diagnostics"] == false && num(r["frames"]) > 0, fmt.Sprint(r))
	fmt.Fprintf(c.out, "  情報 1 コマの CPU（中央値の中央値）診断あり %.2f ms・診断なし %.2f ms（headless・3 回ずつ交互。差は docs/live-device.md）\n", medianOf(onCPU), medianOf(offCPU))
	r, err = c.push("", `{"op":"rd","raw":"GET /state"}`, 30)
	c.expect("measure の後も rd が通る（診断を戻す要求が詰まらない）", err == nil && r["ok"] == true, fmt.Sprint(err, r))
	// 4. --sid で 2 頁目を指す
	r, err = c.push(sids[0], `{"op":"rd","raw":"GET /state"}`, 30)
	got, _ := r["sid"].(string)
	c.expect("--sid で 1 頁目を指せる", err == nil && r["ok"] == true && got == sids[0], fmt.Sprint(err, r))
	// 5. 止めて戻す
	r, err = c.push("", `{"op":"rd","raw":"POST /halt"}`, 30)
	text, _ = r["text"].(string)
	c.expect("rd POST /halt で止まる", err == nil && strings.Contains(text, "mode=halted"), fmt.Sprint(err, r))
	r, err = c.push("", `{"op":"rd","raw":"POST /resume"}`, 30)
	text, _ = r["text"].(string)
	c.expect("rd POST /resume で戻る", err == nil && strings.Contains(text, "mode=running"), fmt.Sprint(err, r))
	r, err = c.push("", `{"op":"rd","raw":"POST /perf"}`, 30)
	text, _ = r["text"].(string)
	c.expect("頁では POST /perf は no route", err == nil && strings.Contains(text, "no route"), fmt.Sprint(err, r))

	// 6. 安全
	resp, err := http.Post(c.base+"/telemetry", "text/plain", strings.NewReader(`{"k":"hello","sid":"zzzz"}`))
	c.expect("鍵の無い POST /telemetry は 403", err == nil && resp.StatusCode == 403, fmt.Sprint(err))
	req, _ := http.NewRequest("POST", c.base+"/command/push", bytes.NewReader([]byte(`{"op":"measure","seconds":1}`)))
	req.Header.Set("Content-Type", "application/json")
	req.Header.Set("Origin", "https://evil.example")
	resp, err = http.DefaultClient.Do(req)
	c.expect("Origin 付きの push は 403", err == nil && resp.StatusCode == 403, fmt.Sprint(err))
	resp, err = http.Post(c.base+"/command/push", "text/plain", strings.NewReader(`{"op":"measure","seconds":1}`))
	c.expect("Content-Type が application/json でない push は 403", err == nil && resp.StatusCode == 403, fmt.Sprint(err))
	return c.finish(errOut)
}

// checkStartup は hello の拡張の欄と、起動の内訳（k:"startup"）が 1 頁につき 1 行で 32 KB の内に来ることを確かめる（docs/live-device.md「起動の止まりの内訳」）。
// 起動から 300 コマで 1 行出る。待ちは頁の fps に任せる（headless は 60fps 近くで 5 秒ほど）。
func (c *telemetryCheck) checkStartup(jsonl string, hello map[string]any) {
	ext, _ := hello["glExt"].(map[string]any)
	_, hasKhr := ext["KHR_parallel_shader_compile"].(bool)
	c.expect("hello に拡張の有無（glExt.KHR_parallel_shader_compile）と backendWanted がある", hasKhr && hello["backendWanted"] != nil, fmt.Sprint(hello))
	perSid := map[string]int{}
	var line map[string]any
	deadline := time.Now().Add(40 * time.Second)
	for time.Now().Before(deadline) {
		perSid, line = map[string]int{}, nil
		for _, rec := range readJSONLFile(jsonl) {
			if rec["k"] == "startup" && rec["why"] == "frames" {
				sid, _ := rec["sid"].(string)
				perSid[sid]++
				line = rec
			}
		}
		if len(perSid) >= 2 {
			break
		}
		time.Sleep(500 * time.Millisecond)
	}
	once := len(perSid) >= 2
	for _, n := range perSid {
		once = once && n == 1
	}
	c.expect("起動の内訳 k:\"startup\" が 300 コマで頁ごとに 1 行来る", once, fmt.Sprint(perSid))
	if line == nil {
		return
	}
	rows, _ := line["rows"].([]any)
	cols, _ := line["cols"].([]any)
	_, hasTotals := line["totals"].(map[string]any)
	_, hasCats := line["cats"].(map[string]any)
	raw, _ := json.Marshal(line)
	c.expect("startup の行に cols・rows（コマごと）・totals・cats・origin があり 32 KB の内", len(rows) > 100 && len(cols) == 11 && hasTotals && hasCats && line["origin"] != nil && len(raw) < 32*1024, fmt.Sprintf("rows %d cols %d bytes %d", len(rows), len(cols), len(raw)))
	origin, _ := line["origin"].(map[string]any)
	_, hasAtTap := line["atTap"].(map[string]any)
	_, hasPreTapTasks := line["longTasksPreTap"].([]any)
	preRows := 0
	for _, r := range rows {
		if row, ok := r.([]any); ok && len(row) == 11 && num(row[0]) == 0 && num(row[10]) == 1 {
			preRows++
		}
	}
	// WhyNot: 押したのが最初のコマより前なら、押す前に描いたコマは無いのが正しい（起動の速い 2D の game-starter は main の前に押される）。
	tapBeforeFirstFrame := origin["tapAt"] != nil && origin["firstFrameAt"] != nil && num(origin["tapAt"]) < num(origin["firstFrameAt"])
	c.expect("startup の行に押す前の欄（origin の mainAt・gateAt・firstPresentAt・atTap・longTasksPreTap・押す前の f=0 の行。最初のコマより前に押した時は行 0）がある",
		origin["mainAt"] != nil && origin["gateAt"] != nil && origin["firstPresentAt"] != nil && hasAtTap && hasPreTapTasks && (preRows >= 1 || tapBeforeFirstFrame),
		fmt.Sprintf("origin %v atTap %v preTap の longtask %v 押す前の行 %d", origin, hasAtTap, hasPreTapTasks, preRows))
	// 情報だけ（headless の WebGL2 の数。plans/startup-stall.md の段 0）。
	fmt.Fprintf(c.out, "  情報 %s\n", startupReport(line))
}

func (c *telemetryCheck) finish(errOut *strings.Builder) int {
	if len(c.failed) > 0 {
		fmt.Fprintf(errOut, "[web-telemetry-check] NG %d 件: %s\n", len(c.failed), strings.Join(c.failed, " / "))
		c.out.WriteString(errOut.String())
		return 1
	}
	fmt.Fprintln(c.out, "[web-telemetry-check] OK")
	return 0
}

func num(v any) float64 {
	f, _ := v.(float64)
	return f
}

func hasWasmFields(sample map[string]any) bool {
	w, ok := sample["wasm"].(map[string]any)
	if !ok {
		return false
	}
	f3, isList := w["f3"].([]any)
	return w["frame"] != nil && w["status"] != nil && isList && len(f3) > 0 && w["buildMs"] != nil && hasInstanceKinds(w["diag"])
}

// diag の scene3d.instances に、置いた物の内訳の鍵が全部ある（total と 5 つの内訳）。
func hasInstanceKinds(diag any) bool {
	d, _ := diag.(map[string]any)
	s, _ := d["scene3d"].(map[string]any)
	k, _ := s["instances"].(map[string]any)
	for _, name := range []string{"total", "grouped", "groupedPerFrame", "loose", "looseBatchable", "multiMesh"} {
		if _, ok := k[name]; !ok {
			return false
		}
	}
	return true
}

func readJSONLFile(path string) []map[string]any {
	raw, _ := os.ReadFile(path)
	var out []map[string]any
	for _, line := range strings.Split(string(raw), "\n") {
		var m map[string]any
		if line != "" && json.Unmarshal([]byte(line), &m) == nil {
			out = append(out, m)
		}
	}
	return out
}

func firstRecord(path, kind string) map[string]any {
	for _, rec := range readJSONLFile(path) {
		if rec["k"] == kind {
			return rec
		}
	}
	return nil
}
