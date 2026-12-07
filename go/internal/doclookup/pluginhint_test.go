package doclookup

// 何を守るか: guide の出力の最後に Plugin の案内が 1 行だけ付き、当たった行は変わらず・減らず・隠れないこと。

import (
	"path/filepath"
	"strings"
	"testing"
)

func pluginEngine(t *testing.T) string {
	engine := guideEngine(t)
	write(t, filepath.Join(engine, "plugins", "talk", "plugin.json"),
		`{"name":"talk","summary":"Yarn の台本と会話の進行","code":"engine","uses":["core"],"requires":[],"engine":""}`)
	write(t, filepath.Join(engine, "plugins", "vitals", "plugin.json"),
		`{"name":"vitals","summary":"体力と無敵時間","code":"copy","uses":["core"],"requires":[],"engine":""}`)
	return engine
}

func TestGuidePluginHintIsTheLastLine(t *testing.T) {
	engine := pluginEngine(t)
	got, _ := guide(t, engine, "fog talk", GuideOptions{})
	lines := strings.Split(strings.TrimRight(got, "\n"), "\n")
	if last := lines[len(lines)-1]; last != "Plugin talk（engine 同梱）を使う: `bin/fge plugin add talk`" {
		t.Errorf("最後の 1 行: %q\n%s", last, got)
	}
	if !strings.Contains(got, "[guide:3d] 3D の霧 → Scene3d.fog") {
		t.Errorf("当たった行は変えない・隠さない:\n%s", got)
	}
}

func TestGuidePluginHintDoesNotChangeTheHitLines(t *testing.T) {
	with, _ := guide(t, pluginEngine(t), "fog", GuideOptions{})
	without, _ := guide(t, guideEngine(t), "fog", GuideOptions{})
	if with != without {
		t.Errorf("語が Plugin に当たらなければ出力は同じ:\n%s\n---\n%s", with, without)
	}
}

func TestPluginHintCopyUsesAdd(t *testing.T) {
	got, _ := guide(t, pluginEngine(t), "体力", GuideOptions{Prefix: "../engine/"})
	if !strings.Contains(got, "Plugin vitals（写して使う）: `bin/fge plugin add vitals`") || strings.Contains(got, "手で写す") {
		t.Errorf("copy も plugin add を案内:\n%s", got)
	}
}

func TestGuidePluginHintStaysWhenNothingElseHit(t *testing.T) {
	got, _ := guide(t, pluginEngine(t), "zzqq vitals", GuideOptions{})
	if !strings.Contains(got, "Plugin vitals") {
		t.Errorf("案内は当たりが無い時も付く:\n%s", got)
	}
}
