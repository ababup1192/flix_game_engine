package syncagents

import (
	"encoding/json"
	"os"
	"path/filepath"
	"strings"
	"testing"
)

const engineLocal = `{"rules":[{"id":"core","pattern":"x","hint":"y"}],"exempt":{"plugins/a.flix::r":"engine の理由"}}`

func localFixture(t *testing.T) (root, game, local string) {
	t.Helper()
	root = fixture(t)
	game = t.TempDir()
	manifest := filepath.Join(root, "agents-pack", "manifest.json")
	data, err := os.ReadFile(manifest)
	if err != nil {
		t.Fatal(err)
	}
	var m map[string]any
	if err := json.Unmarshal(data, &m); err != nil {
		t.Fatal(err)
	}
	dirs, _ := m["copyDirs"].([]any)
	m["copyDirs"] = append(dirs, map[string]any{"src": "conf", "dst": "conf"})
	data, _ = json.Marshal(m)
	write(t, root, "agents-pack/manifest.json", string(data), 0o644)
	write(t, root, "conf/forbid.json", "{}\n", 0o644)
	write(t, root, "conf/forbid.local.json", engineLocal, 0o644)
	return root, game, filepath.Join(game, "conf", "forbid.local.json")
}

// distribute は、*.local.json も配っていた版が body を置いた状態を作る。
func distribute(t *testing.T, root, game, body string) {
	t.Helper()
	run(t, root, "--game", game)
	write(t, game, "conf/forbid.local.json", body, 0o644)
	path := filepath.Join(game, ".agents-pack.json")
	data, err := os.ReadFile(path)
	if err != nil {
		t.Fatal(err)
	}
	var f ledgerFile
	if err := json.Unmarshal(data, &f); err != nil {
		t.Fatal(err)
	}
	f.Dirs["conf"] = append(f.Dirs["conf"], "forbid.local.json")
	data, _ = json.Marshal(f)
	write(t, game, ".agents-pack.json", string(data), 0o644)
}

func TestSyncDoesNotDistributeLocalRules(t *testing.T) {
	root, game, local := localFixture(t)
	run(t, root, "--game", game)
	if _, err := os.Stat(local); err == nil {
		t.Error("engine の forbid.local.json をゲームへ配った")
	}
	if _, err := os.Stat(filepath.Join(game, "conf", "forbid.json")); err != nil {
		t.Error("forbid.json まで配られていない")
	}
}

// ゲームが自分で書いた物は、何度配っても 1 バイトも変わらない。
func TestSyncKeepsGameLocalRules(t *testing.T) {
	root, game, local := localFixture(t)
	body := `{"exempt":{"src/A.flix::r":"ゲームの理由"}}`
	write(t, game, "conf/forbid.local.json", body, 0o644)
	run(t, root, "--game", game)
	run(t, root, "--game", game)
	if got, _ := os.ReadFile(local); string(got) != body {
		t.Errorf("ゲームの forbid.local.json が変わった: %s", got)
	}
}

func TestSyncRemovesDistributedLocalRules(t *testing.T) {
	root, game, local := localFixture(t)
	distribute(t, root, game, engineLocal)
	run(t, root, "--game", game)
	if _, err := os.Stat(local); err == nil {
		t.Error("engine だけの写しが残っている")
	}
}

func TestSyncKeepsGameRowsInDistributedLocalRules(t *testing.T) {
	root, game, local := localFixture(t)
	distribute(t, root, game, `{"rules":[{"id":"core","pattern":"x","hint":"y"},{"id":"mine","pattern":"a<b","hint":"z"}],
		"exempt":{"plugins/a.flix::r":"engine の理由","`+retiredExempt[0]+`":"昔の理由","src/A.flix::r":"ゲームの理由"}}`)
	run(t, root, "--game", game)
	run(t, root, "--game", game)
	data, err := os.ReadFile(local)
	if err != nil {
		t.Fatal("ゲームの行ごと消した")
	}
	got := strings.Join(strings.Fields(string(data)), "")
	want := `{"exempt":{"src/A.flix::r":"ゲームの理由"},"rules":[{"id":"mine","pattern":"a<b","hint":"z"}]}`
	if got != want {
		t.Errorf("残った行が違う:\n got %s\nwant %s", got, want)
	}
}

func TestSyncLeavesUnreadableLocalRules(t *testing.T) {
	root, game, local := localFixture(t)
	distribute(t, root, game, "{壊れている")
	out, _, _ := run(t, root, "--game", game)
	if got, _ := os.ReadFile(local); string(got) != "{壊れている" {
		t.Error("読めないファイルを書き換えた")
	}
	if !strings.Contains(out, "注意: conf/forbid.local.json を読めない") {
		t.Errorf("知らせが出ていない: %q", out)
	}
}
