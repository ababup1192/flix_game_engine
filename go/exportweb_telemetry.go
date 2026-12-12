package main

import (
	"fmt"
	"os"
	"path/filepath"
	"strings"
)

// telemetryDraftReason は --telemetry の書き出しの draft の理由（束の draftReasons・web-check の赤の字に出る）。
const telemetryDraftReason = "telemetry の書き出し"

// webEntryCallees は web/WebMain.flix が開発の道具の組を渡す呼び先（ゲームの入口は 2 通り）。
// WhyNot: 実行時の旗で選ばせない — 出す版から telemetry の組へ届かないよう、書き出しの時に字を替える（docs/flix-conventions.md の層を置く物差し）。
var webEntryCallees = []string{"WebLayer.devTools()", "App.DevTools.none()"}

const webEntryTelemetryCallee = "WebLayer.devToolsTelemetry()"
const webEntryLiveDemoCallee = "WebLayer.devToolsLiveDemo()"

func replaceDevToolsCallee(entry, targetCallee, flagName string) (string, error) {
	lines := strings.Split(entry, "\n")
	found := 0
	for i, line := range lines {
		code, comment := line, ""
		if at := strings.Index(line, "//"); at >= 0 {
			code, comment = line[:at], line[at:]
		}
		for _, callee := range webEntryCallees {
			if n := strings.Count(code, callee); n > 0 {
				found += n
				code = strings.ReplaceAll(code, callee, targetCallee)
			}
		}
		lines[i] = code + comment
	}
	if found != 1 {
		return "", fmt.Errorf("%s: web/WebMain.flix に %s のどちらかがちょうど 1 つ要る（見つかったのは %d）。\n"+
			"  次: App.launchWithDevTools へ渡す所を 1 か所にする", flagName, strings.Join(webEntryCallees, " か "), found)
	}
	return strings.Join(lines, "\n"), nil
}

// telemetryEntryOf は WebMain の字 entry の、開発の道具の組の呼び先（合わせて 1 回ちょうど）を telemetry の組に替えた字を返す。
func telemetryEntryOf(entry string) (string, error) {
	return replaceDevToolsCallee(entry, webEntryTelemetryCallee, "--telemetry")
}

// liveDemoEntryOf は WebMain の字 entry の、開発の道具の組の呼び先を非 draft の Live Editor デモ組へ替えた字を返す。
func liveDemoEntryOf(entry string) (string, error) {
	return replaceDevToolsCallee(entry, webEntryLiveDemoCallee, "--with-live-editor")
}

// useLiveDemoEntry は作業フォルダへ写した WebMain の呼び先を devToolsLiveDemo に替える。
func useLiveDemoEntry(p exportWebPaths) error {
	path := filepath.Join(p.Project, "src", "WebMain.flix")
	raw, err := os.ReadFile(path)
	if err != nil {
		return fmt.Errorf("--with-live-editor: 写した WebMain.flix を読めない: %v", err)
	}
	rewritten, err := liveDemoEntryOf(string(raw))
	if err != nil {
		return err
	}
	return os.WriteFile(path, []byte(rewritten), 0o644)
}

// useTelemetryEntry は作業フォルダへ写した WebMain の呼び先を telemetry の組に替える（ゲームのフォルダのファイルは触らない）。
func useTelemetryEntry(p exportWebPaths) error {
	path := filepath.Join(p.Project, "src", "WebMain.flix")
	raw, err := os.ReadFile(path)
	if err != nil {
		return err
	}
	next, err := telemetryEntryOf(string(raw))
	if err != nil {
		return err
	}
	return os.WriteFile(path, []byte(next), 0o644)
}
