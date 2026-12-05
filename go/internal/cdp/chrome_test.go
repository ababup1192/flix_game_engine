package cdp

import (
	"encoding/json"
	"os"
	"path/filepath"
	"strings"
	"testing"
	"time"

	"github.com/ababup1192/flix_game_engine/go/internal/cdp/cdptest"
)

// この中のテストは t.Setenv（FGE_CHROME と偽の Chrome の動き）を使うので t.Parallel を呼ばない。

func fakeBrowser(t *testing.T, script cdptest.Script, mode cdptest.Mode, timeout time.Duration) (*cdptest.Server, *browser, error) {
	t.Helper()
	srv := cdptest.NewServer(t, script)
	exe := cdptest.UseFakeChrome(t, srv, mode)
	b, err := launchChrome(exe, 640, 480, []string{"--disable-gpu"}, timeout)
	return srv, b, err
}

func TestFindChromeTakesFGEChromeFirst(t *testing.T) {
	exe := filepath.Join(t.TempDir(), "chrome")
	if err := os.WriteFile(exe, []byte("#!/bin/sh\n"), 0o755); err != nil {
		t.Fatal(err)
	}
	t.Setenv(EnvChrome, exe)
	got, err := FindChrome()
	if err != nil || got != exe {
		t.Fatalf("got %q, %v", got, err)
	}
}

func TestFindChromeIgnoresDirectoryInFGEChrome(t *testing.T) {
	dir := t.TempDir()
	t.Setenv(EnvChrome, dir)
	if got, _ := FindChrome(); got == dir {
		t.Fatalf("directory was accepted: %q", got)
	}
}

func TestChromeCandidatesListFGEChromeAtTheTop(t *testing.T) {
	t.Setenv(EnvChrome, "/x/chrome")
	if c := chromeCandidates(); c[0] != "/x/chrome" {
		t.Fatalf("first candidate %q", c[0])
	}
}

func TestLaunchChromeReadsPortFileAndPassesArgs(t *testing.T) {
	srv, b, err := fakeBrowser(t, cdptest.Script{}, cdptest.ModeNormal, 10*time.Second)
	if err != nil {
		t.Fatal(err)
	}
	defer b.stop()
	if b.port != srv.Port() || !strings.HasSuffix(b.browserWS, cdptest.BrowserPath) {
		t.Fatalf("port %d browserWS %q", b.port, b.browserWS)
	}
	args := srv.ChromeArgs()
	if len(args) != 1 {
		t.Fatalf("args %v", args)
	}
	got := strings.Join(args[0], " ")
	for _, want := range []string{"--window-size=640,480", "--disable-gpu", "--user-data-dir=" + b.userDataDir} {
		if !strings.Contains(got, want) {
			t.Errorf("%q not in %q", want, got)
		}
	}
	if last := args[0][len(args[0])-1]; last != "about:blank" {
		t.Errorf("last arg %q", last)
	}
}

func TestLaunchChromeReportsEarlyExitWithOutputTail(t *testing.T) {
	_, _, err := fakeBrowser(t, cdptest.Script{}, cdptest.ModeExit, 10*time.Second)
	if err == nil || !strings.Contains(err.Error(), "起きてすぐ止まった") || !strings.Contains(err.Error(), "refusing to start") {
		t.Fatalf("err %v", err)
	}
}

func TestLaunchChromeTimesOutWithoutPortFile(t *testing.T) {
	start := time.Now()
	_, _, err := fakeBrowser(t, cdptest.Script{}, cdptest.ModeNoPort, 300*time.Millisecond)
	if err == nil || !strings.Contains(err.Error(), "口が 300ms 以内に開かない") {
		t.Fatalf("err %v", err)
	}
	// 口が無いので Browser.close を送れず、stop は 5 秒待ってから組へ SIGKILL する。
	if d := time.Since(start); d < 5*time.Second {
		t.Errorf("returned in %s, before stop's 5 s wait", d)
	}
}

func TestPageWSReturnsThePageSocket(t *testing.T) {
	_, b, err := fakeBrowser(t, cdptest.Script{}, cdptest.ModeNormal, 10*time.Second)
	if err != nil {
		t.Fatal(err)
	}
	defer b.stop()
	ws, err := b.pageWS(2 * time.Second)
	if err != nil || !strings.Contains(ws, "/devtools/page/") {
		t.Fatalf("ws %q err %v", ws, err)
	}
}

func TestPageWSExplainsMissingPage(t *testing.T) {
	_, b, err := fakeBrowser(t, cdptest.Script{}, cdptest.ModeNoPage, 10*time.Second)
	if err != nil {
		t.Fatal(err)
	}
	defer b.stop()
	_, err = b.pageWS(200 * time.Millisecond)
	if err == nil || !strings.Contains(err.Error(), "exited=false /json/version=200 OK") {
		t.Fatalf("err %v", err)
	}
}

func TestStopAsksBrowserCloseAndRemovesProfile(t *testing.T) {
	srv, b, err := fakeBrowser(t, cdptest.Script{}, cdptest.ModeNormal, 10*time.Second)
	if err != nil {
		t.Fatal(err)
	}
	start := time.Now()
	b.stop()
	if d := time.Since(start); d > 4*time.Second {
		t.Errorf("stop took %s: the child did not end on Browser.close", d)
	}
	if !cdptest.Has(srv.Calls(), "Browser.close") {
		t.Errorf("calls %s", cdptest.Methods(srv.Calls()))
	}
	if _, err := os.Stat(b.userDataDir); !os.IsNotExist(err) {
		t.Errorf("profile dir left: %v", err)
	}
	select {
	case <-b.exited:
	default:
		t.Error("child still running")
	}
}

func TestStopKillsAChromeThatIgnoresBrowserClose(t *testing.T) {
	srv, b, err := fakeBrowser(t, cdptest.Script{}, cdptest.ModeStubborn, 10*time.Second)
	if err != nil {
		t.Fatal(err)
	}
	start := time.Now()
	b.stop()
	if d := time.Since(start); d < 5*time.Second {
		t.Errorf("stop took %s, before the 5 s wait for Browser.close", d)
	}
	if !cdptest.Has(srv.Calls(), "Browser.close") {
		t.Errorf("calls %s", cdptest.Methods(srv.Calls()))
	}
	select {
	case <-b.exited:
	default:
		t.Error("child survived SIGKILL")
	}
}

func fakePixel() json.RawMessage {
	// 1x1・top-left・赤 1 画素（255,0,0,255）
	return json.RawMessage(`{"width":1,"height":1,"origin":"top-left","renderer":"Fake","rgba":"/wAA/w=="}`)
}

func TestCaptureThroughFakeReadsPayloadAndNavigates(t *testing.T) {
	srv := cdptest.NewServer(t, cdptest.Script{
		Payload: fakePixel(),
		Eval:    map[string]json.RawMessage{"1+2": json.RawMessage("3")},
	})
	cdptest.UseFakeChrome(t, srv, cdptest.ModeNormal)
	res, err := Capture(Options{URL: "http://example.test/p", Eval: "1+2", InitScript: "window.x=1", Wait: 5 * time.Second})
	if err != nil {
		t.Fatal(err)
	}
	if r, g, b, _ := res.Image.At(0, 0).RGBA(); r>>8 != 255 || g != 0 || b != 0 || res.Renderer != "Fake" || string(res.Eval) != "3" {
		t.Fatalf("pixel %d %d %d renderer %q eval %s", r, g, b, res.Renderer, res.Eval)
	}
	if res.Version != "FakeChrome/1.0" {
		t.Errorf("version %q", res.Version)
	}
	calls := srv.Calls()
	var order []string
	for _, c := range calls {
		if c.Method == "Page.addScriptToEvaluateOnNewDocument" || c.Method == "Page.navigate" {
			order = append(order, c.Method)
		}
	}
	if strings.Join(order, ",") != "Page.addScriptToEvaluateOnNewDocument,Page.navigate" {
		t.Errorf("order %v", order)
	}
	if !cdptest.Has(calls, "Browser.close") {
		t.Errorf("calls %s", cdptest.Methods(calls))
	}
}

func TestCaptureThroughFakeStopsOnPageError(t *testing.T) {
	srv := cdptest.NewServer(t, cdptest.Script{Ready: cdptest.PageError("boom")})
	cdptest.UseFakeChrome(t, srv, cdptest.ModeNormal)
	_, err := Capture(Options{URL: "http://example.test/", Wait: 5 * time.Second})
	if err == nil || !strings.Contains(err.Error(), "boom") {
		t.Fatalf("err %v", err)
	}
}

func TestCaptureThroughFakeTimesOutWhenNeverReady(t *testing.T) {
	srv := cdptest.NewServer(t, cdptest.Script{Ready: cdptest.Never()})
	cdptest.UseFakeChrome(t, srv, cdptest.ModeNormal)
	_, err := Capture(Options{URL: "http://example.test/", Wait: 200 * time.Millisecond})
	if err == nil || !strings.Contains(err.Error(), "fgeCaptureReady が true にならない") {
		t.Fatalf("err %v", err)
	}
}

func dialogCalls(calls []cdptest.Call) int {
	n := 0
	for _, c := range calls {
		if c.Method == "Page.handleJavaScriptDialog" && strings.Contains(string(c.Params), `"accept":true`) {
			n++
		}
	}
	return n
}

// 開いた dialog は次の call が読んだ時に OK で閉じられ、その call 自体の返事は壊れない。
func TestDialogEventAfterAReplyIsAcceptedByTheNextCall(t *testing.T) {
	srv := cdptest.NewServer(t, cdptest.Script{
		Events: map[string][]cdptest.Event{"Page.navigate": {{Method: "Page.javascriptDialogOpening"}}},
		Eval:   map[string]json.RawMessage{"1+1": json.RawMessage("2")},
	})
	cdptest.UseFakeChrome(t, srv, cdptest.ModeNormal)
	p, err := OpenPage(PageOptions{})
	if err != nil {
		t.Fatal(err)
	}
	defer p.Close()
	if err := p.Navigate("http://example.test/"); err != nil {
		t.Fatal(err)
	}
	var v int
	if err := p.Eval("1+1", &v); err != nil || v != 2 {
		t.Fatalf("v %d err %v", v, err)
	}
	if n := dialogCalls(srv.Calls()); n != 1 {
		t.Errorf("accepted %d times", n)
	}
}

// alert の最中の頁と同じ順（event が先・dialog を閉じるまで返事が来ない）でも評価が返る。
func TestDialogEventBeforeTheReplyUnblocksTheEvaluate(t *testing.T) {
	srv := cdptest.NewServer(t, cdptest.Script{
		Events: map[string][]cdptest.Event{"Runtime.evaluate": {{Method: "Page.javascriptDialogOpening", Blocks: true}}},
		Eval:   map[string]json.RawMessage{"alert(1)": json.RawMessage("7")},
	})
	cdptest.UseFakeChrome(t, srv, cdptest.ModeNormal)
	p, err := OpenPage(PageOptions{})
	if err != nil {
		t.Fatal(err)
	}
	defer p.Close()
	var v int
	if err := p.Eval("alert(1)", &v); err != nil || v != 7 {
		t.Fatalf("v %d err %v", v, err)
	}
	if n := dialogCalls(srv.Calls()); n != 1 {
		t.Errorf("accepted %d times", n)
	}
}
