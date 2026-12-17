package fgehome

import (
	"path/filepath"
	"testing"
)

func TestPendingCreation(t *testing.T) {
	t.Setenv("FGE_HOME", t.TempDir())
	dir := filepath.Join(t.TempDir(), "test_game")
	update, done := TrackCreation(dir)
	update("test")
	pending := PendingCreations(Workspace{})
	if len(pending) != 1 || pending[0].Step != "test" || pending[0].Name != "test_game" {
		t.Fatal(pending)
	}
	if len(PendingCreations(Workspace{Games: []Game{{Dir: dir}}})) != 0 {
		t.Fatal("already registered")
	}
	done()
	if len(PendingCreations(Workspace{})) != 0 {
		t.Fatal("stale progress")
	}
}
