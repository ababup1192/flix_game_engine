package dashboard

import (
	"bytes"
	"encoding/json"
	"github.com/ababup1192/flix_game_engine/go/internal/fgehome"
	"net/http/httptest"
	"os"
	"path/filepath"
	"testing"
)

func TestLibraryPersistsAndPreservesFiles(t *testing.T) {
	setup(t, true)
	dir := t.TempDir()
	file := filepath.Join(dir, "project.json")
	write(t, file, "original")
	addGame(t, "one", dir)
	addGame(t, "two", dir+"2")
	s, _ := newTestServer()
	defer s.Close()
	for _, tc := range []struct {
		action  string
		removed bool
	}{{"rename", false}, {"remove", true}, {"restore", false}} {
		b, _ := json.Marshal(map[string]string{"name": "one", "dir": dir, "title": "森", "action": tc.action})
		r := httptest.NewRequest("POST", "http://127.0.0.1:8790/_api/library", bytes.NewReader(b))
		r.Header.Set("Origin", "http://127.0.0.1:8790")
		w := httptest.NewRecorder()
		s.ServeHTTP(w, r)
		ws, e := fgehome.ReadWorkspace()
		if w.Code != 200 || e != nil || len(ws.Games) != 2 || ws.Games[0].DisplayName != "森" || ws.Games[0].Removed != tc.removed || ws.Games[1].Removed || ws.Games[1].DisplayName != "" {
			t.Fatalf("%s: %v %v %s", tc.action, ws, e, w.Body)
		}
		if content, e := os.ReadFile(file); e != nil || string(content) != "original" {
			t.Fatal("game changed")
		}
	}
}

func TestLauncherDoesNotOverwrite(t *testing.T) {
	for _, platform := range []string{"darwin", "linux"} {
		dir := t.TempDir()
		if err := writeLauncher(dir, "/my folder/it's fge", platform); err != nil {
			t.Fatal(err)
		}
		if err := writeLauncher(dir, "/other", platform); err == nil {
			t.Fatal("overwrote launcher")
		}
	}
}
