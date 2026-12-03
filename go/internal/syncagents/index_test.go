package syncagents

import (
	"os"
	"path/filepath"
	"strings"
	"testing"
)

// splitFixture は早見表を核と guide/ に分けた配り元。
func splitFixture(t *testing.T) string {
	t.Helper()
	root := fixture(t)
	write(t, root, "agents-pack/AGENTS.core.md", "# core\n\n## 判断の向き\n\n- 向き\n\n## やりたいこと → 道具（早見表）\n\n前置き\n\n"+
		"### 共通\n\n| やりたいこと | 使う道具 |\n|---|---|\n| 並べる | Sort |\n", 0o644)
	write(t, root, "agents-pack/guide/3d.md", "### 3D\nsummary: 3D の光と影\nkeywords: 光, 影\n\n| やりたいこと | 使う道具 |\n|---|---|\n| 光 | Scene3d |\n| 影 | Shadow |\n", 0o644)
	write(t, root, "agents-pack/guide/novel.md", "### ノベル\nsummary: ノベルの台本\n\n| やりたいこと | 使う道具 |\n|---|---|\n| 立ち絵 | Novel |\n", 0o644)
	write(t, root, "agents-pack/guide/ui.md", "### 重なり・UI・字の窓\nsummary: 重なり順と UI\n\n| やりたいこと | 使う道具 |\n|---|---|\n| 窓 | Window |\n", 0o644)
	return root
}

func syncedAgentsMd(t *testing.T, root, projectJSON string) string {
	t.Helper()
	game := t.TempDir()
	if projectJSON != "" {
		write(t, game, "project.json", projectJSON, 0o644)
	}
	if _, errOut, code := run(t, root, "--game", game, "--version", "1.2.3"); code != 0 {
		t.Fatalf("code=%d err=%q", code, errOut)
	}
	body, err := os.ReadFile(filepath.Join(game, "AGENTS.md"))
	if err != nil {
		t.Fatal(err)
	}
	return string(body)
}

const topics3d = "{\n  \"version\": 1,\n  \"agentDocs\": { \"topics\": [\"3d\"] }\n}\n"

// 既定の形（index）は核の行と、ほかの節の目次（1 節 1 行）だけを載せる。
func TestSyncDefaultsToCoreAndTableOfContents(t *testing.T) {
	s := syncedAgentsMd(t, splitFixture(t), topics3d)
	for _, want := range []string{
		"topics=3d mode=index.", "| 並べる | Sort |",
		"- `bin/fge guide 3d` — 3D の光と影（2 行）。語: 光, 影（このゲームの分野）",
		"- `bin/fge guide novel` — ノベルの台本（1 行）",
		"- `bin/fge guide ui` — 重なり順と UI（1 行）",
	} {
		if !strings.Contains(s, want) {
			t.Errorf("%q が無い:\n%s", want, s)
		}
	}
	for _, not := range []string{"| 光 | Scene3d |", "| 立ち絵 | Novel |", "| 窓 | Window |"} {
		if strings.Contains(s, not) {
			t.Errorf("節の行が載っている %q:\n%s", not, s)
		}
	}
}

// topic の形は、そのゲームの分野の節の行も載せ、目次は外した節だけ。
func TestSyncTopicModeAddsTheGamesTopicRows(t *testing.T) {
	s := syncedAgentsMd(t, splitFixture(t), "{\n  \"version\": 1,\n  \"agentDocs\": { \"topics\": [\"3d\"], \"mode\": \"topic\" }\n}\n")
	if !strings.Contains(s, "| 光 | Scene3d |") || strings.Contains(s, "| 立ち絵 | Novel |") || strings.Contains(s, "| 窓 | Window |") {
		t.Errorf("topic の形:\n%s", s)
	}
}

// full は前と同じに共通を分けた節と分野の節を全部載せる。
func TestSyncFullModeKeepsTheOldShape(t *testing.T) {
	s := syncedAgentsMd(t, splitFixture(t), "{\n  \"version\": 1,\n  \"agentDocs\": { \"topics\": [\"3d\"], \"mode\": \"full\" }\n}\n")
	if !strings.Contains(s, "| 光 | Scene3d |") || !strings.Contains(s, "| 窓 | Window |") || strings.Contains(s, "| 立ち絵 | Novel |") {
		t.Errorf("full の形（共通を分けた節 ui は載り、外れた分野 novel は載らない）:\n%s", s)
	}
}

// 環境変数は project.json より先（agent-eval が同じゲームで形だけ替えて比べるため）。
func TestSyncModeEnvironmentOverridesProjectJSON(t *testing.T) {
	t.Setenv("FGE_AGENTS_DOC_MODE", "full")
	s := syncedAgentsMd(t, splitFixture(t), topics3d)
	if !strings.Contains(s, "| 窓 | Window |") {
		t.Errorf("full にならない:\n%s", s)
	}
}

// guide/ の無い古い engine の core は、既定の形でも前と同じに全部載せる。
func TestSyncLegacyCoreIgnoresIndexMode(t *testing.T) {
	root := fixture(t)
	write(t, root, "agents-pack/AGENTS.core.md", sectionedCore, 0o644)
	s := syncedAgentsMd(t, root, topics3d)
	if !strings.Contains(s, "| 光 | Scene3d |") || strings.Contains(s, "mode=") {
		t.Errorf("古い形のまま:\n%s", s)
	}
}

func TestCheckDocSizesStopsAnOversizedCoreAndGuide(t *testing.T) {
	root := splitFixture(t)
	r, err := LoadRules(root)
	if err != nil {
		t.Fatal(err)
	}
	var errOut strings.Builder
	if bad, err := checkDocSizes(&errOut, root, r); err != nil || bad != 0 {
		t.Fatalf("小さければ通る: bad=%d err=%v %s", bad, err, errOut.String())
	}
	write(t, root, "agents-pack/guide/ui.md", "### 重なり・UI・字の窓\n\n| やりたいこと | 使う道具 |\n|---|---|\n| 窓 | "+strings.Repeat("x", r.Limits.GuideBytes)+" |\n", 0o644)
	write(t, root, "agents-pack/AGENTS.core.md", "# core\n\n"+strings.Repeat("y", r.Limits.CoreBytes), 0o644)
	errOut.Reset()
	bad, err := checkDocSizes(&errOut, root, r)
	if err != nil || bad != 1 || !strings.Contains(errOut.String(), "guide/ui.md") || !strings.Contains(errOut.String(), "（核）") {
		t.Errorf("bad=%d err=%v\n%s", bad, err, errOut.String())
	}
}

func TestCheckDocSizesOnlyNotesLongRows(t *testing.T) {
	root := splitFixture(t)
	r, _ := LoadRules(root)
	write(t, root, "agents-pack/guide/ui.md", "### 重なり・UI・字の窓\n\n| やりたいこと | 使う道具 |\n|---|---|\n| 窓 | "+strings.Repeat("あ", 100)+" |\n", 0o644)
	var errOut strings.Builder
	bad, err := checkDocSizes(&errOut, root, r)
	if err != nil || bad != 0 || !strings.Contains(errOut.String(), "80 字を超える物が 1 本") {
		t.Errorf("長い行は知らせるだけ: bad=%d err=%v %s", bad, err, errOut.String())
	}
}
