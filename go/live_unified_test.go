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

func TestUnifiedLiveHandlerHybridDocsETag409MemosAndGuard(t *testing.T) {
	gameDir := t.TempDir()
	edDir := t.TempDir()
	_ = os.MkdirAll(filepath.Join(gameDir, "assets", "talk"), 0o755)
	_ = os.WriteFile(filepath.Join(edDir, "index.html"), []byte("<h1>Unified</h1>"), 0o644)
	_ = os.WriteFile(filepath.Join(gameDir, "project.json"), []byte(`{
		"title":"Forest Quest",
		"designWidth":480,"designHeight":300,
		"editor":{"resources":[
			{"id":"game","pattern":"assets/*.game.json","title":"遊びの調整値","schema":"assets/game.schema.json","role":"tuning"},
			{"id":"enemies","pattern":"assets/*.doc.json","schema":"assets/enemies.schema.json","role":"tuning"}
		]}
	}`), 0o644)
	_ = os.WriteFile(filepath.Join(gameDir, "assets", "rpg.game.json"), []byte(`{"heroSpeed":120}`), 0o644)
	_ = os.WriteFile(filepath.Join(gameDir, "assets", "game.schema.json"), []byte(`{"heroSpeed":{"kind":"field","type":"float"}}`), 0o644)
	_ = os.WriteFile(filepath.Join(gameDir, "assets", "enemies.doc.json"), []byte(`{"slime":{"hp":10}}`), 0o644)
	_ = os.WriteFile(filepath.Join(gameDir, "assets", "enemies.schema.json"), []byte(`{"sections":{"enemies":{"kind":"catalog"}}}`), 0o644)
	_ = os.WriteFile(filepath.Join(gameDir, "assets", "talk", "01_forest.yarn"), []byte("title: Start\n---\n<<declare $trust = 0>>\nフクロウ: よく来たな\n===\n"), 0o644)

	h := newUnifiedLiveHandler(gameDir, edDir, "")

	// 1. /api/config reports hybrid capabilities + defaultLayout=unified + compat fields
	rec := httptest.NewRecorder()
	h.ServeHTTP(rec, httptest.NewRequest(http.MethodGet, "http://127.0.0.1:5193/api/config", nil))
	if rec.Code != 200 || !strings.Contains(rec.Body.String(), `"defaultLayout":"unified"`) || !strings.Contains(rec.Body.String(), `"yarnFiles":["assets/talk/01_forest.yarn"]`) {
		t.Fatalf("unexpected /api/config: %d %s", rec.Code, rec.Body.String())
	}

	// 2. /api/docs expands globs and populates name (from title) + schemaPath
	rec = httptest.NewRecorder()
	h.ServeHTTP(rec, httptest.NewRequest(http.MethodGet, "http://127.0.0.1:5193/api/docs", nil))
	if rec.Code != 200 || !strings.Contains(rec.Body.String(), "assets/rpg.game.json") || !strings.Contains(rec.Body.String(), "assets/enemies.doc.json") || !strings.Contains(rec.Body.String(), `"name":"遊びの調整値"`) || !strings.Contains(rec.Body.String(), `"schemaPath":"assets/game.schema.json"`) {
		t.Fatalf("unexpected /api/docs: %d %s", rec.Code, rec.Body.String())
	}

	// 3. /api/schema?path= returns per-doc schema & rejects traversal
	rec = httptest.NewRecorder()
	h.ServeHTTP(rec, httptest.NewRequest(http.MethodGet, "http://127.0.0.1:5193/api/schema?path=assets/enemies.doc.json", nil))
	if rec.Code != 200 || !strings.Contains(rec.Body.String(), `"catalog"`) {
		t.Fatalf("unexpected /api/schema?path=: %d %s", rec.Code, rec.Body.String())
	}
	rec = httptest.NewRecorder()
	h.ServeHTTP(rec, httptest.NewRequest(http.MethodGet, "http://127.0.0.1:5193/api/doc?path=../project.json", nil))
	if rec.Code != http.StatusForbidden {
		t.Fatalf("expected 403 for traversal doc path, got %d", rec.Code)
	}

	// 4. GET /api/doc returns SHA-256 ETag; stale If-Match returns 409 Conflict
	rec = httptest.NewRecorder()
	h.ServeHTTP(rec, httptest.NewRequest(http.MethodGet, "http://127.0.0.1:5193/api/doc?path=assets/rpg.game.json", nil))
	etag := rec.Header().Get("ETag")
	if !strings.HasPrefix(etag, `"sha256-`) {
		t.Fatalf("expected sha256 ETag, got %q", etag)
	}
	staleReq := httptest.NewRequest(http.MethodPost, "http://127.0.0.1:5193/api/doc?path=assets/rpg.game.json", strings.NewReader(`{"heroSpeed":999}`))
	staleReq.Header.Set("If-Match", `"sha256-stale"`)
	rec = httptest.NewRecorder()
	h.ServeHTTP(rec, staleReq)
	if rec.Code != http.StatusConflict {
		t.Fatalf("expected 409 Conflict for stale If-Match, got %d %s", rec.Code, rec.Body.String())
	}
	okReq := httptest.NewRequest(http.MethodPost, "http://127.0.0.1:5193/api/doc?path=assets/rpg.game.json", strings.NewReader(`{"heroSpeed":160}`))
	okReq.Header.Set("If-Match", etag)
	rec = httptest.NewRecorder()
	h.ServeHTTP(rec, okReq)
	if rec.Code != 200 {
		t.Fatalf("expected 200 for matching If-Match, got %d %s", rec.Code, rec.Body.String())
	}

	// 5. /api/ai-memos/item add & delete
	rec = httptest.NewRecorder()
	h.ServeHTTP(rec, httptest.NewRequest(http.MethodPost, "http://127.0.0.1:5193/api/ai-memos/item", strings.NewReader(`{"id":"m1","text":"フクロウの語尾を優しく","target":{"file":"assets/talk/01_forest.yarn","line":4}}`)))
	if rec.Code != 200 {
		t.Fatalf("item post failed: %d %s", rec.Code, rec.Body.String())
	}
	rec = httptest.NewRecorder()
	h.ServeHTTP(rec, httptest.NewRequest(http.MethodGet, "http://127.0.0.1:5193/api/ai-memo-counts", nil))
	var counts map[string]int
	_ = json.Unmarshal(rec.Body.Bytes(), &counts)
	if counts["assets/talk/01_forest.yarn"] != 1 {
		t.Fatalf("expected 1 yarn memo count, got %v", counts)
	}
	rec = httptest.NewRecorder()
	h.ServeHTTP(rec, httptest.NewRequest(http.MethodDelete, "http://127.0.0.1:5193/api/ai-memos/item?id=m1", nil))
	if rec.Code != 200 || !strings.Contains(rec.Body.String(), `"count":0`) {
		t.Fatalf("item delete failed: %d %s", rec.Code, rec.Body.String())
	}

	// 6. PUT /api/yarn increments buildGen and rejects non-allowlisted paths
	rec = httptest.NewRecorder()
	h.ServeHTTP(rec, httptest.NewRequest(http.MethodPut, "http://127.0.0.1:5193/api/yarn?path=assets/talk/01_forest.yarn", strings.NewReader("title: Start\n---\nフクロウ: ようこそ\n===\n")))
	if rec.Code != 200 || rec.Header().Get("X-Fge-Build-Gen") != "1" {
		t.Fatalf("PUT /api/yarn failed: %d gen=%q body=%s", rec.Code, rec.Header().Get("X-Fge-Build-Gen"), rec.Body.String())
	}
	rec = httptest.NewRecorder()
	h.ServeHTTP(rec, httptest.NewRequest(http.MethodPut, "http://127.0.0.1:5193/api/yarn?path=assets/talk/evil.yarn", strings.NewReader("nope")))
	if rec.Code != http.StatusForbidden {
		t.Fatalf("expected 403 for unlisted yarn path, got %d", rec.Code)
	}
}

func TestDashboardReloadIsConfinedToGamePreview(t *testing.T) {
	dir := t.TempDir()
	if err := os.WriteFile(filepath.Join(dir, "index.html"), []byte("editor"), 0644); err != nil {
		t.Fatal(err)
	}
	gen := int64(3)
	h := unifiedLivePreview(dir, dir, "", func() int64 { return gen })
	get := func(path string) string {
		rec := httptest.NewRecorder()
		h.ServeHTTP(rec, httptest.NewRequest("GET", "http://127.0.0.1:5192"+path, nil))
		return rec.Body.String()
	}
	if get("/") != "editor" || !strings.Contains(get("/game/"), "!==3") {
		t.Fatal("preview should wait for first build without reloading the editor")
	}
	gen++
	if get("/api/preview-generation") != "4" {
		t.Fatal("missing generation")
	}
}
