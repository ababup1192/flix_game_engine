package hooks

import (
	"os"
	"path/filepath"
	"strings"
	"testing"
	"time"
)

func testArtNudge() *ArtNudge {
	return &ArtNudge{
		Dirs: []string{"atelier", "assets"}, Suffix: ".sprite.json", StateDir: "build/art-nudge",
		ThrottleSec: 600, LogMaxBytes: 1 << 20, FallbackHistoryDir: "debug/history",
		ScriptPattern: `(?:^|[\s;&|(])python3?(?:\s+-[A-Za-z]+)*\s+(\S+\.py)\b`,
		Messages: ArtNudgeMessages{
			First: "FIRST {name} {count} {files} {script}", NoCritic: "NOCRITIC {name}",
			AfterCritic: "AFTER {name} r{round}", Renew: " RENEW",
		},
	}
}

// artGame は art nudge の規約だけを持つ一時のゲームの根。
func artGame(t *testing.T) (root string, cfg *ArtNudge) {
	t.Helper()
	root = t.TempDir()
	cfg = testArtNudge()
	return root, cfg
}

func writeAt(t *testing.T, root, rel, body string) {
	t.Helper()
	p := filepath.Join(root, rel)
	if err := os.MkdirAll(filepath.Dir(p), 0o755); err != nil {
		t.Fatal(err)
	}
	if err := os.WriteFile(p, []byte(body), 0o644); err != nil {
		t.Fatal(err)
	}
}

// nudge は PostToolUse の payload を流し、返ってきた文（無ければ空）を返す。
func nudge(t *testing.T, root string, cfg *ArtNudge, session, tool string, input map[string]any) string {
	t.Helper()
	return nudgeWith(t, root, cfg, Payload{"session_id": session, "tool_name": tool, "tool_input": input})
}

func nudgeWith(t *testing.T, root string, cfg *ArtNudge, p Payload) string {
	t.Helper()
	var out strings.Builder
	if code := artNudge(&out, root, "", cfg, p); code != 0 {
		t.Fatalf("code %d", code)
	}
	return out.String()
}

// 出荷した hooks.json の artNudge が読めて、最初の知らせに次の 1 手（rounds snap）が出る。
func TestArtNudgeShippedRulesNameNextStep(t *testing.T) {
	root := t.TempDir()
	run := func(session string, cmd string) string {
		var out strings.Builder
		RunArtNudge(&out, root, repoRoot(), payloadOf(t, map[string]any{"session_id": session, "tool_name": "Bash",
			"tool_input": map[string]any{"command": cmd}}))
		return out.String()
	}
	run("s1", "ls")
	writeAt(t, root, "atelier/hero.sprite.json", "1")
	got := run("s1", "python3 art/gen.py")
	if !strings.Contains(got, "bin/fge rounds snap gen atelier/hero.sprite.json art/gen.py") {
		t.Errorf("最初の知らせが次の 1 手を名指ししていない: %s", got)
	}
}

func TestArtNudgeFirstRunOnlyTakesFingerprints(t *testing.T) {
	root, cfg := artGame(t)
	writeAt(t, root, "assets/starter.sprite.json", `{"a":1}`)
	if got := nudge(t, root, cfg, "s1", "Bash", map[string]any{"command": "ls"}); got != "" {
		t.Errorf("セッションの最初の走りで知らせた: %s", got)
	}
	if got := nudge(t, root, cfg, "s1", "Bash", map[string]any{"command": "ls"}); got != "" {
		t.Errorf("変わっていないのに知らせた: %s", got)
	}
}

func TestArtNudgeNamesScriptBundleAndNeedsNothingElse(t *testing.T) {
	root, cfg := artGame(t)
	nudge(t, root, cfg, "s1", "Bash", map[string]any{"command": "ls"})
	writeAt(t, root, "atelier/a.sprite.json", `{"a":1}`)
	writeAt(t, root, "atelier/b.sprite.json", `{"b":1}`)
	got := nudge(t, root, cfg, "s1", "Bash", map[string]any{"command": "cd x && python3 -u art/gen.py"})
	for _, want := range []string{"FIRST gen 2", "atelier/a.sprite.json atelier/b.sprite.json", "art/gen.py"} {
		if !strings.Contains(got, want) {
			t.Errorf("知らせに %q が無い: %s", want, got)
		}
	}
}

func TestArtNudgeHeredocNamesFromChangedSprite(t *testing.T) {
	root, cfg := artGame(t)
	nudge(t, root, cfg, "s1", "Bash", map[string]any{"command": "ls"})
	writeAt(t, root, "atelier/hero.sprite.json", `{"a":1}`)
	got := nudge(t, root, cfg, "s1", "Bash", map[string]any{"command": "python3 - <<'EOF'\nprint(1)\nEOF"})
	if !strings.Contains(got, "FIRST hero 1 atelier/hero.sprite.json atelier/hero.sprite.json") {
		t.Errorf("台本が sprite.json 自身になっていない: %s", got)
	}
}

func TestArtNudgeThrottlesButAlwaysFirst(t *testing.T) {
	root, cfg := artGame(t)
	now := time.Date(2026, 1, 1, 0, 0, 0, 0, time.UTC)
	artNudgeNow = func() time.Time { return now }
	defer func() { artNudgeNow = time.Now }()
	nudge(t, root, cfg, "s1", "Bash", map[string]any{"command": "ls"})
	writeAt(t, root, "atelier/hero.sprite.json", `{"a":1}`)
	if nudge(t, root, cfg, "s1", "Write", map[string]any{"file_path": filepath.Join(root, "atelier/hero.sprite.json")}) == "" {
		t.Fatal("最初の 1 回は必ず出すはず")
	}
	now = now.Add(2 * time.Minute)
	writeAt(t, root, "atelier/hero.sprite.json", `{"a":2}`)
	if got := nudge(t, root, cfg, "s1", "Edit", map[string]any{"file_path": filepath.Join(root, "atelier/hero.sprite.json")}); got != "" {
		t.Errorf("10 分以内にもう一度知らせた: %s", got)
	}
	now = now.Add(11 * time.Minute)
	writeAt(t, root, "atelier/hero.sprite.json", `{"a":3}`)
	if got := nudge(t, root, cfg, "s1", "Edit", map[string]any{"file_path": filepath.Join(root, "atelier/hero.sprite.json")}); got == "" {
		t.Error("10 分たったのに知らせない")
	}
}

func TestArtNudgeTextFollowsRounds(t *testing.T) {
	root, cfg := artGame(t)
	nudge(t, root, cfg, "s1", "Bash", map[string]any{"command": "ls"})
	edit := func(body string) string {
		writeAt(t, root, "atelier/hero.sprite.json", body)
		return nudge(t, root, cfg, "s1", "Write", map[string]any{"file_path": filepath.Join(root, "atelier/hero.sprite.json")})
	}
	edit("1")
	hist := "debug/history/hero"
	writeAt(t, root, hist+"/r1.png", "png")
	if got := edit("2"); !strings.Contains(got, "NOCRITIC hero") {
		t.Errorf("r1 済み・批評なしの文が出ない: %s", got)
	}
	if got := edit("3"); got != "" {
		t.Errorf("批評なしの知らせが 2 回出た: %s", got)
	}
	writeAt(t, root, hist+"/r1.critic.md", "word")
	if got := edit("4"); !strings.Contains(got, "AFTER hero r1") {
		t.Errorf("批評済みの文が出ない: %s", got)
	}
	writeAt(t, root, hist+"/r2.png", "png")
	if got := edit("5"); got != "" {
		t.Errorf("r2 以降は黙るはず: %s", got)
	}
}

func TestArtNudgeNewSessionKeepsBundlesButDropsThrottle(t *testing.T) {
	root, cfg := artGame(t)
	nudge(t, root, cfg, "s1", "Bash", map[string]any{"command": "ls"})
	writeAt(t, root, "atelier/hero.sprite.json", "1")
	nudge(t, root, cfg, "s1", "Bash", map[string]any{"command": "python3 art/hero.py"})
	// 新しいセッションの最初の走りは取るだけ。その後の変更は間引きを数え直して出る。
	if got := nudge(t, root, cfg, "s2", "Bash", map[string]any{"command": "ls"}); got != "" {
		t.Errorf("新しいセッションの最初の走りで知らせた: %s", got)
	}
	writeAt(t, root, "atelier/hero.sprite.json", "2")
	if got := nudge(t, root, cfg, "s2", "Bash", map[string]any{"command": "python3 art/hero.py"}); got == "" {
		t.Error("新しいセッションで間引きが残っている")
	}
}

func TestArtNudgeRenewLineWhenBundleHalfReplaced(t *testing.T) {
	root, cfg := artGame(t)
	nudge(t, root, cfg, "s1", "Bash", map[string]any{"command": "ls"})
	writeAt(t, root, "atelier/a.sprite.json", "1")
	nudge(t, root, cfg, "s1", "Bash", map[string]any{"command": "python3 art/gen.py"})
	// 11 分たって、同じ名前の台本が別の絵（新しいファイル）を出した。
	artNudgeNow = func() time.Time { return time.Now().Add(time.Hour) }
	defer func() { artNudgeNow = time.Now }()
	writeAt(t, root, "atelier/b.sprite.json", "2")
	got := nudge(t, root, cfg, "s1", "Bash", map[string]any{"command": "python3 art/gen.py"})
	if !strings.Contains(got, "RENEW") {
		t.Errorf("入れ替わりの 1 行が無い: %s", got)
	}
}

func TestArtNudgeLogsNudgesWithSession(t *testing.T) {
	root, cfg := artGame(t)
	nudge(t, root, cfg, "s1", "Bash", map[string]any{"command": "ls"})
	writeAt(t, root, "atelier/hero.sprite.json", "1")
	nudgeWith(t, root, cfg, Payload{"session_id": "s1", "tool_name": "Write", "tool_use_id": "tu1",
		"tool_input": map[string]any{"file_path": filepath.Join(root, "atelier/hero.sprite.json")}})
	data, err := os.ReadFile(filepath.Join(root, "build/art-nudge/log"))
	if err != nil {
		t.Fatal(err)
	}
	for _, want := range []string{`"kind":"baseline"`, `"kind":"first"`, `"tool_use_id":"tu1"`, `"session":"s1"`} {
		if !strings.Contains(string(data), want) {
			t.Errorf("log に %s が無い:\n%s", want, data)
		}
	}
}

func TestArtNudgeIgnoresOtherTools(t *testing.T) {
	root, cfg := artGame(t)
	nudge(t, root, cfg, "s1", "Bash", map[string]any{"command": "ls"})
	writeAt(t, root, "atelier/hero.sprite.json", "1")
	if got := nudge(t, root, cfg, "s1", "Read", map[string]any{"file_path": "x"}); got != "" {
		t.Errorf("Read で知らせた: %s", got)
	}
}
