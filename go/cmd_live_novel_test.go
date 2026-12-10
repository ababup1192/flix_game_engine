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

func TestNovelLiveHandlerConfigYarnPlayVocabAndAsset(t *testing.T) {
	gameDir := t.TempDir()
	edDir := t.TempDir()
	_ = os.MkdirAll(filepath.Join(gameDir, "assets", "talk"), 0o755)
	_ = os.MkdirAll(filepath.Join(gameDir, "assets", "sfx"), 0o755)
	_ = os.WriteFile(filepath.Join(edDir, "index.html"), []byte("<h1>Novel</h1>"), 0o644)
	_ = os.WriteFile(filepath.Join(gameDir, "project.json"), []byte(`{
		"title":"星降る屋上の約束",
		"designWidth":480,"designHeight":300,
		"web":{"portraitDesign":{"width":360,"minHeight":640}},
		"sounds":[{"name":"se_chime","path":"assets/sfx/se_chime.ogg"}]
	}`), 0o644)
	_ = os.WriteFile(filepath.Join(gameDir, "assets", "novel.story.json"), []byte(`{"names":{"chinatsu":"千夏"}}`), 0o644)
	_ = os.WriteFile(filepath.Join(gameDir, "assets", "talk", "01_start.yarn"), []byte("title: Start\n---\n<<declare $stars = 0>>\nchinatsu: こんにちは\n===\n"), 0o644)
	_ = os.WriteFile(filepath.Join(gameDir, "assets", "sfx", "se_chime.ogg"), []byte("OggS"), 0o644)

	h := newNovelLiveHandler(gameDir, edDir, "")

	// 1. /api/config
	rec := httptest.NewRecorder()
	h.ServeHTTP(rec, httptest.NewRequest(http.MethodGet, "http://127.0.0.1:5193/api/config", nil))
	if rec.Code != 200 || !strings.Contains(rec.Body.String(), "portrait,autostart") || !strings.Contains(rec.Body.String(), "星降る屋上の約束") {
		t.Fatalf("unexpected /api/config: %d %s", rec.Code, rec.Body.String())
	}

	// 2. /api/yarn GET
	rec = httptest.NewRecorder()
	h.ServeHTTP(rec, httptest.NewRequest(http.MethodGet, "http://127.0.0.1:5193/api/yarn?path=assets/talk/01_start.yarn", nil))
	if rec.Code != 200 || !strings.Contains(rec.Body.String(), "こんにちは") {
		t.Fatalf("unexpected /api/yarn: %d %s", rec.Code, rec.Body.String())
	}

	// 3. /api/play POST
	rec = httptest.NewRecorder()
	h.ServeHTTP(rec, httptest.NewRequest(http.MethodPost, "http://127.0.0.1:5193/api/play?node=Start&line=4&client_rd=1", nil))
	var playResp map[string]any
	if err := json.Unmarshal(rec.Body.Bytes(), &playResp); err != nil || playResp["mode"] != "live" {
		t.Fatalf("unexpected /api/play: %d %s", rec.Code, rec.Body.String())
	}

	// 4. /api/game-file GET
	rec = httptest.NewRecorder()
	h.ServeHTTP(rec, httptest.NewRequest(http.MethodGet, "http://127.0.0.1:5193/api/game-file?path=assets/sfx/se_chime.ogg", nil))
	if rec.Code != 200 || rec.Header().Get("Content-Type") != "audio/ogg" {
		t.Fatalf("unexpected /api/game-file: %d ct=%s", rec.Code, rec.Header().Get("Content-Type"))
	}

	// 5. /api/vocab GET
	rec = httptest.NewRecorder()
	h.ServeHTTP(rec, httptest.NewRequest(http.MethodGet, "http://127.0.0.1:5193/api/vocab", nil))
	if rec.Code != 200 || !strings.Contains(rec.Body.String(), "千夏") || !strings.Contains(rec.Body.String(), "$stars") {
		t.Fatalf("unexpected /api/vocab: %d %s", rec.Code, rec.Body.String())
	}
}

func TestNovelLiveHandlerUnifiedAiMemosV2(t *testing.T) {
	gameDir := t.TempDir()
	edDir := t.TempDir()
	_ = os.MkdirAll(filepath.Join(gameDir, "assets", "talk"), 0o755)
	_ = os.WriteFile(filepath.Join(edDir, "index.html"), []byte("<h1>Novel</h1>"), 0o644)
	_ = os.WriteFile(filepath.Join(gameDir, "project.json"), []byte(`{"title":"統一メモ検証","designWidth":480,"designHeight":300}`), 0o644)
	_ = os.WriteFile(filepath.Join(gameDir, "assets", "talk", "01_start.yarn"), []byte("title: Start\n---\n// @ai 既存インラインメモ\n旅人: こんにちは\n===\n"), 0o644)

	h := newNovelLiveHandler(gameDir, edDir, "")

	// POST /api/ai-memos with both object & yarn targets
	body := `{"inbox":[
		{"id":"m1","text":"ボスの速度を下げて","target":{"id":"boss","label":"ボス"}},
		{"id":"m2","text":"ここもう少し切なく","target":{"file":"assets/talk/01_start.yarn","node":"Start","line":4}}
	]}`
	rec := httptest.NewRecorder()
	h.ServeHTTP(rec, httptest.NewRequest(http.MethodPost, "http://127.0.0.1:5193/api/ai-memos", strings.NewReader(body)))
	if rec.Code != 200 {
		t.Fatalf("POST /api/ai-memos failed: %d %s", rec.Code, rec.Body.String())
	}

	// Verify inbox.json has schemaVersion 2 and normalized target.kind
	raw, err := os.ReadFile(filepath.Join(gameDir, "debug", "ai-memos", "inbox.json"))
	if err != nil {
		t.Fatalf("inbox.json missing: %v", err)
	}
	if !strings.Contains(string(raw), `"schemaVersion": 2`) || !strings.Contains(string(raw), `"kind": "object"`) || !strings.Contains(string(raw), `"kind": "yarn"`) {
		t.Fatalf("unexpected inbox.json: %s", string(raw))
	}

	// GET /api/ai-memo-counts should sum 1 inline // @ai + 1 inbox yarn memo = 2
	rec = httptest.NewRecorder()
	h.ServeHTTP(rec, httptest.NewRequest(http.MethodGet, "http://127.0.0.1:5193/api/ai-memo-counts", nil))
	var counts map[string]int
	if err := json.Unmarshal(rec.Body.Bytes(), &counts); err != nil {
		t.Fatalf("GET /api/ai-memo-counts bad json: %v", err)
	}
	if counts["assets/talk/01_start.yarn"] != 2 {
		t.Fatalf("expected 2 memos (1 inline + 1 inbox), got %v", counts)
	}
}
