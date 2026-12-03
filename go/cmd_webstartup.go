package main

import (
	"encoding/json"
	"fmt"
	"os"
	"path/filepath"
	"sort"
	"strconv"
	"strings"
	"time"

	"github.com/ababup1192/flix_game_engine/go/internal/cdp"
)

const webStartupUsage = "使い方: fge web-startup <書き出したフォルダ> [--tap ready|waiting|<秒>] [--cpu <倍>] [--backend webgpu|webgl2] [--dev <語,語…>] [--runs <回>] [--size WxH] [--profile <file.cpuprofile>] [--out <file.json>] [--check <名前>]\n" +
	"  書き出したゲームをヘッドレスの Chrome で開き、「タッチして開始」を押す時刻を変えて、押してから最初の絵が出るまで・押してから次に描かれるまで・押す前の忙しさを JSON で出す（知らせるだけの測り・門ではない・engine のリポだけの口）\n" +
	"  --tap ready = 出たらすぐ押す・<秒> = 出てから置いて押す・waiting = wasm が最初のコマを描き終えて最初の present の前（gateAt）で押されるのを待つ印が立ってから 0.3 秒後に押す（押す前に main を回す頁だけ）。既定は ready\n" +
	"  --cpu 既定 4・--runs 既定 3（中央値も出す）・--dev は頁の旗（例 tapfirst・net:4g。語は ?fge= と同じ）・--profile は 1 回目の ready からの CPU プロファイル\n" +
	"  --check <名前> = 押す前・すぐ押す・tapfirst の 3 頁を CPU 1 倍・1 回ずつ流して、絵が出る・誤り 0・起動の glb の上限越え 0 などを判定する（門・--backend の既定は webgpu・NG なら終了コード 1。--tap / --cpu / --runs / --dev は見ない）\n" +
	"  出す数: tapToPresentMs（押して→最初の present）・tapToNextMs（押して→次に描かれる = rAF の後の task）・gateMinusTapMs（負なら押す前に最初の present の前へ着いた）・\n" +
	"  preTapBusyMs・postTap3sBusyMs（longtask の計）・gateWaitMs（最初の present の前で押すまで待った ms）・atTap・consoleErrors・glbMainFallbacks"

func init() {
	register("web-startup",
		"書き出したゲームの頁を開き、押す時刻を変えて「押してから最初の絵」「押した反応」「押す前の忙しさ」を測る（起動の測り・知らせるだけ）",
		func(out, errOut *strings.Builder, rest []string, _ bool) int {
			return cmdWebStartup(out, errOut, rest)
		})
}

type webStartupOptions struct {
	Dir, Tap, Backend, Dev, Profile, Out, Check string
	CPU                                         float64
	Runs, Width, Height                         int
}

func parseWebStartupArgs(args []string) (webStartupOptions, error) {
	o := webStartupOptions{Tap: "ready", CPU: 4, Runs: 3, Width: 412, Height: 915}
	for i := 0; i < len(args); i++ {
		a := args[i]
		switch a {
		case "--tap", "--cpu", "--backend", "--dev", "--runs", "--size", "--profile", "--out", "--check":
			if i+1 >= len(args) {
				return o, fmt.Errorf("%s の値がありません", a)
			}
			v := args[i+1]
			i++
			switch a {
			case "--tap":
				if _, err := webStartupTapDelay(v); err != nil {
					return o, err
				}
				o.Tap = v
			case "--cpu":
				c, err := strconv.ParseFloat(v, 64)
				if err != nil || c <= 0 {
					return o, fmt.Errorf("--cpu は正の倍数: %q", v)
				}
				o.CPU = c
			case "--backend":
				if v != "webgpu" && v != "webgl2" {
					return o, fmt.Errorf("--backend は webgpu か webgl2: %q", v)
				}
				o.Backend = v
			case "--dev":
				o.Dev = v
			case "--runs":
				n, err := strconv.Atoi(v)
				if err != nil || n <= 0 {
					return o, fmt.Errorf("--runs は正の数: %q", v)
				}
				o.Runs = n
			case "--size":
				w, h, ok := parseSize(v)
				if !ok {
					return o, fmt.Errorf("--size は WxH (例 412x915): %q", v)
				}
				o.Width, o.Height = w, h
			case "--profile":
				o.Profile = v
			case "--out":
				o.Out = v
			case "--check":
				o.Check = v
			}
		default:
			if strings.HasPrefix(a, "--") {
				return o, fmt.Errorf("知らない旗: %s", a)
			}
			if o.Dir != "" {
				return o, fmt.Errorf("書き出したフォルダは 1 つだけ: %s と %s", o.Dir, a)
			}
			o.Dir = a
		}
	}
	if o.Dir == "" {
		return o, fmt.Errorf("書き出したフォルダがありません")
	}
	return o, nil
}

// webStartupTapDelay は --tap の値を、出てから押すまでの間にする。waiting と ready は 0（waiting は別に印を待つ）。
func webStartupTapDelay(v string) (time.Duration, error) {
	if v == "ready" || v == "waiting" {
		return 0, nil
	}
	sec, err := strconv.ParseFloat(v, 64)
	if err != nil || sec < 0 {
		return 0, fmt.Errorf("--tap は ready・waiting・秒数: %q", v)
	}
	return time.Duration(sec * float64(time.Second)), nil
}

// webStartupInit は頁の longtask・console の数・押した後の最初の描き（rAF の後の task）を拾う。
// WhyNot: 押した後の最初の rAF の頭（tapPaintAt）で反応を測らない — wasm が rAF の中で長く走ると、波紋が描かれる前の時刻を取る。rAF の後の setTimeout(0) は、その rAF の絵が出た後の task。
const webStartupInit = `(()=>{const L=window.__lt=[];try{new PerformanceObserver(l=>{l.getEntries().forEach(e=>L.push([e.startTime,e.duration]))}).observe({type:"longtask",buffered:true})}catch(e){}
const C=window.__cons={err:0,warn:0,glbMain:0,errs:[]};const ce=console.error.bind(console),cw=console.warn.bind(console);
console.error=function(){C.err++;if(C.errs.length<5)C.errs.push(String(arguments[0]).slice(0,300));ce.apply(null,arguments)};
console.warn=function(){C.warn++;if(/メインで解く/.test(String(arguments[0])))C.glbMain++;cw.apply(null,arguments)};
window.__tapNext=-1;
const mark=e=>{if(window.__tapNext!==-1)return;if(e.type==="pointerup"&&e.pointerType==="mouse")return;const b=window.fgeBootTimes;if(!b||b.readyAt<0||b.tapAt>=0)return;window.__tapNext=-2;requestAnimationFrame(()=>setTimeout(()=>{window.__tapNext=performance.now()},0))};
["keydown","click","pointerup","touchend"].forEach(n=>window.addEventListener(n,mark,true))})()`

const webStartupRead = `({boot:window.fgeBootTimes,lt:window.__lt||[],cons:window.__cons||{},tapNext:window.__tapNext,backend:window.fgeWebGpuTaken?"webgpu":"webgl2",error:(document.getElementById("fge-error")||{}).textContent||"",frame:typeof fgeFrameNo==="number"?fgeFrameNo:-1,fellBack:typeof fgeGlbBootFellBackCount==="function"?fgeGlbBootFellBackCount():-1,images:(()=>{if(typeof fgeImages==="undefined")return [-1,-1];const s=new Set(fgeImages.values());let px=0;s.forEach(b=>{px+=b.width*b.height});return [s.size,px]})()})`

type webStartupRaw struct {
	Boot struct {
		ReadyAt        float64         `json:"readyAt"`
		MainAt         float64         `json:"mainAt"`
		GateAt         float64         `json:"gateAt"`
		TapAt          float64         `json:"tapAt"`
		TapEventAt     float64         `json:"tapEventAt"`
		FirstFrameAt   float64         `json:"firstFrameAt"`
		FirstPresentAt float64         `json:"firstPresentAt"`
		AtTap          json.RawMessage `json:"atTap"`
	} `json:"boot"`
	LT   [][2]float64 `json:"lt"`
	Cons struct {
		Errs    []string `json:"errs"`
		Err     int      `json:"err"`
		Warn    int      `json:"warn"`
		GlbMain int      `json:"glbMain"`
	} `json:"cons"`
	TapNext  float64    `json:"tapNext"`
	Backend  string     `json:"backend"`
	Error    string     `json:"error"`
	Frame    int        `json:"frame"`
	FellBack int        `json:"fellBack"`
	Images   [2]float64 `json:"images"`
}

// webStartupRun は 1 回の起動の数（ms は頁を開いてからの performance.now の差）。
type webStartupRun struct {
	Backend           string          `json:"backend"`
	ReadyToTapMs      float64         `json:"readyToTapMs"`
	GateMinusTapMs    *float64        `json:"gateMinusTapMs"`
	GateWaitMs        float64         `json:"gateWaitMs"`
	TapToPresentMs    float64         `json:"tapToPresentMs"`
	TapToNextMs       float64         `json:"tapToNextMs"`
	TapToFirstFrameMs float64         `json:"tapToFirstFrameMs"`
	PreTapLongMax     float64         `json:"preTapLongMaxMs"`
	PreTapLongCount   int             `json:"preTapLongCount"`
	PreTapBusyMs      float64         `json:"preTapBusyMs"`
	PostTap3sBusyMs   float64         `json:"postTap3sBusyMs"`
	AtTap             json.RawMessage `json:"atTap"`
	GlbFellBack       int             `json:"glbFellBack"`
	GlbMainFallbacks  int             `json:"glbMainFallbacks"`
	GateMinusMainMs   float64         `json:"gateMinusMainMs"`
	ImageCount        int             `json:"imageCount"`  // fgeImages の値の種類（同じ ImageBitmap の別名は 1 枚）
	ImagePixels       float64         `json:"imagePixels"` // その画素の合計（GPU の量の見込み）
	ConsoleErrors     int             `json:"consoleErrors"`
	ConsoleWarns      int             `json:"consoleWarns"`
	PageError         string          `json:"pageError,omitempty"`
	ConsoleErrorTexts []string        `json:"consoleErrorTexts,omitempty"`
	PhaseBeforeTap    string          `json:"phaseBeforeTap"` // 押す直前の起動画面の字（押す前に main を回す頁は ready のまま）
}

func webStartupOf(r webStartupRaw, phase string) webStartupRun {
	b := r.Boot
	run := webStartupRun{Backend: r.Backend, ReadyToTapMs: b.TapEventAt - b.ReadyAt, TapToPresentMs: b.FirstPresentAt - b.TapEventAt,
		TapToNextMs: r.TapNext - b.TapEventAt, TapToFirstFrameMs: b.FirstFrameAt - b.TapEventAt, AtTap: b.AtTap, GlbFellBack: r.FellBack,
		GlbMainFallbacks: r.Cons.GlbMain, ConsoleErrors: r.Cons.Err, ConsoleWarns: r.Cons.Warn, ConsoleErrorTexts: r.Cons.Errs, PageError: r.Error, PhaseBeforeTap: phase}
	run.ImageCount, run.ImagePixels = int(r.Images[0]), r.Images[1]
	if b.GateAt >= 0 && b.MainAt >= 0 {
		run.GateMinusMainMs = b.GateAt - b.MainAt
	}
	if b.GateAt >= 0 {
		d := b.GateAt - b.TapEventAt
		run.GateMinusTapMs = &d
		// 最初の present の前で押すまで待った分。
		if d < 0 {
			run.GateWaitMs = -d
		}
	}
	for _, t := range r.LT {
		start, dur := t[0], t[1]
		switch {
		case start < b.TapAt:
			run.PreTapLongCount++
			run.PreTapBusyMs += dur
			if dur > run.PreTapLongMax {
				run.PreTapLongMax = dur
			}
		case start <= b.TapAt+3000:
			run.PostTap3sBusyMs += dur
		}
	}
	return run
}

func cmdWebStartup(out, errOut *strings.Builder, args []string) int {
	o, err := parseWebStartupArgs(args)
	if err != nil {
		fmt.Fprintf(errOut, "web-startup: %v\n%s\n", err, webStartupUsage)
		return 2
	}
	if o.Check != "" {
		return cmdWebStartupCheck(out, errOut, o)
	}
	runs, words, code := webStartupRuns(errOut, o)
	if code != 0 {
		return code
	}
	report := map[string]any{"dir": o.Dir, "tap": o.Tap, "cpu": o.CPU, "dev": words, "runs": runs, "median": webStartupMedian(runs)}
	text, _ := json.MarshalIndent(report, "", "  ")
	if o.Out != "" {
		if err := os.WriteFile(o.Out, append(text, '\n'), 0o644); err != nil {
			fmt.Fprintf(errOut, "web-startup: %v\n", err)
			return 1
		}
	}
	out.WriteString(string(text) + "\n")
	return 0
}

// webStartupRuns は o の通りに頁を o.Runs 回開いて測る。戻りの 0 以外は終了コード（理由は errOut へ出し済み）。
func webStartupRuns(errOut *strings.Builder, o webStartupOptions) ([]webStartupRun, string, int) {
	delay, _ := webStartupTapDelay(o.Tap)
	ln, closeServer, err := serveWebCheck(o.Dir)
	if err != nil {
		fmt.Fprintf(errOut, "web-startup: %v\n", err)
		return nil, "", 1
	}
	defer closeServer()
	words := o.Dev
	if o.Backend != "" {
		if words != "" {
			words = o.Backend + "," + words
		} else {
			words = o.Backend
		}
	}
	sw := webPageSwitches{}
	if words != "" {
		if sw, err = parseWebDevWords(words); err != nil {
			fmt.Fprintf(errOut, "web-startup: --dev: %v\n", err)
			return nil, "", 2
		}
	}
	url, swInit, err := sw.openURL(fmt.Sprintf("http://%s/index.html", ln.Addr().String()), filepath.Join(o.Dir, "index.html"))
	if err != nil {
		fmt.Fprintf(errOut, "web-startup: %v\n", err)
		return nil, "", 1
	}
	runs := []webStartupRun{}
	for i := 0; i < o.Runs; i++ {
		profile := ""
		if i == 0 {
			profile = o.Profile
		}
		run, err := webStartupOnce(url, swInit, o, delay, profile)
		if err != nil {
			fmt.Fprintf(errOut, "web-startup: %d 回目: %v\n", i+1, err)
			return nil, "", 1
		}
		runs = append(runs, run)
	}
	return runs, words, 0
}

// cmdWebStartupCheck は押す前・すぐ押す・?fge=tapfirst の 3 頁を CPU 1 倍・1 回ずつ流して、起動の門の判定を出す。
func cmdWebStartupCheck(out, errOut *strings.Builder, o webStartupOptions) int {
	if o.Backend == "" {
		o.Backend = "webgpu"
	}
	o.CPU, o.Runs = 1, 1
	one := func(tap, dev string) (webStartupRun, int) {
		c := o
		c.Tap, c.Dev = tap, dev
		runs, _, code := webStartupRuns(errOut, c)
		if code != 0 {
			return webStartupRun{}, code
		}
		return runs[0], 0
	}
	waiting, code := one("waiting", "")
	if code != 0 {
		return code
	}
	ready, code := one("ready", "")
	if code != 0 {
		return code
	}
	tapfirst, code := one("ready", "tapfirst")
	if code != 0 {
		return code
	}
	text, ok := webStartupCheckReport(o.Check, o.Backend, waiting, ready, tapfirst)
	out.WriteString(text)
	if !ok {
		return 1
	}
	return 0
}

// webStartupCheckReport は門の出力の全文（改行つき）と、通ったかを返す。
func webStartupCheckReport(name, backend string, waiting, ready, tapfirst webStartupRun) (string, bool) {
	bad := webStartupVerdict(backend, waiting, ready, tapfirst)
	if len(bad) > 0 {
		return fmt.Sprintf("[web-startup] %s %s: NG\n  %s\n", name, backend, strings.Join(bad, "\n  ")), false
	}
	return fmt.Sprintf("[web-startup] %s %s: 押す前 %.0f ms・すぐ押す %.0f ms・tapfirst %.0f ms（押して→最初の絵・CPU 1 倍・誤り 0）\n",
		name, backend, waiting.TapToPresentMs, ready.TapToPresentMs, tapfirst.TapToPresentMs), true
}

// webStartupVerdict は 3 頁の測りから、門が止める理由の一覧を出す（空なら通る）。
func webStartupVerdict(backend string, waiting, ready, tapfirst webStartupRun) []string {
	var bad []string
	for _, k := range []struct {
		kind string
		r    webStartupRun
	}{{"waiting", waiting}, {"ready", ready}, {"tapfirst", tapfirst}} {
		r := k.r
		if r.PageError != "" {
			bad = append(bad, fmt.Sprintf("%s: 頁に誤りが出た: %s", k.kind, truncateRunes(r.PageError, 200)))
		}
		// WebFs の知らせと scene3d の上限の知らせは、起動の順に関わらず最初の数秒で出るゲーム側の知らせ（前の順の頁でも同じ件数）。それ以外の console.error を誤りにする。
		var other []string
		for _, t := range r.ConsoleErrorTexts {
			if !strings.HasPrefix(t, "WebFs fail-open: ") && !strings.HasPrefix(t, "scene3d: ") {
				other = append(other, t)
			}
		}
		if len(other) > 0 {
			bad = append(bad, fmt.Sprintf("%s: console.error %d 件: %s", k.kind, len(other), truncateRunes(other[0], 160)))
		}
		if r.TapToPresentMs <= 0 {
			bad = append(bad, k.kind+": 押した後に最初の絵が出ていない")
		}
		if r.Backend != backend {
			bad = append(bad, fmt.Sprintf("%s: %s で描いたと名乗っていない（%s）", k.kind, backend, r.Backend))
		}
	}
	if waiting.GlbMainFallbacks != 0 {
		bad = append(bad, fmt.Sprintf("waiting: 起動の glb の上限越え（メインで解く）が %d 件", waiting.GlbMainFallbacks))
	}
	if waiting.PhaseBeforeTap != "ready" {
		bad = append(bad, fmt.Sprintf("waiting: 押す直前の起動画面の字が ready でない（%s）", waiting.PhaseBeforeTap))
	}
	if waiting.GateMinusTapMs == nil || *waiting.GateMinusTapMs >= 0 {
		bad = append(bad, "waiting: 押す前に最初の present の前へ着いていない")
	}
	if tapfirst.GateMinusTapMs != nil && *tapfirst.GateMinusTapMs < 0 {
		bad = append(bad, "tapfirst: 押す前に最初の present の前へ着いた（今の順の頁ではない）")
	}
	return bad
}

func truncateRunes(s string, n int) string {
	if r := []rune(s); len(r) > n {
		return string(r[:n])
	}
	return s
}

func webStartupOnce(url, swInit string, o webStartupOptions, delay time.Duration, profile string) (webStartupRun, error) {
	init := webStartupInit
	if swInit != "" {
		init = swInit + ";" + init
	}
	page, err := cdp.OpenPage(cdp.PageOptions{Width: o.Width, Height: o.Height, CPUThrottle: o.CPU, InitScript: init})
	if err != nil {
		return webStartupRun{}, err
	}
	defer page.Close()
	if err := page.Navigate(url); err != nil {
		return webStartupRun{}, err
	}
	if err := page.WaitFor(`typeof fgeBootTimes!=="undefined"&&fgeBootTimes.readyAt>=0`, 120*time.Second); err != nil {
		return webStartupRun{}, fmt.Errorf("「タッチして開始」が出ない: %v", err)
	}
	if profile != "" {
		for _, c := range []struct {
			m string
			p any
		}{{"Profiler.enable", nil}, {"Profiler.setSamplingInterval", map[string]any{"interval": 100}}, {"Profiler.start", nil}} {
			if _, err := page.Call(c.m, c.p, 10*time.Second); err != nil {
				return webStartupRun{}, err
			}
		}
	}
	if o.Tap == "waiting" {
		if err := page.WaitFor(`fgeBootTimes.gateAt>=0`, 60*time.Second); err != nil {
			return webStartupRun{}, fmt.Errorf("wasm が最初の present の前で待つ印（gateAt）が立たない（押す前に main を回す頁でない・または 60 秒で届かない）: %v", err)
		}
		time.Sleep(300 * time.Millisecond)
	} else {
		time.Sleep(delay)
	}
	var phase string
	_ = page.Eval(`fgeSplash.phase`, &phase)
	for i := 0; i < 100; i++ {
		_ = page.PressKey("Enter", 0)
		var tapped bool
		_ = page.Eval(`fgeBootTimes.tapAt>=0`, &tapped)
		if tapped {
			break
		}
		time.Sleep(20 * time.Millisecond)
	}
	if err := page.WaitFor(`fgeBootTimes.firstPresentAt>=0||!!document.getElementById("fge-error").textContent`, 120*time.Second); err != nil {
		return webStartupRun{}, fmt.Errorf("押した後に最初の絵が出ない: %v", err)
	}
	time.Sleep(3500 * time.Millisecond)
	var raw webStartupRaw
	if err := page.Eval(webStartupRead, &raw); err != nil {
		return webStartupRun{}, err
	}
	if profile != "" {
		res, err := page.Call("Profiler.stop", nil, 120*time.Second)
		if err != nil {
			return webStartupRun{}, err
		}
		var p struct {
			Profile json.RawMessage `json:"profile"`
		}
		if json.Unmarshal(res, &p) == nil {
			_ = os.WriteFile(profile, p.Profile, 0o644)
		}
	}
	return webStartupOf(raw, phase), nil
}

// webStartupMedian は数の欄ごとの中央値（回の数が偶数なら上の方）。
func webStartupMedian(runs []webStartupRun) map[string]float64 {
	cols := map[string]func(webStartupRun) float64{
		"readyToTapMs": func(r webStartupRun) float64 { return r.ReadyToTapMs }, "tapToPresentMs": func(r webStartupRun) float64 { return r.TapToPresentMs },
		"tapToNextMs": func(r webStartupRun) float64 { return r.TapToNextMs }, "tapToFirstFrameMs": func(r webStartupRun) float64 { return r.TapToFirstFrameMs },
		"gateWaitMs": func(r webStartupRun) float64 { return r.GateWaitMs }, "preTapLongMaxMs": func(r webStartupRun) float64 { return r.PreTapLongMax },
		"preTapBusyMs": func(r webStartupRun) float64 { return r.PreTapBusyMs }, "postTap3sBusyMs": func(r webStartupRun) float64 { return r.PostTap3sBusyMs },
	}
	med := map[string]float64{}
	for name, f := range cols {
		xs := make([]float64, 0, len(runs))
		for _, r := range runs {
			xs = append(xs, f(r))
		}
		sort.Float64s(xs)
		med[name] = float64(int(xs[len(xs)/2]*10)) / 10
	}
	return med
}
