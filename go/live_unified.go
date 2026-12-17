package main

import (
	"context"
	"crypto/sha256"
	"encoding/hex"
	"encoding/json"
	"fmt"
	"io"
	"net/http"
	"os"
	"os/exec"
	"path/filepath"
	"sort"
	"strconv"
	"strings"
	"sync"
	"sync/atomic"
	"time"
)

// EditableDoc represents a single Doc matched by project.json editor.resources globs.
type EditableDoc struct {
	ID         string `json:"id"`
	Path       string `json:"path"`
	Name       string `json:"name"`
	Schema     string `json:"schema"`
	SchemaPath string `json:"schemaPath,omitempty"`
	Role       string `json:"role"`
	Label      string `json:"label"`
}

// writeFileAtomic writes data via a temporary file in the same directory and atomic rename.
func writeFileAtomic(targetPath string, data []byte, perm os.FileMode) error {
	dir := filepath.Dir(targetPath)
	if err := os.MkdirAll(dir, 0o755); err != nil {
		return err
	}
	tmp, err := os.CreateTemp(dir, ".fge-tmp-*")
	if err != nil {
		return err
	}
	tmpName := tmp.Name()
	cleanup := func() { _ = os.Remove(tmpName) }
	if _, err := tmp.Write(data); err != nil {
		_ = tmp.Close()
		cleanup()
		return err
	}
	if err := tmp.Sync(); err != nil {
		_ = tmp.Close()
		cleanup()
		return err
	}
	if err := tmp.Close(); err != nil {
		cleanup()
		return err
	}
	if err := os.Chmod(tmpName, perm); err != nil {
		cleanup()
		return err
	}
	if err := os.Rename(tmpName, targetPath); err != nil {
		cleanup()
		return err
	}
	return nil
}

func sha256ETag(data []byte) string {
	sum := sha256.Sum256(data)
	return `"sha256-` + hex.EncodeToString(sum[:12]) + `"`
}

func resolveWithinGameDir(gameDir, rel string) (string, bool) {
	if rel == "" || strings.Contains(rel, "\x00") {
		return "", false
	}
	clean := filepath.Clean(filepath.FromSlash(rel))
	if filepath.IsAbs(clean) || strings.HasPrefix(clean, "..") {
		return "", false
	}
	absBase, err := filepath.EvalSymlinks(gameDir)
	if err != nil {
		absBase, _ = filepath.Abs(gameDir)
	}
	full := filepath.Join(absBase, clean)
	if realFull, err := filepath.EvalSymlinks(full); err == nil {
		full = realFull
	} else {
		// File may not exist yet: check parent directory symlink
		if realParent, err2 := filepath.EvalSymlinks(filepath.Dir(full)); err2 == nil {
			full = filepath.Join(realParent, filepath.Base(full))
		}
	}
	relOut, err := filepath.Rel(absBase, full)
	if err != nil || strings.HasPrefix(relOut, "..") || filepath.IsAbs(relOut) {
		return "", false
	}
	return full, true
}

func listEditableDocs(gameDir string) []EditableDoc {
	projPath := filepath.Join(gameDir, "project.json")
	body, err := os.ReadFile(projPath)
	if err != nil {
		return nil
	}
	var proj struct {
		Editor struct {
			Resources []struct {
				ID      string `json:"id"`
				Pattern string `json:"pattern"`
				Schema  string `json:"schema"`
				Role    string `json:"role"`
				Title   string `json:"title"`
				Label   string `json:"label"`
			} `json:"resources"`
		} `json:"editor"`
	}
	if json.Unmarshal(body, &proj) != nil {
		return nil
	}
	seen := map[string]bool{}
	var out []EditableDoc
	for _, r := range proj.Editor.Resources {
		if r.Pattern == "" || strings.HasSuffix(r.Pattern, ".yarn") {
			continue
		}
		globPat := filepath.Join(gameDir, filepath.FromSlash(r.Pattern))
		matches, _ := filepath.Glob(globPat)
		sort.Strings(matches)
		for _, m := range matches {
			rel, err := filepath.Rel(gameDir, m)
			if err != nil {
				continue
			}
			relSlash := filepath.ToSlash(rel)
			if seen[relSlash] {
				continue
			}
			seen[relSlash] = true
			baseName := filepath.Base(relSlash)
			lbl := strings.TrimSpace(r.Title)
			if lbl == "" {
				lbl = strings.TrimSpace(r.Label)
			}
			if lbl == "" {
				lbl = baseName
			} else if len(matches) > 1 {
				lbl = fmt.Sprintf("%s (%s)", lbl, baseName)
			}
			out = append(out, EditableDoc{
				ID:         r.ID,
				Path:       relSlash,
				Name:       lbl,
				Schema:     r.Schema,
				SchemaPath: r.Schema,
				Role:       r.Role,
				Label:      lbl,
			})
		}
	}
	return out
}

func resolveAllowedDocAndSchema(gameDir, reqPath string) (docFull, schemaFull string, ok bool) {
	docs := listEditableDocs(gameDir)
	if reqPath == "" {
		dp, sp := resolvePrimaryDocPath(gameDir)
		return dp, sp, true
	}
	want := filepath.ToSlash(filepath.Clean(filepath.FromSlash(reqPath)))
	for _, d := range docs {
		if d.Path == want {
			full, safe := resolveWithinGameDir(gameDir, d.Path)
			if !safe {
				return "", "", false
			}
			sFull := ""
			if d.Schema != "" {
				if sf, sOk := resolveWithinGameDir(gameDir, d.Schema); sOk {
					sFull = sf
				}
			}
			return full, sFull, true
		}
	}
	return "", "", false
}

// LiveContext holds shared state across unified live editor modules.
type LiveContext struct {
	GameDir   string
	EditorDir string
	FgeBin    string
	BuildGen  atomic.Int64
	MemoMu    sync.Mutex
	YarnMu    sync.Mutex
}

// registerUnifiedDocModule mounts /api/docs, /api/doc[?path=], /api/schema[?path=], and /api/flows.
func registerUnifiedDocModule(mux *http.ServeMux, ctx *LiveContext) {
	flowsDir := filepath.Join(ctx.GameDir, "flows")

	mux.HandleFunc("/api/docs", func(w http.ResponseWriter, r *http.Request) {
		docs := listEditableDocs(ctx.GameDir)
		if docs == nil {
			docs = []EditableDoc{}
		}
		writeJSON(w, http.StatusOK, map[string]any{"docs": docs})
	})

	mux.HandleFunc("/api/schema", func(w http.ResponseWriter, r *http.Request) {
		w.Header().Set("Content-Type", "application/json; charset=utf-8")
		reqPath := strings.TrimSpace(r.URL.Query().Get("path"))
		_, schemaPath, ok := resolveAllowedDocAndSchema(ctx.GameDir, reqPath)
		if !ok {
			http.Error(w, "Forbidden doc path", http.StatusForbidden)
			return
		}
		if schemaPath != "" {
			if b, err := os.ReadFile(schemaPath); err == nil {
				_, _ = w.Write(b)
				return
			}
		}
		_, _ = w.Write([]byte("{}"))
	})

	mux.HandleFunc("/api/doc", func(w http.ResponseWriter, r *http.Request) {
		w.Header().Set("Content-Type", "application/json; charset=utf-8")
		reqPath := strings.TrimSpace(r.URL.Query().Get("path"))
		docPath, _, ok := resolveAllowedDocAndSchema(ctx.GameDir, reqPath)
		if !ok {
			http.Error(w, "Forbidden doc path", http.StatusForbidden)
			return
		}
		if r.Method == http.MethodPost {
			// Check If-Match ETag for conflict detection (409 Conflict)
			if ifMatch := strings.TrimSpace(r.Header.Get("If-Match")); ifMatch != "" && ifMatch != "*" {
				if curBytes, err := os.ReadFile(docPath); err == nil {
					curETag := sha256ETag(curBytes)
					if ifMatch != curETag {
						var curObj any
						_ = json.Unmarshal(curBytes, &curObj)
						w.Header().Set("ETag", curETag)
						writeJSON(w, http.StatusConflict, map[string]any{
							"error": "conflict",
							"etag":  curETag,
							"doc":   curObj,
						})
						return
					}
				}
			}
			b, err := io.ReadAll(r.Body)
			if err != nil {
				http.Error(w, err.Error(), http.StatusBadRequest)
				return
			}
			var tmp any
			if err := json.Unmarshal(b, &tmp); err != nil {
				http.Error(w, err.Error(), http.StatusBadRequest)
				return
			}
			pretty, _ := json.MarshalIndent(tmp, "", "  ")
			out := append(pretty, '\n')
			if err := writeFileAtomic(docPath, out, 0o644); err != nil {
				http.Error(w, err.Error(), http.StatusInternalServerError)
				return
			}
			newETag := sha256ETag(out)
			w.Header().Set("ETag", newETag)
			writeJSON(w, http.StatusOK, map[string]any{"ok": true, "etag": newETag})
			return
		}
		if b, err := os.ReadFile(docPath); err == nil {
			w.Header().Set("ETag", sha256ETag(b))
			_, _ = w.Write(b)
			return
		}
		_, _ = w.Write([]byte("{}"))
	})

	mux.HandleFunc("/api/flows", func(w http.ResponseWriter, r *http.Request) {
		w.Header().Set("Content-Type", "application/json; charset=utf-8")
		if r.Method == http.MethodPost {
			b, err := io.ReadAll(r.Body)
			if err != nil {
				http.Error(w, err.Error(), http.StatusBadRequest)
				return
			}
			var f map[string]any
			if err := json.Unmarshal(b, &f); err != nil {
				http.Error(w, err.Error(), http.StatusBadRequest)
				return
			}
			id := fmt.Sprintf("%v", f["id"])
			if id == "" || id == "<nil>" {
				id = fmt.Sprintf("flow_%d", time.Now().UnixMilli())
				f["id"] = id
			}
			if !validFlowIDRe.MatchString(id) {
				http.Error(w, "invalid flow id", http.StatusBadRequest)
				return
			}
			pretty, _ := json.MarshalIndent(f, "", "  ")
			if err := writeFileAtomic(filepath.Join(flowsDir, id+".flow.json"), append(pretty, '\n'), 0o644); err != nil {
				http.Error(w, err.Error(), http.StatusInternalServerError)
				return
			}
			writeJSON(w, http.StatusOK, map[string]any{"ok": true, "flow": f})
			return
		}
		list := []any{}
		if entries, err := os.ReadDir(flowsDir); err == nil {
			var names []string
			for _, e := range entries {
				if strings.HasSuffix(e.Name(), ".flow.json") {
					names = append(names, e.Name())
				}
			}
			sort.Strings(names)
			for _, name := range names {
				if b, err := os.ReadFile(filepath.Join(flowsDir, name)); err == nil {
					var obj any
					if json.Unmarshal(b, &obj) == nil {
						list = append(list, obj)
					}
				}
			}
		}
		_ = json.NewEncoder(w).Encode(list)
	})
}

// registerUnifiedMemoModule mounts /api/ai-memos, /api/ai-memos/item (atomic id patch), and /api/ai-memo-counts.
func registerUnifiedMemoModule(mux *http.ServeMux, ctx *LiveContext) {
	projPath := filepath.Join(ctx.GameDir, "project.json")
	memoDir := filepath.Join(ctx.GameDir, "debug", "ai-memos")
	inboxPath := filepath.Join(memoDir, "inbox.json")
	archivePath := filepath.Join(memoDir, "archive.json")
	activityPath := filepath.Join(memoDir, "activity.json")

	readInboxMemos := func() []any {
		if b, err := os.ReadFile(inboxPath); err == nil {
			var obj map[string]any
			if json.Unmarshal(b, &obj) == nil {
				if m, ok := obj["memos"].([]any); ok {
					return m
				}
			}
		}
		return []any{}
	}

	writeInbox := func(memos []any) error {
		docPath, _ := resolvePrimaryDocPath(ctx.GameDir)
		var curDoc any = map[string]any{}
		if db, err := os.ReadFile(docPath); err == nil {
			_ = json.Unmarshal(db, &curDoc)
		}
		title, _ := detectLiveProject(projPath)
		inboxObj := map[string]any{
			"schemaVersion": 2,
			"updatedAt":     time.Now().UTC().Format(time.RFC3339),
			"project":       map[string]any{"title": title},
			"currentDoc":    curDoc,
			"memos":         normalizeAiMemos(memos),
		}
		ib, err := json.MarshalIndent(inboxObj, "", "  ")
		if err != nil {
			return err
		}
		return writeFileAtomic(inboxPath, append(ib, '\n'), 0o644)
	}

	mux.HandleFunc("/api/ai-memos", func(w http.ResponseWriter, r *http.Request) {
		w.Header().Set("Content-Type", "application/json; charset=utf-8")
		ctx.MemoMu.Lock()
		defer ctx.MemoMu.Unlock()
		if r.Method == http.MethodPost {
			b, err := io.ReadAll(r.Body)
			if err != nil {
				http.Error(w, err.Error(), http.StatusBadRequest)
				return
			}
			var payload map[string]any
			if err := json.Unmarshal(b, &payload); err != nil {
				http.Error(w, err.Error(), http.StatusBadRequest)
				return
			}
			inboxSlice, _ := payload["inbox"].([]any)
			if err := writeInbox(inboxSlice); err != nil {
				http.Error(w, err.Error(), http.StatusInternalServerError)
				return
			}
			if payload["archive"] != nil {
				if ab, err := json.MarshalIndent(payload["archive"], "", "  "); err == nil {
					if err := writeFileAtomic(archivePath, append(ab, '\n'), 0o644); err != nil {
						http.Error(w, err.Error(), http.StatusInternalServerError)
						return
					}
				}
			}
			_, _ = w.Write([]byte(`{"ok":true}`))
			return
		}
		inbox := readInboxMemos()
		archive := []any{}
		activity := []any{}
		if b, err := os.ReadFile(archivePath); err == nil {
			_ = json.Unmarshal(b, &archive)
		}
		if b, err := os.ReadFile(activityPath); err == nil {
			_ = json.Unmarshal(b, &activity)
		}
		_ = json.NewEncoder(w).Encode(map[string]any{"inbox": inbox, "archive": archive, "activity": activity})
	})

	// POST /api/ai-memos/item (upsert by id) & DELETE /api/ai-memos/item?id=...
	mux.HandleFunc("/api/ai-memos/item", func(w http.ResponseWriter, r *http.Request) {
		ctx.MemoMu.Lock()
		defer ctx.MemoMu.Unlock()
		if r.Method == http.MethodDelete {
			id := strings.TrimSpace(r.URL.Query().Get("id"))
			if id == "" {
				http.Error(w, "missing id", http.StatusBadRequest)
				return
			}
			cur := readInboxMemos()
			next := make([]any, 0, len(cur))
			for _, it := range cur {
				if m, ok := it.(map[string]any); ok && fmt.Sprintf("%v", m["id"]) == id {
					continue
				}
				next = append(next, it)
			}
			if err := writeInbox(next); err != nil {
				http.Error(w, err.Error(), http.StatusInternalServerError)
				return
			}
			writeJSON(w, http.StatusOK, map[string]any{"ok": true, "count": len(next)})
			return
		}
		if r.Method != http.MethodPost {
			http.Error(w, "Method Not Allowed", http.StatusMethodNotAllowed)
			return
		}
		b, err := io.ReadAll(r.Body)
		if err != nil {
			http.Error(w, err.Error(), http.StatusBadRequest)
			return
		}
		var item map[string]any
		if err := json.Unmarshal(b, &item); err != nil {
			http.Error(w, err.Error(), http.StatusBadRequest)
			return
		}
		id := fmt.Sprintf("%v", item["id"])
		if id == "" || id == "<nil>" {
			id = fmt.Sprintf("memo_%d", time.Now().UnixMilli())
			item["id"] = id
		}
		cur := readInboxMemos()
		replaced := false
		for i, it := range cur {
			if m, ok := it.(map[string]any); ok && fmt.Sprintf("%v", m["id"]) == id {
				cur[i] = item
				replaced = true
				break
			}
		}
		if !replaced {
			cur = append(cur, item)
		}
		if err := writeInbox(cur); err != nil {
			http.Error(w, err.Error(), http.StatusInternalServerError)
			return
		}
		writeJSON(w, http.StatusOK, map[string]any{"ok": true, "id": id, "count": len(cur)})
	})

	// GET /api/ai-memo-counts (all games: .yarn inline // @ai + inbox.json yarn & total counts)
	mux.HandleFunc("/api/ai-memo-counts", func(w http.ResponseWriter, r *http.Request) {
		counts := map[string]int{}
		inboxCounts := countYarnInboxMemos(ctx.GameDir)
		for _, rel := range listNovelYarnFiles(ctx.GameDir) {
			data, err := os.ReadFile(filepath.Join(ctx.GameDir, rel))
			if err != nil {
				continue
			}
			n := 0
			for _, ln := range strings.Split(string(data), "\n") {
				if strings.Contains(ln, "// @ai") {
					n++
				}
			}
			counts[rel] = n + inboxCounts[rel]
		}
		for rel, n := range inboxCounts {
			if _, ok := counts[rel]; !ok {
				counts[rel] = n
			}
		}
		writeJSON(w, http.StatusOK, counts)
	})
}

func runYarnBuildWithTimeout(fgeBin, gameDir string) (string, error) {
	if fgeBin == "" {
		return "", nil
	}
	c, cancel := context.WithTimeout(context.Background(), 15*time.Second)
	defer cancel()
	talkDir := filepath.Join(gameDir, "assets", "talk")
	outPath := filepath.Join(talkDir, "dialogue.json")
	args := []string{"yarn", "build", talkDir, "-o", outPath}
	if _, err := os.Stat(filepath.Join(talkDir, "vocab.json")); err != nil {
		args = append(args, "--no-vocab")
	}
	cmd := exec.CommandContext(c, fgeBin, args...)
	cmd.Dir = gameDir
	out, err := cmd.CombinedOutput()
	return string(out), err
}

// newUnifiedLiveHandler builds a single-port live server mounting all detected capabilities
// (doc, yarn, replay, ai-memos) under withLocalGuard.
func newUnifiedLiveHandler(gameDir, editorDir, fgeBin string) http.Handler {
	return unifiedLivePreview(gameDir, editorDir, fgeBin, nil)
}

func unifiedLivePreview(gameDir, editorDir, fgeBin string, generation func() int64) http.Handler {
	ctx := &LiveContext{GameDir: gameDir, EditorDir: editorDir, FgeBin: fgeBin}
	projPath := filepath.Join(gameDir, "project.json")
	webDir := filepath.Join(gameDir, "build", "web-telemetry")
	mux := http.NewServeMux()

	// Detect capabilities
	yarnFiles := listNovelYarnFiles(gameDir)
	docs := listEditableDocs(gameDir)
	hasDoc := len(docs) > 0
	hasYarn := len(yarnFiles) > 0

	// Common: GET /api/config (100% compat with novel-editor + capabilities/defaultLayout/buildGen)
	mux.HandleFunc("/api/config", func(w http.ResponseWriter, r *http.Request) {
		title, _ := detectLiveProject(projPath)
		aspect, isPortrait := novelAspectOf(projPath)
		dw, dh := 480, 300
		if body, err := os.ReadFile(projPath); err == nil {
			var p struct {
				DesignWidth  int `json:"designWidth"`
				DesignHeight int `json:"designHeight"`
			}
			if json.Unmarshal(body, &p) == nil && p.DesignWidth > 0 && p.DesignHeight > 0 {
				dw, dh = p.DesignWidth, p.DesignHeight
			}
		}
		gameUrl := "/game/index.html?fge=autostart"
		if isPortrait {
			gameUrl = "/game/index.html?fge=portrait,autostart"
		}
		caps := []string{}
		if hasDoc {
			caps = append(caps, "doc")
		}
		if hasYarn {
			caps = append(caps, "yarn")
		}
		caps = append(caps, "replay", "ai-memos")
		defaultLayout := "unified"
		if hasYarn && !hasDoc {
			defaultLayout = "script-focus"
		} else if hasDoc && !hasYarn {
			defaultLayout = "game"
		}
		curYarns := listNovelYarnFiles(gameDir)
		if curYarns == nil {
			curYarns = []string{}
		}
		gen := ctx.BuildGen.Load()
		w.Header().Set("X-Fge-Build-Gen", strconv.FormatInt(gen, 10))
		writeJSON(w, http.StatusOK, map[string]any{
			"title":         title,
			"gameUrl":       gameUrl,
			"yarnFiles":     curYarns,
			"aspect":        aspect,
			"designWidth":   dw,
			"designHeight":  dh,
			"portrait":      isPortrait,
			"capabilities":  caps,
			"defaultLayout": defaultLayout,
			"buildGen":      gen,
		})
	})

	// Common: GET /api/meta (100% compat with game-live-editor)
	mux.HandleFunc("/api/meta", func(w http.ResponseWriter, r *http.Request) {
		w.Header().Set("Content-Type", "application/json; charset=utf-8")
		body, err := os.ReadFile(projPath)
		if err != nil {
			_, _ = w.Write([]byte(`{"title":"Flix_GE Game","designWidth":480,"designHeight":640,"resources":[],"live":{}}`))
			return
		}
		var raw map[string]any
		_ = json.Unmarshal(body, &raw)
		ed, _ := raw["editor"].(map[string]any)
		if ed == nil {
			ed = map[string]any{}
		}
		_ = json.NewEncoder(w).Encode(map[string]any{
			"title":        raw["title"],
			"designWidth":  raw["designWidth"],
			"designHeight": raw["designHeight"],
			"resources":    ed["resources"],
			"live":         ed["live"],
		})
	})

	// Doc & Memo modules (always mounted)
	registerUnifiedDocModule(mux, ctx)
	registerUnifiedMemoModule(mux, ctx)

	// Yarn module (mounted when .yarn files exist)
	if hasYarn {
		mux.HandleFunc("/api/yarn", func(w http.ResponseWriter, r *http.Request) {
			rel := strings.TrimSpace(r.URL.Query().Get("path"))
			if rel == "" {
				if ys := listNovelYarnFiles(gameDir); len(ys) > 0 {
					rel = ys[0]
				}
			}
			// Must be in listNovelYarnFiles AND resolve inside gameDir (EvalSymlinks)
			allowed := false
			for _, y := range listNovelYarnFiles(gameDir) {
				if y == filepath.ToSlash(rel) {
					allowed = true
					break
				}
			}
			full, safe := resolveWithinGameDir(gameDir, rel)
			if !allowed || !safe {
				http.Error(w, "Forbidden yarn path", http.StatusForbidden)
				return
			}
			if r.Method == http.MethodPut {
				b, err := io.ReadAll(r.Body)
				if err != nil {
					http.Error(w, err.Error(), http.StatusBadRequest)
					return
				}
				ctx.YarnMu.Lock()
				defer ctx.YarnMu.Unlock()
				if err := writeFileAtomic(full, b, 0o644); err != nil {
					http.Error(w, err.Error(), http.StatusInternalServerError)
					return
				}
				out, buildErr := runYarnBuildWithTimeout(ctx.FgeBin, gameDir)
				gen := ctx.BuildGen.Add(1)
				w.Header().Set("X-Fge-Build-Gen", strconv.FormatInt(gen, 10))
				if buildErr != nil {
					writeJSON(w, http.StatusOK, map[string]any{"ok": false, "error": out, "buildGen": gen})
					return
				}
				writeJSON(w, http.StatusOK, map[string]any{"ok": true, "buildGen": gen})
				return
			}
			b, err := os.ReadFile(full)
			if err != nil {
				http.Error(w, err.Error(), http.StatusNotFound)
				return
			}
			w.Header().Set("Content-Type", "text/plain; charset=utf-8")
			_, _ = w.Write(b)
		})

		mux.HandleFunc("/api/vars", func(w http.ResponseWriter, r *http.Request) {
			if r.Method == http.MethodPost {
				writeJSON(w, http.StatusOK, map[string]any{"ok": true})
				return
			}
			writeJSON(w, http.StatusOK, map[string]any{"declared": listNovelDeclaredVars(gameDir)})
		})

		mux.HandleFunc("/api/duck", func(w http.ResponseWriter, r *http.Request) {
			writeJSON(w, http.StatusOK, map[string]any{"ok": true})
		})

		mux.HandleFunc("/api/vocab", func(w http.ResponseWriter, r *http.Request) {
			writeJSON(w, http.StatusOK, buildNovelVocab(gameDir))
		})

		mux.HandleFunc("/api/speakers", func(w http.ResponseWriter, r *http.Request) {
			v := buildNovelVocab(gameDir)
			if sp, ok := v["speakers"]; ok {
				writeJSON(w, http.StatusOK, sp)
				return
			}
			writeJSON(w, http.StatusOK, []any{})
		})

		mux.HandleFunc("/api/graph", func(w http.ResponseWriter, r *http.Request) {
			if out, ok := runNovelYarnGraph(gameDir, resolveEngineDirForLive()); ok {
				w.Header().Set("Content-Type", "application/json; charset=utf-8")
				w.Header().Set("Cache-Control", "no-store")
				_, _ = w.Write(out)
				return
			}
			writeJSON(w, http.StatusOK, map[string]any{"nodes": []any{}, "edges": []any{}})
		})

		mux.HandleFunc("/api/game-file", func(w http.ResponseWriter, r *http.Request) {
			rel := r.URL.Query().Get("path")
			full, ok := safeNovelAssetPath(gameDir, rel)
			if !ok {
				writeJSON(w, http.StatusBadRequest, map[string]any{"error": "path は ゲームの assets の下の絵か音だけ"})
				return
			}
			if ct := novelAssetContentType(full); ct != "" {
				w.Header().Set("Content-Type", ct)
			}
			w.Header().Set("Cache-Control", "no-cache")
			http.ServeFile(w, r, full)
		})
	}

	// Only the game iframe reloads. Reloading the editor would discard unsaved edits.
	if generation != nil {
		mux.HandleFunc("/api/preview-generation", func(w http.ResponseWriter, r *http.Request) {
			w.Header().Set("Cache-Control", "no-store")
			fmt.Fprint(w, generation())
		})
	}
	// Static game & editor serving
	mux.HandleFunc("/game/", func(w http.ResponseWriter, r *http.Request) {
		rel := strings.TrimPrefix(r.URL.Path, "/game/")
		if rel == "" {
			rel = "index.html"
		}
		if generation != nil && rel == "index.html" {
			gen := generation()
			body, err := os.ReadFile(filepath.Join(webDir, rel))
			if err != nil {
				body = []byte("<!doctype html><meta charset=utf-8><p>Web ビルドを準備しています。進捗はダッシュボードで確認できます。</p>")
			}
			w.Header().Set("Cache-Control", "no-store")
			w.Header().Set("Content-Type", "text/html; charset=utf-8")
			w.Write(body)
			fmt.Fprintf(w, `<script>setInterval(async()=>{try{const r=await fetch('/api/preview-generation',{cache:'no-store'});if(r.ok && await r.json()!==%d)location.reload()}catch{}},2000)</script>`, gen)
			return
		}
		serveStaticFile(w, r, webDir, rel)
	})
	mux.HandleFunc("/", func(w http.ResponseWriter, r *http.Request) {
		rel := strings.TrimPrefix(r.URL.Path, "/")
		if rel == "" {
			rel = "index.html"
		}
		serveStaticFile(w, r, editorDir, rel)
	})
	return withLocalGuard(mux)
}
