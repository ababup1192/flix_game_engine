package doclookup

import (
	"path/filepath"
	"strings"
	"testing"
)

// guideSplitEngine は guide/ に節を 1 ファイル 1 節で置いた engine。
func guideSplitEngine(t *testing.T) string {
	t.Helper()
	engine := t.TempDir()
	write(t, filepath.Join(engine, "agents-pack", "AGENTS.core.md"), "# core\n\n## やりたいこと → 道具\n\n"+
		"### 共通\n\n| やりたいこと | 使う道具 |\n|---|---|\n| 並べる | Sort |\n")
	write(t, filepath.Join(engine, "agents-pack", "guide", "3d.md"), "### 3D\nsummary: 3D の光と影\nkeywords: 光, 霧, light\n\n| やりたいこと | 使う道具 |\n|---|---|\n| 3D の光 | Scene3d.light |\n| 3D の霧 | Scene3d.fog |\n| 光を弱める | Scene3d.dim |\n")
	write(t, filepath.Join(engine, "agents-pack", "guide", "talk.md"), "### 会話（Yarn）\nsummary: 会話の台本\n\n| やりたいこと | 使う道具 |\n|---|---|\n| 会話を書く | Yarn |\n")
	return engine
}

func TestGuideReadsSectionsFromTheGuideFolder(t *testing.T) {
	var b strings.Builder
	Guide(&b, guideSplitEngine(t), "3d")
	got := b.String()
	if !strings.HasPrefix(got, "### 3D\n") || !strings.Contains(got, "| 3D の霧 |") || strings.Contains(got, "summary:") {
		t.Errorf("guide/3d.md の節を出す（summary は本文に混ぜない）:\n%s", got)
	}
	b.Reset()
	Guide(&b, guideSplitEngine(t), "Sort")
	if got := b.String(); got != "[core] | 並べる | Sort |\n" {
		t.Errorf("核の行も引ける: %q", got)
	}
}

func TestGuideListsSectionsWithSummary(t *testing.T) {
	var b strings.Builder
	Guide(&b, guideSplitEngine(t), "")
	if got := b.String(); !strings.Contains(got, "3d") || !strings.Contains(got, "3D の光と影") || !strings.Contains(got, "talk") {
		t.Errorf("一覧に summary が出る:\n%s", got)
	}
}

func TestGuideRanksRowsWithAllWordsFirst(t *testing.T) {
	var b strings.Builder
	Guide(&b, guideSplitEngine(t), "3D 霧")
	lines := strings.Split(strings.TrimRight(b.String(), "\n"), "\n")
	if len(lines) < 2 || !strings.Contains(lines[0], "3D の霧") {
		t.Errorf("全部の語を含む行が先:\n%s", b.String())
	}
}

func TestGuideSuggestsNearSectionsWhenNothingMatches(t *testing.T) {
	var b strings.Builder
	Guide(&b, guideSplitEngine(t), "yarn台本")
	if got := b.String(); !strings.Contains(got, "当たりなし") {
		t.Errorf("got %q", got)
	}
	b.Reset()
	Guide(&b, guideSplitEngine(t), "影")
	if got := b.String(); !strings.Contains(got, "近い節: 3d") {
		t.Errorf("summary に「影」を持つ節を案内する: %q", got)
	}
}

func TestGuideRefusesASectionInBothPlaces(t *testing.T) {
	engine := guideSplitEngine(t)
	write(t, filepath.Join(engine, "agents-pack", "AGENTS.core.md"), "# core\n\n## やりたいこと → 道具\n\n### 共通\n\n| a | b |\n\n### 3D\n\n| c | d |\n")
	var b strings.Builder
	if code := Guide(&b, engine, "3d"); code != 1 || !strings.Contains(b.String(), "AGENTS.core.md にもあります") {
		t.Errorf("code=%d %s", code, b.String())
	}
}
