package doclookup

import (
	"path/filepath"
	"strings"
	"testing"
)

func guideEngine(t *testing.T) string {
	t.Helper()
	engine := t.TempDir()
	write(t, filepath.Join(engine, "agents-pack", "AGENTS.core.md"), "# core\n\n## やりたいこと → 道具\n\n"+
		"### 共通\n\n| やりたいこと | 使う道具 |\n|---|---|\n| 並べる | Sort |\n\n"+
		"### 3D\n\n| やりたいこと | 使う道具 |\n|---|---|\n| 3D の光 | Scene3d.light |\n| 3D の霧 | Scene3d.fog |\n")
	return engine
}

func TestGuideTopicPrintsWholeSection(t *testing.T) {
	var b strings.Builder
	Guide(&b, guideEngine(t), "3D")
	if got := b.String(); !strings.HasPrefix(got, "### 3D\n") || !strings.Contains(got, "| 3D の霧 |") || strings.Contains(got, "並べる") {
		t.Errorf("節の全部ではない:\n%s", got)
	}
}

func TestGuideWordSearchesAllSectionsWithTopic(t *testing.T) {
	var b strings.Builder
	Guide(&b, guideEngine(t), "fog")
	if got := b.String(); got != "[3d] | 3D の霧 | Scene3d.fog |\n" {
		t.Errorf("got %q", got)
	}
}

func TestGuideWithoutWordListsTopics(t *testing.T) {
	var b strings.Builder
	if code := Guide(&b, guideEngine(t), ""); code != 1 || !strings.Contains(b.String(), "3d") || !strings.Contains(b.String(), "（2 行）") {
		t.Errorf("code=%d\n%s", code, b.String())
	}
}
