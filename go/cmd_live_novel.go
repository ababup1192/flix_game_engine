package main

import (
	"encoding/json"
	"fmt"
	"io"
	"mime"
	"net/http"
	"net/url"
	"os"
	"os/exec"
	"path/filepath"
	"regexp"
	"sort"
	"strconv"
	"strings"
	"sync"
)

// newNovelLiveHandler serves the static flix-novel-editor dist/, the game's
// build/web-telemetry under /game/, and all /api/* endpoints in pure Go (zero Node.js).
func newNovelLiveHandler(gameDir, editorDir, engineDir string) http.Handler {
	mux := http.NewServeMux()
	var mu sync.Mutex
	dirtyEditors := map[string]bool{}

	// /game/ -> <gameDir>/build/web-telemetry (fallback: build/web)
	mux.HandleFunc("/game/", func(w http.ResponseWriter, r *http.Request) {
		w.Header().Set("Cache-Control", "no-store")
		gameDist := filepath.Join(gameDir, "build", "web-telemetry")
		if _, err := os.Stat(filepath.Join(gameDist, "index.html")); err != nil {
			gameDist = filepath.Join(gameDir, "build", "web")
		}
		if _, err := os.Stat(filepath.Join(gameDist, "index.html")); err != nil {
			http.Error(w, "Web ビルドがまだありません。bin/fge export-web . --telemetry を実行してください。", http.StatusServiceUnavailable)
			return
		}
		http.StripPrefix("/game/", http.FileServer(http.Dir(gameDist))).ServeHTTP(w, r)
	})

	// GET /api/config
	mux.HandleFunc("/api/config", func(w http.ResponseWriter, r *http.Request) {
		title, _ := detectLiveProject(filepath.Join(gameDir, "project.json"))
		aspect, isPortrait := novelAspectOf(filepath.Join(gameDir, "project.json"))
		gameURL := "/game/?fge=autostart"
		if isPortrait {
			gameURL = "/game/?fge=portrait,autostart"
		}
		writeJSON(w, http.StatusOK, map[string]any{
			"title":     title,
			"gameUrl":   gameURL,
			"gameDir":   gameDir,
			"yarnFiles": listNovelYarnFiles(gameDir),
			"aspect":    aspect,
		})
	})

	// GET & PUT /api/yarn?path=...
	mux.HandleFunc("/api/yarn", func(w http.ResponseWriter, r *http.Request) {
		rel := r.URL.Query().Get("path")
		full, ok := safeNovelYarnPath(gameDir, rel)
		if !ok {
			writeJSON(w, http.StatusBadRequest, map[string]any{"error": "path は .yarn でゲームのフォルダの中だけ"})
			return
		}
		switch r.Method {
		case http.MethodGet:
			data, err := os.ReadFile(full)
			if err != nil {
				writeJSON(w, http.StatusNotFound, map[string]any{"error": "無い"})
				return
			}
			w.Header().Set("Content-Type", "text/plain; charset=utf-8")
			w.Header().Set("Cache-Control", "no-store")
			_, _ = w.Write(data)
		case http.MethodPut:
			body, err := io.ReadAll(io.LimitReader(r.Body, 4<<20))
			if err != nil {
				writeJSON(w, http.StatusBadRequest, map[string]any{"ok": false, "log": err.Error()})
				return
			}
			if err := os.WriteFile(full, body, 0o644); err != nil {
				writeJSON(w, http.StatusInternalServerError, map[string]any{"ok": false, "log": err.Error()})
				return
			}
			okBuild, buildLog := runNovelYarnBuild(gameDir, engineDir)
			if okBuild {
				mu.Lock()
				for k := range dirtyEditors {
					dirtyEditors[k] = true
				}
				dirtyEditors["*"] = true
				mu.Unlock()
			}
			writeJSON(w, http.StatusOK, map[string]any{
				"ok":         okBuild,
				"errors":     []string{},
				"lineErrors": map[string]any{},
				"log":        buildLog,
			})
		default:
			w.WriteHeader(http.StatusMethodNotAllowed)
		}
	})

	// POST /api/play?path=&node=&line=&ed=&force=&client_rd=1
	mux.HandleFunc("/api/play", func(w http.ResponseWriter, r *http.Request) {
		node := r.URL.Query().Get("node")
		line, _ := strconv.Atoi(r.URL.Query().Get("line"))
		ed := r.URL.Query().Get("ed")
		clientRd := r.URL.Query().Get("client_rd") == "1"

		startRaw := fmt.Sprintf("POST /start?name=talk&talk=%s&banner=off", url.QueryEscape(node))
		if line > 0 {
			startRaw += fmt.Sprintf("&line=%d", line)
		}
		if node == "" {
			writeJSON(w, http.StatusOK, map[string]any{
				"mode": "none", "edits": 0, "vars": map[string]string{}, "unmet": nil,
			})
			return
		}

		mu.Lock()
		wasDirty := dirtyEditors["*"] || dirtyEditors[ed]
		delete(dirtyEditors, ed)
		delete(dirtyEditors, "*")
		mu.Unlock()

		resp := map[string]any{
			"mode":  "live",
			"edits": 0,
			"raw":   startRaw,
			"vars":  map[string]string{},
			"unmet": nil,
		}
		if wasDirty && clientRd {
			if treeBytes, err := os.ReadFile(filepath.Join(gameDir, "assets", "talk", "dialogue.json")); err == nil {
				resp["mode"] = "reload"
				resp["dialogueJson"] = string(treeBytes)
				resp["startRaw"] = startRaw
			}
		}
		writeJSON(w, http.StatusOK, resp)
	})

	// GET & POST /api/vars
	mux.HandleFunc("/api/vars", func(w http.ResponseWriter, r *http.Request) {
		if r.Method == http.MethodPost {
			writeJSON(w, http.StatusOK, map[string]any{"ok": true, "answer": "ok"})
			return
		}
		writeJSON(w, http.StatusOK, map[string]any{
			"ok":       true,
			"vars":     map[string]any{},
			"at":       nil,
			"declared": listNovelDeclaredVars(gameDir),
		})
	})

	// POST /api/duck
	mux.HandleFunc("/api/duck", func(w http.ResponseWriter, r *http.Request) {
		writeJSON(w, http.StatusOK, map[string]any{"ok": true})
	})

	// GET /api/vocab
	mux.HandleFunc("/api/vocab", func(w http.ResponseWriter, r *http.Request) {
		writeJSON(w, http.StatusOK, buildNovelVocab(gameDir))
	})

	// GET /api/graph
	mux.HandleFunc("/api/graph", func(w http.ResponseWriter, r *http.Request) {
		if out, ok := runNovelYarnGraph(gameDir, engineDir); ok {
			w.Header().Set("Content-Type", "application/json; charset=utf-8")
			w.Header().Set("Cache-Control", "no-store")
			_, _ = w.Write(out)
			return
		}
		writeJSON(w, http.StatusOK, map[string]any{"nodes": []any{}, "edges": []any{}})
	})

	// GET /api/game-file?path=...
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

	// Unified AI memo inbox (/api/ai-memos, schemaVersion 2)
	registerAiMemoRoutes(mux, gameDir)

	// GET /api/ai-memo-counts
	mux.HandleFunc("/api/ai-memo-counts", func(w http.ResponseWriter, r *http.Request) {
		counts := map[string]int{}
		inboxCounts := countYarnInboxMemos(gameDir)
		for _, rel := range listNovelYarnFiles(gameDir) {
			data, err := os.ReadFile(filepath.Join(gameDir, rel))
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

	// Static editor bundle (/)
	editorFS := http.FileServer(http.Dir(editorDir))
	mux.HandleFunc("/", func(w http.ResponseWriter, r *http.Request) {
		w.Header().Set("Cache-Control", "no-store")
		editorFS.ServeHTTP(w, r)
	})
	return withLocalGuard(mux)
}

func writeJSON(w http.ResponseWriter, status int, v any) {
	w.Header().Set("Content-Type", "application/json; charset=utf-8")
	w.Header().Set("Cache-Control", "no-store")
	w.WriteHeader(status)
	_ = json.NewEncoder(w).Encode(v)
}

func novelAspectOf(projPath string) (float64, bool) {
	body, err := os.ReadFile(projPath)
	if err != nil {
		return 1.6, false
	}
	var p struct {
		DesignWidth  float64 `json:"designWidth"`
		DesignHeight float64 `json:"designHeight"`
		Web          struct {
			PortraitDesign struct {
				Width     float64 `json:"width"`
				MinHeight float64 `json:"minHeight"`
			} `json:"portraitDesign"`
		} `json:"web"`
	}
	if json.Unmarshal(body, &p) != nil {
		return 1.6, false
	}
	if p.Web.PortraitDesign.Width > 0 && p.Web.PortraitDesign.MinHeight > 0 {
		return p.Web.PortraitDesign.Width / p.Web.PortraitDesign.MinHeight, true
	}
	if p.DesignWidth > 0 && p.DesignHeight > 0 {
		return p.DesignWidth / p.DesignHeight, false
	}
	return 1.6, false
}

func listNovelYarnFiles(gameDir string) []string {
	treePath := filepath.Join(gameDir, "assets", "talk", "dialogue.json")
	if body, err := os.ReadFile(treePath); err == nil {
		var tree struct {
			Files []string `json:"files"`
		}
		if json.Unmarshal(body, &tree) == nil && len(tree.Files) > 0 {
			var out []string
			for _, f := range tree.Files {
				clean := filepath.ToSlash(filepath.Clean(f))
				if _, err := os.Stat(filepath.Join(gameDir, filepath.FromSlash(clean))); err == nil {
					out = append(out, clean)
				}
			}
			if len(out) > 0 {
				return out
			}
		}
	}
	matches, _ := filepath.Glob(filepath.Join(gameDir, "assets", "talk", "*.yarn"))
	sort.Strings(matches)
	var out []string
	for _, m := range matches {
		if rel, err := filepath.Rel(gameDir, m); err == nil {
			out = append(out, filepath.ToSlash(rel))
		}
	}
	return out
}

func safeNovelYarnPath(gameDir, rel string) (string, bool) {
	if rel == "" || !strings.HasSuffix(rel, ".yarn") {
		return "", false
	}
	full := filepath.Clean(filepath.Join(gameDir, filepath.FromSlash(rel)))
	absGame, _ := filepath.Abs(gameDir)
	absFull, _ := filepath.Abs(full)
	if !strings.HasPrefix(absFull, absGame+string(os.PathSeparator)) {
		return "", false
	}
	return absFull, true
}

func safeNovelAssetPath(gameDir, rel string) (string, bool) {
	if rel == "" {
		return "", false
	}
	clean := filepath.Clean(filepath.FromSlash(rel))
	if !strings.HasPrefix(clean, "assets"+string(os.PathSeparator)) {
		return "", false
	}
	ext := strings.ToLower(filepath.Ext(clean))
	switch ext {
	case ".png", ".jpg", ".jpeg", ".webp", ".ogg", ".opus", ".wav", ".mp3":
	default:
		return "", false
	}
	full := filepath.Join(gameDir, clean)
	absAssets, _ := filepath.Abs(filepath.Join(gameDir, "assets"))
	absFull, _ := filepath.Abs(full)
	if !strings.HasPrefix(absFull, absAssets+string(os.PathSeparator)) {
		return "", false
	}
	if st, err := os.Stat(absFull); err != nil || st.IsDir() {
		return "", false
	}
	return absFull, true
}

func novelAssetContentType(path string) string {
	switch strings.ToLower(filepath.Ext(path)) {
	case ".ogg":
		return "audio/ogg"
	case ".opus":
		return "audio/opus"
	case ".wav":
		return "audio/wav"
	case ".mp3":
		return "audio/mpeg"
	case ".webp":
		return "image/webp"
	case ".png":
		return "image/png"
	case ".jpg", ".jpeg":
		return "image/jpeg"
	default:
		return mime.TypeByExtension(filepath.Ext(path))
	}
}

var (
	reYarnDeclare = regexp.MustCompile(`<<declare\s+(\$[^\s=]+)\s*=\s*(.+?)>>`)
	reYarnTitle   = regexp.MustCompile(`(?m)^title:\s*(\S+)`)
)

func listNovelDeclaredVars(gameDir string) []map[string]string {
	seen := map[string]bool{}
	out := []map[string]string{}
	for _, rel := range listNovelYarnFiles(gameDir) {
		data, err := os.ReadFile(filepath.Join(gameDir, rel))
		if err != nil {
			continue
		}
		for _, m := range reYarnDeclare.FindAllStringSubmatch(string(data), -1) {
			name, val := m[1], strings.TrimSpace(m[2])
			if !seen[name] {
				seen[name] = true
				out = append(out, map[string]string{"name": name, "value": val})
			}
		}
	}
	return out
}

func listNovelNodes(gameDir string) []map[string]string {
	seen := map[string]bool{}
	out := []map[string]string{}
	for _, rel := range listNovelYarnFiles(gameDir) {
		data, err := os.ReadFile(filepath.Join(gameDir, rel))
		if err != nil {
			continue
		}
		for _, m := range reYarnTitle.FindAllStringSubmatch(string(data), -1) {
			name := strings.TrimSpace(m[1])
			if name != "" && !seen[name] {
				seen[name] = true
				out = append(out, map[string]string{"name": name})
			}
		}
	}
	return out
}

func runNovelYarnBuild(gameDir, engineDir string) (bool, string) {
	fgeBin := filepath.Join(engineDir, "bin", "fge")
	if _, err := os.Stat(fgeBin); err != nil {
		fgeBin = filepath.Join(gameDir, "bin", "fge")
	}
	cmd := exec.Command(fgeBin, "yarn", "build", "assets/talk", "-o", "assets/talk/dialogue.json")
	cmd.Dir = gameDir
	out, err := cmd.CombinedOutput()
	return err == nil, string(out)
}

func runNovelYarnGraph(gameDir, engineDir string) ([]byte, bool) {
	fgeBin := filepath.Join(engineDir, "bin", "fge")
	if _, err := os.Stat(fgeBin); err != nil {
		fgeBin = filepath.Join(gameDir, "bin", "fge")
	}
	cmd := exec.Command(fgeBin, "yarn", "graph", "assets/talk", "--json")
	cmd.Dir = gameDir
	out, err := cmd.Output()
	if err != nil || len(out) == 0 {
		return nil, false
	}
	return out, true
}

func readNovelJSON(gameDir, rel string) map[string]any {
	data, err := os.ReadFile(filepath.Join(gameDir, filepath.FromSlash(rel)))
	if err != nil {
		return nil
	}
	var m map[string]any
	if json.Unmarshal(data, &m) != nil {
		return nil
	}
	return m
}

func buildNovelVocab(gameDir string) map[string]any {
	// 1. Speakers from assets/novel.story.json
	speakers := []map[string]string{}
	if story := readNovelJSON(gameDir, "assets/novel.story.json"); story != nil {
		if names, ok := story["names"].(map[string]any); ok {
			keys := make([]string, 0, len(names))
			for k := range names {
				keys = append(keys, k)
			}
			sort.Strings(keys)
			for _, k := range keys {
				speakers = append(speakers, map[string]string{"id": k, "label": fmt.Sprint(names[k])})
			}
		}
	}

	// 2. Textures & sounds from project.json for /api/game-file URLs
	textures := map[string]string{}
	sounds := map[string]string{}
	if proj := readNovelJSON(gameDir, "project.json"); proj != nil {
		if list, ok := proj["textures"].([]any); ok {
			for _, raw := range list {
				if item, ok := raw.(map[string]any); ok {
					n, _ := item["name"].(string)
					p, _ := item["path"].(string)
					if n != "" && p != "" {
						textures[n] = p
					}
				}
			}
		}
		if list, ok := proj["sounds"].([]any); ok {
			for _, raw := range list {
				if item, ok := raw.(map[string]any); ok {
					n, _ := item["name"].(string)
					p, _ := item["path"].(string)
					if n != "" && p != "" {
						sounds[n] = p
					}
				}
			}
		}
	}

	// 3. Builtin Yarn commands + vocab.std.json + vocab.json
	nodes := listNovelNodes(gameDir)
	commands := []map[string]any{
		{"name": "set", "summary": "変数に値を入れる", "params": []any{map[string]any{"name": "expression", "pos": 1, "type": "name"}}, "builtin": true},
		{"name": "if", "summary": "条件で分ける", "params": []any{map[string]any{"name": "expression", "pos": 1, "type": "name"}}, "builtin": true},
		{"name": "elseif", "summary": "別の条件で分ける", "params": []any{map[string]any{"name": "expression", "pos": 1, "type": "name"}}, "builtin": true},
		{"name": "else", "summary": "それ以外", "params": []any{}, "builtin": true},
		{"name": "endif", "summary": "if の終わり", "params": []any{}, "builtin": true},
		{"name": "jump", "summary": "ノードへ飛ぶ", "params": []any{map[string]any{"name": "node", "pos": 1, "req": true, "type": "name", "names": nodes}}, "builtin": true},
		{"name": "declare", "summary": "変数を宣言する", "params": []any{map[string]any{"name": "expression", "pos": 1, "type": "name"}}, "builtin": true},
	}

	mergedRaw := map[string]any{}
	for _, vf := range []string{"assets/talk/vocab.std.json", "assets/talk/vocab.json"} {
		if vdoc := readNovelJSON(gameDir, vf); vdoc != nil {
			if cmds, ok := vdoc["commands"].(map[string]any); ok {
				for k, v := range cmds {
					mergedRaw[k] = v
				}
			}
		}
	}
	cmdNames := make([]string, 0, len(mergedRaw))
	for k := range mergedRaw {
		cmdNames = append(cmdNames, k)
	}
	sort.Strings(cmdNames)
	for _, name := range cmdNames {
		rawCmd, ok := mergedRaw[name].(map[string]any)
		if !ok {
			continue
		}
		summary, _ := rawCmd["summary"].(string)
		var outParams []any
		if params, ok := rawCmd["params"].([]any); ok {
			for _, rp := range params {
				pm, ok := rp.(map[string]any)
				if !ok {
					continue
				}
				cp := map[string]any{}
				for pk, pv := range pm {
					if pk == "ref" || pk == "orNames" {
						continue
					}
					cp[pk] = pv
				}
				if ref, ok := pm["ref"].(map[string]any); ok {
					if items := resolveNovelRef(gameDir, ref, textures, sounds); len(items) > 0 {
						cp["names"] = items
					}
				}
				outParams = append(outParams, cp)
			}
		}
		commands = append(commands, map[string]any{
			"name":    name,
			"summary": summary,
			"params":  outParams,
		})
	}

	return map[string]any{
		"speakers": speakers,
		"commands": commands,
		"nodes":    nodes,
		"vars":     listNovelDeclaredVars(gameDir),
	}
}

func resolveNovelRef(gameDir string, ref map[string]any, textures, sounds map[string]string) []map[string]any {
	fromList, ok := ref["from"].([]any)
	if !ok {
		return nil
	}
	seen := map[string]bool{}
	var out []map[string]any
	for _, rawFrom := range fromList {
		fm, ok := rawFrom.(map[string]any)
		if !ok {
			continue
		}
		docRel, _ := fm["doc"].(string)
		keysPath, _ := fm["keys"].(string)
		if docRel == "" {
			continue
		}
		fullRel := filepath.ToSlash(filepath.Clean(filepath.Join("assets/talk", docRel)))
		docObj := readNovelJSON(gameDir, fullRel)
		if docObj == nil {
			continue
		}
		// Special case: project.json sounds[]
		if keysPath == "" {
			if pathExpr, _ := fm["path"].(string); strings.Contains(pathExpr, "sounds") {
				for sName, sPath := range sounds {
					if seen[sName] {
						continue
					}
					seen[sName] = true
					out = append(out, map[string]any{
						"name": sName,
						"url":  "/api/game-file?path=" + sPath,
					})
				}
			}
			continue
		}
		target := lookupNestedMap(docObj, keysPath)
		if target == nil {
			continue
		}
		keys := make([]string, 0, len(target))
		for k := range target {
			keys = append(keys, k)
		}
		sort.Strings(keys)
		for _, k := range keys {
			if seen[k] {
				continue
			}
			seen[k] = true
			item := map[string]any{"name": k}
			if str, ok := target[k].(string); ok {
				item["label"] = str
			} else if obj, ok := target[k].(map[string]any); ok {
				if lbl, ok := obj["label"].(string); ok {
					item["label"] = lbl
				}
				if tex, ok := obj["texture"].(string); ok {
					if tp, ok := textures[tex]; ok {
						item["url"] = "/api/game-file?path=" + tp
					}
				}
			}
			if sp, ok := sounds[k]; ok {
				item["url"] = "/api/game-file?path=" + sp
			}
			out = append(out, item)
		}
	}
	return out
}

func lookupNestedMap(root map[string]any, dotted string) map[string]any {
	cur := root
	for _, seg := range strings.Split(dotted, ".") {
		if seg == "" {
			continue
		}
		next, ok := cur[seg].(map[string]any)
		if !ok {
			return nil
		}
		cur = next
	}
	return cur
}
