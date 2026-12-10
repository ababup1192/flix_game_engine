package main

import (
	"encoding/json"
	"net/http"
	"net/http/httptest"
	"os"
	"path/filepath"
	"strings"
	"testing"
)

func TestDetectLiveProjectGameVsNovel(t *testing.T) {
	dir := t.TempDir()
	gameProj := filepath.Join(dir, "game.json")
	novelProj := filepath.Join(dir, "novel.json")
	_ = os.WriteFile(gameProj, []byte(`{"title":"Jump Quest","editor":{"resources":[{"id":"game","pattern":"assets/g.game.json"}]}}`), 0o644)
	_ = os.WriteFile(novelProj, []byte(`{"title":"Sakura Story","editor":{"resources":[{"id":"story","pattern":"assets/story/*.yarn"}]}}`), 0o644)

	jsonStoryProj := filepath.Join(dir, "json_story.json")
	_ = os.WriteFile(jsonStoryProj, []byte(`{"title":"Sunset Library","editor":{"resources":[{"id":"story","pattern":"assets/novel.story.json"}]}}`), 0o644)

	gt, gk := detectLiveProject(gameProj)
	nt, nk := detectLiveProject(novelProj)
	jt, jk := detectLiveProject(jsonStoryProj)
	if gt != "Jump Quest" || gk != "game" {
		t.Fatalf("expected Jump Quest / game, got %q / %q", gt, gk)
	}
	if nt != "Sakura Story" || nk != "novel" {
		t.Fatalf("expected Sakura Story / novel, got %q / %q", nt, nk)
	}
	if jt != "Sunset Library" || jk != "game" {
		t.Fatalf("expected non-yarn story project to use game editor, got %q / %q", jt, jk)
	}
}

func TestLiveHandlerMetaSchemaMemosAndFlows(t *testing.T) {
	gameDir := t.TempDir()
	edDir := t.TempDir()
	_ = os.MkdirAll(filepath.Join(gameDir, "assets"), 0o755)
	_ = os.MkdirAll(filepath.Join(gameDir, "flows"), 0o755)
	_ = os.WriteFile(filepath.Join(edDir, "index.html"), []byte("<h1>Live</h1>"), 0o644)
	_ = os.WriteFile(filepath.Join(gameDir, "project.json"), []byte(`{
		"title":"Platformer",
		"designWidth":480,
		"designHeight":300,
		"editor":{"resources":[{"id":"game","pattern":"assets/g.game.json","schema":"assets/game.schema.json","role":"tuning"}]}
	}`), 0o644)
	_ = os.WriteFile(filepath.Join(gameDir, "assets", "g.game.json"), []byte(`{"jumpSpeed":420}`), 0o644)
	_ = os.WriteFile(filepath.Join(gameDir, "assets", "game.schema.json"), []byte(`{"sections":{"jumpSpeed":{"type":"float","label":"ジャンプ力"}}}`), 0o644)
	_ = os.WriteFile(filepath.Join(gameDir, "flows", "walk.flow.json"), []byte(`{"id":"walk","name":"歩き","steps":[{"input":"right","frames":30}]}`), 0o644)

	h := newLiveHandler(gameDir, edDir)

	// /api/meta
	rec := httptest.NewRecorder()
	h.ServeHTTP(rec, httptest.NewRequest(http.MethodGet, "http://127.0.0.1:5193/api/meta", nil))
	if rec.Code != 200 || !strings.Contains(rec.Body.String(), "Platformer") {
		t.Fatalf("meta failed: %d %s", rec.Code, rec.Body.String())
	}

	// /api/flows
	rec = httptest.NewRecorder()
	h.ServeHTTP(rec, httptest.NewRequest(http.MethodGet, "http://127.0.0.1:5193/api/flows", nil))
	var flows []map[string]any
	if err := json.Unmarshal(rec.Body.Bytes(), &flows); err != nil || len(flows) != 1 {
		t.Fatalf("flows failed: %v %s", err, rec.Body.String())
	}

	// /api/ai-memos POST -> GET
	rec = httptest.NewRecorder()
	h.ServeHTTP(rec, httptest.NewRequest(http.MethodPost, "http://127.0.0.1:5193/api/ai-memos", strings.NewReader(`{"inbox":[{"id":"m1","frame":10,"text":"もっと高く跳んで"}],"archive":[]}`)))
	if rec.Code != 200 {
		t.Fatalf("ai-memos post failed: %d", rec.Code)
	}
	rec = httptest.NewRecorder()
	h.ServeHTTP(rec, httptest.NewRequest(http.MethodGet, "http://127.0.0.1:5193/api/ai-memos", nil))
	if !strings.Contains(rec.Body.String(), "もっと高く跳んで") {
		t.Fatalf("ai-memos get missing memo: %s", rec.Body.String())
	}

	// Reject cross-origin POST and non-loopback Host
	evilOriginReq := httptest.NewRequest(http.MethodPost, "http://127.0.0.1:5193/api/doc", strings.NewReader(`{"jumpSpeed":9999}`))
	evilOriginReq.Header.Set("Origin", "https://evil.example")
	rec = httptest.NewRecorder()
	h.ServeHTTP(rec, evilOriginReq)
	if rec.Code != http.StatusForbidden {
		t.Fatalf("expected 403 for cross-origin POST, got %d", rec.Code)
	}

	evilHostReq := httptest.NewRequest(http.MethodPost, "http://evil.example/api/doc", strings.NewReader(`{"jumpSpeed":9999}`))
	rec = httptest.NewRecorder()
	h.ServeHTTP(rec, evilHostReq)
	if rec.Code != http.StatusForbidden {
		t.Fatalf("expected 403 for non-loopback Host, got %d", rec.Code)
	}
}
