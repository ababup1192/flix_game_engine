package main

import (
	"encoding/json"
	"errors"
	"os"
	"path/filepath"
	"strings"
	"testing"
	"time"

	"github.com/ababup1192/flix_game_engine/go/internal/cdp"
	"github.com/ababup1192/flix_game_engine/go/internal/cdp/cdptest"
)

// 頁の旗の読み手を持つ頁の印（fgePageSwitches）だけを書く。openURL が旗を window.fgeDev で渡すか URL のクエリで渡すかを、この印で決める。
func writeWebCheckPage(t *testing.T) string {
	t.Helper()
	dir := t.TempDir()
	if err := os.WriteFile(filepath.Join(dir, "index.html"), []byte("<script>function fgePageSwitches() {}</script>"), 0o644); err != nil {
		t.Fatal(err)
	}
	return dir
}

// useFakeCapture は captureWeb を fn へ差し、渡った Options を記録する。
// FGE_CHROME は存在するファイルへ向ける（Chrome を探す所を通すだけで、起こされはしない）。t.Setenv なので並列にしない。
func useFakeCapture(t *testing.T, fn func(call int, opt cdp.Options) (*cdp.Result, error)) *[]cdp.Options {
	t.Helper()
	exe, err := os.Executable()
	if err != nil {
		t.Fatal(err)
	}
	t.Setenv(cdp.EnvChrome, exe)
	var calls []cdp.Options
	prev := captureWeb
	captureWeb = func(opt cdp.Options) (*cdp.Result, error) {
		calls = append(calls, opt)
		return fn(len(calls), opt)
	}
	t.Cleanup(func() { captureWeb = prev })
	return &calls
}

func TestCheckWebLoadsOpensDefaultAndWebGl2Pages(t *testing.T) {
	calls := useFakeCapture(t, func(int, cdp.Options) (*cdp.Result, error) { return &cdp.Result{}, nil })
	if skipped, err := checkWebLoads(writeWebCheckPage(t), 3, 20*time.Second); err != nil || skipped != "" {
		t.Fatalf("skipped=%q err=%v", skipped, err)
	}
	if len(*calls) != 2 {
		t.Fatalf("backend ごとに 2 回開くはず: %d 回", len(*calls))
	}
	first, second := (*calls)[0], (*calls)[1]
	if strings.Contains(first.InitScript, "webgl2") || !strings.Contains(second.InitScript, `"backend":"webgl2"`) {
		t.Errorf("2 回目だけ WebGL2 の旗が付くはず: %q / %q", first.InitScript, second.InitScript)
	}
	if !strings.Contains(first.InitScript, `"capture":3`) || first.Wait != 20*time.Second || !strings.HasSuffix(first.URL, "/index.html") {
		t.Errorf("3 コマ・待ちの上限・index.html が渡るはず: %+v", first)
	}
}

func TestCheckWebLoadsFailsWhenPageStops(t *testing.T) {
	calls := useFakeCapture(t, func(int, cdp.Options) (*cdp.Result, error) { return nil, errors.New("wasm を読めません") })
	_, err := checkWebLoads(writeWebCheckPage(t), 3, 20*time.Second)
	if err == nil || !strings.Contains(err.Error(), "wasm を読めません") || strings.Contains(err.Error(), "WebGL2 の頁") || len(*calls) != 1 {
		t.Fatalf("既定の頁で止まったら WebGL2 へ進まずその誤りで止まるはず: %v（%d 回）", err, len(*calls))
	}
}

func TestCheckWebLoadsFailsWhenOnlyWebGl2PageStops(t *testing.T) {
	useFakeCapture(t, func(call int, _ cdp.Options) (*cdp.Result, error) {
		if call == 2 {
			return nil, errors.New("WebGL2 の道で止まった")
		}
		return &cdp.Result{}, nil
	})
	_, err := checkWebLoads(writeWebCheckPage(t), 3, 20*time.Second)
	if err == nil || !strings.Contains(err.Error(), "WebGL2 の頁") {
		t.Fatalf("WebGL2 の頁だけで止まる時も止まるはず: %v", err)
	}
}

func TestCheckWebLoadsRecordingReadsUsedAssetsFromTitlePage(t *testing.T) {
	calls := useFakeCapture(t, func(call int, opt cdp.Options) (*cdp.Result, error) {
		if call == 1 && opt.Eval == "window.fgeUsedAssets || null" {
			return &cdp.Result{Eval: json.RawMessage(`{"frame":5,"texture":{"title":1}}`)}, nil
		}
		return &cdp.Result{}, nil
	})
	_, used, err := checkWebLoadsRecording(writeWebCheckPage(t), 3, 5, 20*time.Second)
	if err != nil || used == nil || used.Texture["title"] != 1 {
		t.Fatalf("既定の頁の記録を受け取るはず: used=%+v err=%v", used, err)
	}
	if !strings.Contains((*calls)[0].InitScript, `"usedAssets":true`) || (*calls)[1].Eval != "" {
		t.Errorf("記録は既定の頁だけで取るはず: %q / %q", (*calls)[0].InitScript, (*calls)[1].Eval)
	}
}

func TestCheckWebLoadsRecordingReturnsNilWhenPageHasNoRecord(t *testing.T) {
	useFakeCapture(t, func(int, cdp.Options) (*cdp.Result, error) { return &cdp.Result{Eval: json.RawMessage("null")}, nil })
	if _, used, err := checkWebLoadsRecording(writeWebCheckPage(t), 3, 5, 20*time.Second); err != nil || used != nil {
		t.Fatalf("記録を持たない頁（古い engine）の used は nil のはず: used=%+v err=%v", used, err)
	}
}

func TestCheckWebLoadsRejectsMalformedUsedAssets(t *testing.T) {
	useFakeCapture(t, func(int, cdp.Options) (*cdp.Result, error) { return &cdp.Result{Eval: json.RawMessage(`"x"`)}, nil })
	if _, _, err := checkWebLoadsRecording(writeWebCheckPage(t), 3, 5, 20*time.Second); err == nil {
		t.Fatal("形の違う記録は止まるはず")
	}
}

func TestCheckWebLoadsWithoutSeamLaunchesTheChrome(t *testing.T) {
	cdptest.UseFakeChrome(t, cdptest.NewServer(t, cdptest.Script{}), cdptest.ModeExit)
	if _, err := checkWebLoads(writeWebCheckPage(t), 3, 5*time.Second); err == nil {
		t.Fatal("seam を差さなければ本物の経路で Chrome を起こし、偽が断れば止まるはず")
	}
}

func TestWebMissingTitleCountsStoppedWaitsAndGaveUp(t *testing.T) {
	var b strings.Builder
	writeWebMissingTitle(&b, &webMissingReport{
		Waits: []webMissingWait{{Kind: "stopped", Names: []string{"bg"}, Frames: 30}, {Kind: "pressed", Names: []string{"bg2"}}},
		Skips: []webMissingSkip{{Name: "bg3", Why: "gaveUp"}, {Name: "se", Why: "skip"}},
	}, 120)
	if !strings.Contains(b.String(), "止まった待ち 1 回・押した時の待ち 1 回・描かずに / 鳴らさずに進んだ名前 2 個（うち待つはずの物 1 個）") {
		t.Errorf("数が違う:\n%s", b.String())
	}
}
