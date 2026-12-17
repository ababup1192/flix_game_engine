package dashboard

import (
	"os"
	"path/filepath"
	"testing"
)

func TestEditTimeTracksOnlyGameEdits(t *testing.T) {
	dir := t.TempDir()
	write(t, filepath.Join(dir, "project.json"), "{}")
	RecordEdit(dir, dir, []string{"README.md", "../src/Elsewhere.flix", "build/log"})
	if activityTime(dir, "last-ai-edit") != "" {
		t.Fatal("unrelated files recorded as a game edit")
	}
	RecordEdit(dir, filepath.Join(dir, "src"), []string{"Game.flix"})
	if activityTime(dir, "last-ai-edit") == "" {
		t.Fatal("missing game edit")
	}
}

func TestBuildTimeSurvivesExportCleanup(t *testing.T) {
	dir := t.TempDir()
	const inputs = "web-telemetry-export/export.inputs"
	write(t, filepath.Join(dir, "build", inputs), "fingerprint")
	if activityTime(dir, "last-web-build", inputs) == "" {
		t.Fatal("missing existing export")
	}
	stamp(dir, "last-web-build")
	before := activityTime(dir, "last-web-build", inputs)
	if err := os.Remove(filepath.Join(dir, "build", inputs)); err != nil {
		t.Fatal(err)
	}
	if before == "" || activityTime(dir, "last-web-build", inputs) != before {
		t.Fatal("lost previous build time")
	}
}
