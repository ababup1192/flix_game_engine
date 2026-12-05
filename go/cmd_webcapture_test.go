package main

import (
	"encoding/json"
	"os"
	"path/filepath"
	"regexp"
	"strings"
	"testing"

	"github.com/ababup1192/flix_game_engine/go/internal/cdp/cdptest"
)

func TestParseSizeAcceptsWxH(t *testing.T) {
	w, h, ok := parseSize("640x360")
	if !ok || w != 640 || h != 360 {
		t.Fatalf("got %d %d %v", w, h, ok)
	}
}

func TestParseSizeRejectsMissingHeight(t *testing.T) {
	if _, _, ok := parseSize("640"); ok {
		t.Fatal("want reject")
	}
}

func TestWebCaptureNeedsURLAndOutput(t *testing.T) {
	var out, errOut strings.Builder
	if code := cmdWebCapture(&out, &errOut, []string{"http://127.0.0.1:1/"}); code != 2 {
		t.Fatalf("code = %d", code)
	}
}

func TestWebCaptureRejectsUnknownFlag(t *testing.T) {
	var out, errOut strings.Builder
	if code := cmdWebCapture(&out, &errOut, []string{"u", "o.png", "--fast"}); code != 2 {
		t.Fatalf("code = %d", code)
	}
}

// webCaptureScript は 1×1 の絵を返し、console の積み場（webConsoleErrorsEval）には lines を返す偽の頁の台本。
func webCaptureScript(lines string) cdptest.Script {
	return cdptest.Script{
		Payload: json.RawMessage(`{"width":1,"height":1,"rgba":"AAAA/w=="}`),
		Eval:    map[string]json.RawMessage{webConsoleErrorsEval: json.RawMessage(lines)},
	}
}

// runWebCaptureOnFake は偽の Chrome と偽サーバへ cmdWebCapture を通し、終了コード・標準出力・受けた命令を返す。
// html は --dir で配る index.html の中身。t.Setenv なので並列にしない。
func runWebCaptureOnFake(t *testing.T, script cdptest.Script, html string, extra ...string) (code int, out string, calls []cdptest.Call) {
	t.Helper()
	srv := cdptest.NewServer(t, script)
	cdptest.UseFakeChrome(t, srv, cdptest.ModeNormal)
	dir := t.TempDir()
	if err := os.WriteFile(filepath.Join(dir, "index.html"), []byte(html), 0o644); err != nil {
		t.Fatal(err)
	}
	args := append([]string{"index.html", filepath.Join(t.TempDir(), "o.png"), "--dir", dir, "--dev", "capture:3", "--wait", "20"}, extra...)
	var o, e strings.Builder
	code = cmdWebCapture(&o, &e, args)
	return code, o.String() + e.String(), srv.Calls()
}

func navigatedURL(t *testing.T, calls []cdptest.Call) string {
	t.Helper()
	for _, c := range calls {
		if c.Method == "Page.navigate" {
			var p struct{ URL string }
			if err := json.Unmarshal(c.Params, &p); err != nil {
				t.Fatal(err)
			}
			return p.URL
		}
	}
	t.Fatal("Page.navigate が呼ばれていない")
	return ""
}

func initSources(calls []cdptest.Call) string {
	var all strings.Builder
	for _, c := range calls {
		if c.Method == "Page.addScriptToEvaluateOnNewDocument" {
			all.Write(c.Params)
		}
	}
	return all.String()
}

func TestWebCaptureDevGivesOldKeysToOldEnginePage(t *testing.T) {
	code, out, calls := runWebCaptureOnFake(t, webCaptureScript("[]"), "<p>old</p>")
	if code != 0 {
		t.Fatalf("code=%d %s", code, out)
	}
	if u := navigatedURL(t, calls); !strings.HasSuffix(u, "/index.html?capture=3") || strings.Contains(initSources(calls), "fgeDev") {
		t.Errorf("頁の旗の読み手が無い頁には URL の旧キーで届くはず: %s", u)
	}
}

func TestWebCaptureDevGivesFgeDevToPageWithSwitchesReader(t *testing.T) {
	code, out, calls := runWebCaptureOnFake(t, webCaptureScript("[]"), "<script>function fgePageSwitches() {}</script>")
	if code != 0 {
		t.Fatalf("code=%d %s", code, out)
	}
	if u := navigatedURL(t, calls); strings.Contains(u, "?") || !strings.Contains(initSources(calls), `\"capture\":3`) {
		t.Errorf("旗の読み手を持つ頁には window.fgeDev の InitScript で届くはず: %s %s", u, initSources(calls))
	}
}

func TestSplitAllowedConsoleKeepsUnmatchedLines(t *testing.T) {
	bad, allowed := splitAllowedConsole(
		[]string{"WebFs fail-open: a を書かないに替えました — b", "java.lang.NoSuchMethodError: x"},
		[]*regexp.Regexp{regexp.MustCompile(` fail-open: `)})
	if len(bad) != 1 || bad[0] != "java.lang.NoSuchMethodError: x" || len(allowed) != 1 {
		t.Fatalf("bad=%v allowed=%v", bad, allowed)
	}
}

func TestWebCaptureConsoleAllowNeedsConsoleErrors(t *testing.T) {
	var out, errOut strings.Builder
	if code := cmdWebCapture(&out, &errOut, []string{"u", "o.png", "--console-allow", "x"}); code != 2 {
		t.Fatalf("code = %d", code)
	}
}

func TestWebCaptureConsoleErrorsFailsOnUncaughtRejection(t *testing.T) {
	code, out, calls := runWebCaptureOnFake(t, webCaptureScript(`["unhandledrejection: Error: ClassNotFound y"]`), "<p>x</p>", "--console-errors")
	if code != 1 || !strings.Contains(out, "unhandledrejection") {
		t.Fatalf("積まれた行があれば exit 1 で行を出すはず: %d %s", code, out)
	}
	if !strings.Contains(initSources(calls), "fgeConsoleErrors") {
		t.Error("--console-errors は積み場の InitScript を頁へ入れるはず")
	}
}

func TestWebCaptureConsoleAllowSkipsMatchedLine(t *testing.T) {
	code, out, _ := runWebCaptureOnFake(t, webCaptureScript(`["WebFs fail-open: a を書かないに替えました"]`), "<p>x</p>", "--console-errors", "--console-allow", "^WebFs fail-open: ")
	if code != 0 || !strings.Contains(out, "数えない: WebFs fail-open") {
		t.Fatalf("--console-allow に当たる行だけなら通るはず: %d %s", code, out)
	}
}

func TestWebCaptureConsoleErrorsPassesCleanPage(t *testing.T) {
	if code, out, _ := runWebCaptureOnFake(t, webCaptureScript("[]"), "<p>x</p>", "--console-errors"); code != 0 {
		t.Fatalf("積まれた行が無ければ通るはず: %d %s", code, out)
	}
}

func TestWebCaptureConsoleErrorsFailsOnConsoleError(t *testing.T) {
	code, out, _ := runWebCaptureOnFake(t, webCaptureScript(`["java.lang.NoSuchMethodError: x"]`), "<p>x</p>", "--console-errors")
	if code != 1 || !strings.Contains(out, "NoSuchMethodError") {
		t.Fatalf("積まれた行があれば exit 1 で行を出すはず: %d %s", code, out)
	}
}
