package main

import (
	"archive/tar"
	"bufio"
	"compress/gzip"
	"encoding/json"
	"fmt"
	"io"
	"net"
	"net/http"
	"net/url"
	"os"
	"os/signal"
	"path/filepath"
	"regexp"
	"sort"
	"strconv"
	"strings"
	"syscall"
	"time"

	"github.com/ababup1192/flix_game_engine/go/internal/fgehome"
)

const liveUsage = `使い方:
  bin/fge live [<ゲームフォルダ>] [--port <数>] [--kind auto|game|novel] [--editor-dir <dist>] [--new-port | --replace]
      Node.js 不要でライブエディタを起動する（ノベル／ゲームを自動判別・未取得なら GitHub Release から自動取得）
      --new-port   別ゲームのエディタが起動中でも、別の空きポートで新規起動する
      --replace    別ゲームのエディタが起動中なら、古い方を止めて入れ替える
  bin/fge live --status
      起動中のライブエディタ一覧を表示する（終了済みプロセスは自動掃除）
  bin/fge live --stop [<ゲームフォルダ>]
      起動中のライブエディタを停止する`

type liveServerEntry struct {
	PID       int    `json:"pid"`
	Port      int    `json:"port"`
	URL       string `json:"url"`
	GameDir   string `json:"gameDir"`
	Title     string `json:"title"`
	Kind      string `json:"kind"`
	StartedAt string `json:"startedAt"`
}

func init() {
	register("live",
		"ライブエディタを起動する（Node 不要・重複起動検知・ノベル/ゲーム自動判別）",
		func(out, errOut *strings.Builder, rest []string, _ bool) int {
			return runLive(out, errOut, rest)
		})
}

func runLive(out, errOut *strings.Builder, args []string) int {
	var (
		gameDir   = "."
		port      = 5192
		portSet   = false
		kind      = "auto"
		editorDir = os.Getenv("FGE_LIVE_EDITOR_DIR")
		newPort   = false
		replace   = false
		statusCmd = false
		stopCmd   = false
	)
	for i := 0; i < len(args); i++ {
		switch args[i] {
		case "-h", "--help":
			out.WriteString(liveUsage + "\n")
			return 0
		case "--status":
			statusCmd = true
		case "--stop":
			stopCmd = true
		case "--new-port":
			newPort = true
		case "--replace":
			replace = true
		case "--port":
			if i+1 >= len(args) {
				errOut.WriteString("live: --port の後ろに番号が必要です\n")
				return 2
			}
			i++
			p, err := strconv.Atoi(args[i])
			if err != nil || p <= 0 || p > 65535 {
				errOut.WriteString("live: --port は 1..65535 の整数にしてください\n")
				return 2
			}
			port = p
			portSet = true
		case "--kind":
			if i+1 >= len(args) {
				errOut.WriteString("live: --kind の後ろに auto|game|novel が必要です\n")
				return 2
			}
			i++
			kind = args[i]
		case "--editor-dir":
			if i+1 >= len(args) {
				errOut.WriteString("live: --editor-dir の後ろにパスが必要です\n")
				return 2
			}
			i++
			editorDir = args[i]
		default:
			if strings.HasPrefix(args[i], "-") {
				fmt.Fprintf(errOut, "live: 知らない旗 %s\n%s\n", args[i], liveUsage)
				return 2
			}
			gameDir = args[i]
		}
	}

	absGame, err := filepath.Abs(gameDir)
	if err != nil {
		fmt.Fprintf(errOut, "live: パス解決に失敗: %v\n", err)
		return 1
	}

	if statusCmd {
		entries := loadActiveLiveServers()
		if len(entries) == 0 {
			out.WriteString("[fge live] 起動中のライブエディタはありません\n")
			return 0
		}
		fmt.Fprintf(out, "[fge live] 起動中のライブエディタ (%d 件):\n", len(entries))
		for _, e := range entries {
			fmt.Fprintf(out, "  - %s  (%s / %s / pid=%d)  dir=%s\n", e.URL, e.Title, e.Kind, e.PID, e.GameDir)
		}
		return 0
	}

	if stopCmd {
		entries := loadActiveLiveServers()
		stopped := 0
		var kept []liveServerEntry
		for _, e := range entries {
			if len(args) == 1 || e.GameDir == absGame {
				stopLivePID(e.PID)
				stopped++
			} else {
				kept = append(kept, e)
			}
		}
		saveLiveServers(kept)
		fmt.Fprintf(out, "[fge live] %d 件のライブエディタを停止しました\n", stopped)
		return 0
	}

	projPath := filepath.Join(absGame, "project.json")
	if _, err := os.Stat(projPath); err != nil {
		fmt.Fprintf(errOut, "live: project.json が見つかりません (%s)\n", projPath)
		return 1
	}

	title, detectedKind := detectLiveProject(projPath)
	if kind == "auto" {
		kind = detectedKind
	}

	// 1. Check already-running live editors in ~/.flix_ge/live-servers.json
	active := loadActiveLiveServers()
	for _, e := range active {
		if e.GameDir == absGame {
			out.WriteString(formatLiveBanner(e.URL, e.Title, e.Kind, true))
			return 0
		}
	}
	if len(active) > 0 && !newPort && !replace {
		other := active[0]
		if isTerminalStdin() {
			fmt.Fprintf(os.Stdout, "別のゲームのライブエディタが起動中です:\n  %s (%s / %s)\n", other.URL, other.Title, other.GameDir)
			fmt.Fprint(os.Stdout, "どうしますか？ [1] 別ポートで新規起動 / [2] 古い方を止めて差し替え / [3] キャンセル: ")
			sc := bufio.NewScanner(os.Stdin)
			ans := "3"
			if sc.Scan() {
				ans = strings.TrimSpace(sc.Text())
			}
			switch ans {
			case "1":
				newPort = true
			case "2":
				replace = true
			default:
				out.WriteString("[fge live] 起動をキャンセルしました\n")
				return 0
			}
		} else {
			fmt.Fprintf(errOut, "[fge live] 別のゲームのライブエディタがすでに起動中です:\n  %s (%s / %s / pid=%d)\n", other.URL, other.Title, other.GameDir, other.PID)
			errOut.WriteString("新規ポートで並べて起動するなら --new-port、差し替えるなら --replace を付けて再実行してください。\n")
			return 3
		}
	}
	if replace && len(active) > 0 {
		for _, e := range active {
			stopLivePID(e.PID)
		}
		saveLiveServers(nil)
		active = nil
	}

	// 2. Resolve static editor bundle (override -> cache -> local sibling dist -> GitHub Release)
	resolvedEditorDir, err := resolveEditorBundle(kind, editorDir, absGame)
	if err != nil {
		fmt.Fprintf(errOut, "live: エディタ本体を用意できませんでした: %v\n", err)
		return 1
	}

	// 3. Pick a free port
	ln, chosenPort, err := listenLivePort(port, portSet)
	if err != nil {
		fmt.Fprintf(errOut, "live: ポート確保に失敗: %v\n", err)
		return 1
	}
	serverURL := fmt.Sprintf("http://127.0.0.1:%d/", chosenPort)

	entry := liveServerEntry{
		PID:       os.Getpid(),
		Port:      chosenPort,
		URL:       serverURL,
		GameDir:   absGame,
		Title:     title,
		Kind:      kind,
		StartedAt: time.Now().Format(time.RFC3339),
	}
	active = append(loadActiveLiveServers(), entry)
	saveLiveServers(active)
	defer func() {
		var rem []liveServerEntry
		for _, e := range loadActiveLiveServers() {
			if e.PID != os.Getpid() {
				rem = append(rem, e)
			}
		}
		saveLiveServers(rem)
	}()

	// Print vibrant banner immediately to stdout so users & AI agents see it right away
	fmt.Fprint(os.Stdout, formatLiveBanner(serverURL, title, kind, false))

	var handler http.Handler
	if kind == "novel" {
		handler = newNovelLiveHandler(absGame, resolvedEditorDir, resolveEngineDirForLive())
	} else {
		fgeBin, _ := os.Executable()
		handler = newUnifiedLiveHandler(absGame, resolvedEditorDir, fgeBin)
	}
	srv := &http.Server{Handler: handler}
	sigCh := make(chan os.Signal, 1)
	signal.Notify(sigCh, os.Interrupt, syscall.SIGTERM)
	go func() {
		<-sigCh
		_ = srv.Close()
	}()

	if err := srv.Serve(ln); err != nil && err != http.ErrServerClosed {
		fmt.Fprintf(errOut, "live: サーバーエラー: %v\n", err)
		return 1
	}
	return 0
}

func formatLiveBanner(url, title, kind string, alreadyRunning bool) string {
	kindLabel := "ゲーム用ライブエディタ"
	if kind == "novel" {
		kindLabel = "ノベル用ライブエディタ"
	}
	head := "✨ Flix_GE Live Editor が起動しました！"
	if alreadyRunning {
		head = "✨ Flix_GE Live Editor はすでに起動中です！"
	}
	return fmt.Sprintf(
		"\n╭────────────────────────────────────────────────────────────╮\n"+
			"│  %-56s│\n"+
			"│                                                            │\n"+
			"│  ▶  %-53s│\n"+
			"│                                                            │\n"+
			"│  🎮 対象   : %s（%s）\n"+
			"│  ✨ 使い方 : ブラウザで開いて遊びながら調整したり、        │\n"+
			"│              「AIメモ」を貼って「AIメモを見て」と伝えてね！│\n"+
			"╰────────────────────────────────────────────────────────────╯\n\n",
		head, url, title, kindLabel,
	)
}

func detectLiveProject(projPath string) (title, kind string) {
	title = "Flix_GE Game"
	kind = "game"
	body, err := os.ReadFile(projPath)
	if err != nil {
		return title, kind
	}
	var proj struct {
		Title  string `json:"title"`
		Editor struct {
			Live struct {
				Kind string `json:"kind"`
			} `json:"live"`
			Resources []struct {
				ID      string `json:"id"`
				Pattern string `json:"pattern"`
			} `json:"resources"`
		} `json:"editor"`
	}
	if json.Unmarshal(body, &proj) != nil {
		return title, kind
	}
	if strings.TrimSpace(proj.Title) != "" {
		title = proj.Title
	}
	if k := strings.ToLower(strings.TrimSpace(proj.Editor.Live.Kind)); k == "novel" || k == "game" {
		return title, k
	}
	// 統合ライブエディタ（v0.2.0）はゲーム・ノベル・ハイブリッドを単一 UI で扱うため既定は "game"。
	// 旧 Elm 版を使いたい場合のみ project.json の editor.live.kind="novel" か --kind novel で明示する。
	return title, kind
}

func resolveEngineDirForLive() string {
	if env := os.Getenv("FGE_ENGINE"); env != "" {
		return env
	}
	if exe, err := os.Executable(); err == nil {
		cand := filepath.Dir(filepath.Dir(exe))
		if _, err := os.Stat(filepath.Join(cand, "bin", "fge")); err == nil {
			return cand
		}
	}
	home, _ := os.UserHomeDir()
	return filepath.Join(home, "Desktop", "flix_game_engine")
}

func resolveEditorBundle(kind, override, gameDir string) (string, error) {
	hasIndex := func(d string) bool {
		if d == "" {
			return false
		}
		info, err := os.Stat(filepath.Join(d, "index.html"))
		return err == nil && !info.IsDir()
	}
	if hasIndex(override) {
		return filepath.Abs(override)
	}
	// Prefer the matching editor shipped in the verified engine archive.
	if kind == "game" {
		if v := fgehome.ReadGameEngineVersion(gameDir); v != "" && filepath.Base(v) == v && v != "." && v != ".." {
			bundled := filepath.Join(fgehome.EngineDir(v), "engine_web", "live-editor")
			if hasIndex(bundled) {
				return bundled, nil
			}
		}
	}
	cacheDir := filepath.Join(fgehome.Home(), "editors", kind+"-live")
	if hasIndex(cacheDir) {
		return cacheDir, nil
	}

	// Local dev sibling repos fallback (works offline during development; skip when FGE_LIVE_NO_LOCAL_FALLBACK=1)
	if os.Getenv("FGE_LIVE_NO_LOCAL_FALLBACK") == "" {
		if home, err := os.UserHomeDir(); err == nil {
			var candidates []string
			if kind == "novel" {
				candidates = []string{
					filepath.Join(home, "Desktop", "flix-novel-editor", "editor", "dist"),
					filepath.Join(home, "Desktop", "flix-novel-editor", "dist"),
				}
			} else {
				candidates = []string{
					filepath.Join(home, "Desktop", "flix-game-live-editor", "editor", "dist"),
				}
			}
			for _, c := range candidates {
				if hasIndex(c) {
					return c, nil
				}
			}
		}
	}

	// Download pre-built static dist.tar.gz from public GitHub Releases into ~/.flix_ge/editors/<kind>-live/
	// Primary: flix_game_engine public release asset (<kind>-live-dist.tar.gz).
	// Fallback: standalone editor repo release asset (dist.tar.gz).
	repo := "flix-game-live-editor"
	if kind == "novel" {
		repo = "flix-novel-editor"
	}
	urls := []string{
		fmt.Sprintf("https://github.com/ababup1192/flix_game_engine/releases/latest/download/%s-live-dist.tar.gz", kind),
		fmt.Sprintf("https://github.com/ababup1192/%s/releases/latest/download/dist.tar.gz", repo),
	}
	var lastErr error
	var lastURL string
	for _, u := range urls {
		lastURL = u
		if err := downloadAndExtractTarGz(u, cacheDir); err == nil {
			lastErr = nil
			break
		} else {
			lastErr = err
		}
	}
	if lastErr != nil {
		return "", fmt.Errorf("GitHub Release (%s) の取得に失敗: %w（--editor-dir で手元の dist を指定できます）", lastURL, lastErr)
	}
	if !hasIndex(cacheDir) {
		return "", fmt.Errorf("展開した %s に index.html がありません", cacheDir)
	}
	return cacheDir, nil
}

func downloadAndExtractTarGz(url, destDir string) error {
	client := &http.Client{Timeout: 20 * time.Second}
	resp, err := client.Get(url)
	if err != nil {
		return err
	}
	defer resp.Body.Close()
	if resp.StatusCode != http.StatusOK {
		return fmt.Errorf("HTTP %d", resp.StatusCode)
	}
	gz, err := gzip.NewReader(resp.Body)
	if err != nil {
		return err
	}
	defer gz.Close()
	if err := os.MkdirAll(destDir, 0o755); err != nil {
		return err
	}
	tr := tar.NewReader(gz)
	for {
		hdr, err := tr.Next()
		if err == io.EOF {
			break
		}
		if err != nil {
			return err
		}
		clean := filepath.Clean(hdr.Name)
		if strings.HasPrefix(clean, "..") || filepath.IsAbs(clean) {
			continue
		}
		target := filepath.Join(destDir, clean)
		if hdr.Typeflag == tar.TypeDir {
			_ = os.MkdirAll(target, 0o755)
			continue
		}
		if hdr.Typeflag == tar.TypeReg {
			_ = os.MkdirAll(filepath.Dir(target), 0o755)
			f, err := os.Create(target)
			if err != nil {
				return err
			}
			_, copyErr := io.Copy(f, tr)
			_ = f.Close()
			if copyErr != nil {
				return copyErr
			}
		}
	}
	return nil
}

func liveRegistryPath() string {
	return filepath.Join(fgehome.Home(), "live-servers.json")
}

func loadActiveLiveServers() []liveServerEntry {
	body, err := os.ReadFile(liveRegistryPath())
	if err != nil {
		return nil
	}
	var all []liveServerEntry
	if json.Unmarshal(body, &all) != nil {
		return nil
	}
	var alive []liveServerEntry
	for _, e := range all {
		if e.PID > 0 && isPIDAlive(e.PID) {
			alive = append(alive, e)
		}
	}
	if len(alive) != len(all) {
		saveLiveServers(alive)
	}
	return alive
}

func saveLiveServers(entries []liveServerEntry) {
	p := liveRegistryPath()
	_ = os.MkdirAll(filepath.Dir(p), 0o755)
	if entries == nil {
		entries = []liveServerEntry{}
	}
	b, err := json.MarshalIndent(entries, "", "  ")
	if err != nil {
		return
	}
	_ = os.WriteFile(p, append(b, '\n'), 0o644)
}

func isPIDAlive(pid int) bool {
	if pid <= 0 {
		return false
	}
	proc, err := os.FindProcess(pid)
	if err != nil {
		return false
	}
	return proc.Signal(syscall.Signal(0)) == nil
}

func stopLivePID(pid int) {
	if pid <= 0 {
		return
	}
	if proc, err := os.FindProcess(pid); err == nil {
		_ = proc.Signal(syscall.SIGTERM)
	}
}

func isTerminalStdin() bool {
	fi, err := os.Stdin.Stat()
	return err == nil && (fi.Mode()&os.ModeCharDevice) != 0
}

func listenLivePort(startPort int, strict bool) (net.Listener, int, error) {
	maxTry := 20
	if strict {
		maxTry = 1
	}
	for i := 0; i < maxTry; i++ {
		p := startPort + i
		ln, err := net.Listen("tcp", fmt.Sprintf("127.0.0.1:%d", p))
		if err == nil {
			return ln, p, nil
		}
	}
	return nil, 0, fmt.Errorf("127.0.0.1:%d 付近に空きポートがありません", startPort)
}

var validFlowIDRe = regexp.MustCompile(`^[A-Za-z0-9_-]+$`)

func isLoopbackHost(hostport string) bool {
	host := hostport
	if h, _, err := net.SplitHostPort(hostport); err == nil {
		host = h
	}
	host = strings.Trim(strings.ToLower(host), "[]")
	return host == "127.0.0.1" || host == "localhost" || host == "::1"
}

// withLocalGuard protects local live-editor HTTP handlers against CSRF, DNS rebinding,
// and oversized write payloads.
func withLocalGuard(next http.Handler) http.Handler {
	return http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		if r.Host != "" && !isLoopbackHost(r.Host) {
			http.Error(w, "Forbidden host", http.StatusForbidden)
			return
		}
		isWrite := r.Method == http.MethodPost || r.Method == http.MethodPut ||
			r.Method == http.MethodDelete || r.Method == http.MethodPatch
		if isWrite {
			if sfs := strings.ToLower(strings.TrimSpace(r.Header.Get("Sec-Fetch-Site"))); sfs == "cross-site" {
				http.Error(w, "Forbidden cross-site request", http.StatusForbidden)
				return
			}
			if origin := strings.TrimSpace(r.Header.Get("Origin")); origin != "" {
				u, err := url.Parse(origin)
				if err != nil || !isLoopbackHost(u.Host) || (r.Host != "" && !strings.EqualFold(u.Host, r.Host)) {
					http.Error(w, "Forbidden origin", http.StatusForbidden)
					return
				}
			}
			r.Body = http.MaxBytesReader(w, r.Body, 8<<20)
		}
		next.ServeHTTP(w, r)
	})
}

func resolvePrimaryDocPath(gameDir string) (docPath, schemaPath string) {
	projPath := filepath.Join(gameDir, "project.json")
	docPath = filepath.Join(gameDir, "assets", "game.json")
	schemaPath = filepath.Join(gameDir, "assets", "game.schema.json")
	body, err := os.ReadFile(projPath)
	if err != nil {
		return
	}
	var proj struct {
		Editor struct {
			Resources []struct {
				Pattern string `json:"pattern"`
				Schema  string `json:"schema"`
				Role    string `json:"role"`
			} `json:"resources"`
		} `json:"editor"`
	}
	if json.Unmarshal(body, &proj) != nil {
		return
	}
	for _, r := range proj.Editor.Resources {
		if r.Role == "tuning" && r.Pattern != "" && !strings.Contains(r.Pattern, "*") {
			docPath = filepath.Join(gameDir, filepath.FromSlash(r.Pattern))
			if r.Schema != "" {
				schemaPath = filepath.Join(gameDir, filepath.FromSlash(r.Schema))
			}
			return
		}
	}
	return
}

// registerAiMemoRoutes mounts the unified /api/ai-memos endpoint (schemaVersion 2,
// supporting target.kind == "object" and "yarn") for both game and novel live editors.
func registerAiMemoRoutes(mux *http.ServeMux, gameDir string) {
	projPath := filepath.Join(gameDir, "project.json")
	memoDir := filepath.Join(gameDir, "debug", "ai-memos")
	mux.HandleFunc("/api/ai-memos", func(w http.ResponseWriter, r *http.Request) {
		w.Header().Set("Content-Type", "application/json; charset=utf-8")
		inboxPath := filepath.Join(memoDir, "inbox.json")
		archivePath := filepath.Join(memoDir, "archive.json")
		activityPath := filepath.Join(memoDir, "activity.json")
		if r.Method == http.MethodPost {
			b, err := io.ReadAll(r.Body)
			if err != nil {
				http.Error(w, err.Error(), 400)
				return
			}
			var payload map[string]any
			if err := json.Unmarshal(b, &payload); err != nil {
				http.Error(w, err.Error(), 400)
				return
			}
			_ = os.MkdirAll(memoDir, 0o755)
			docPath, _ := resolvePrimaryDocPath(gameDir)
			var curDoc any = map[string]any{}
			if db, err := os.ReadFile(docPath); err == nil {
				_ = json.Unmarshal(db, &curDoc)
			}
			title, _ := detectLiveProject(projPath)
			memos := normalizeAiMemos(payload["inbox"])
			inboxObj := map[string]any{
				"schemaVersion": 2,
				"updatedAt":     time.Now().UTC().Format(time.RFC3339),
				"project":       map[string]any{"title": title},
				"currentDoc":    curDoc,
				"memos":         memos,
			}
			if ib, err := json.MarshalIndent(inboxObj, "", "  "); err == nil {
				if err := os.WriteFile(inboxPath, append(ib, '\n'), 0o644); err != nil {
					http.Error(w, err.Error(), http.StatusInternalServerError)
					return
				}
			}
			if payload["archive"] != nil {
				if ab, err := json.MarshalIndent(payload["archive"], "", "  "); err == nil {
					if err := os.WriteFile(archivePath, append(ab, '\n'), 0o644); err != nil {
						http.Error(w, err.Error(), http.StatusInternalServerError)
						return
					}
				}
			}
			_, _ = w.Write([]byte(`{"ok":true}`))
			return
		}
		inbox := []any{}
		archive := []any{}
		activity := []any{}
		if b, err := os.ReadFile(inboxPath); err == nil {
			var obj map[string]any
			if json.Unmarshal(b, &obj) == nil {
				if m, ok := obj["memos"].([]any); ok {
					inbox = m
				}
			}
		}
		if b, err := os.ReadFile(archivePath); err == nil {
			_ = json.Unmarshal(b, &archive)
		}
		if b, err := os.ReadFile(activityPath); err == nil {
			_ = json.Unmarshal(b, &activity)
		}
		_ = json.NewEncoder(w).Encode(map[string]any{"inbox": inbox, "archive": archive, "activity": activity})
	})
}

func normalizeAiMemos(raw any) []any {
	items, ok := raw.([]any)
	if !ok {
		return []any{}
	}
	out := make([]any, 0, len(items))
	for _, it := range items {
		m, ok := it.(map[string]any)
		if !ok {
			out = append(out, it)
			continue
		}
		if tgt, ok := m["target"].(map[string]any); ok {
			if _, hasKind := tgt["kind"]; !hasKind {
				if _, hasFile := tgt["file"]; hasFile {
					tgt["kind"] = "yarn"
				} else {
					tgt["kind"] = "object"
				}
			}
		}
		out = append(out, m)
	}
	return out
}

func countYarnInboxMemos(gameDir string) map[string]int {
	counts := map[string]int{}
	inboxPath := filepath.Join(gameDir, "debug", "ai-memos", "inbox.json")
	b, err := os.ReadFile(inboxPath)
	if err != nil {
		return counts
	}
	var obj struct {
		Memos []struct {
			Target struct {
				Kind string `json:"kind"`
				File string `json:"file"`
			} `json:"target"`
		} `json:"memos"`
	}
	if json.Unmarshal(b, &obj) != nil {
		return counts
	}
	for _, m := range obj.Memos {
		if m.Target.Kind == "yarn" && m.Target.File != "" {
			rel := filepath.ToSlash(strings.TrimPrefix(m.Target.File, "./"))
			counts[rel]++
		}
	}
	return counts
}

func newLiveHandler(gameDir, editorDir string) http.Handler {
	projPath := filepath.Join(gameDir, "project.json")
	webDir := filepath.Join(gameDir, "build", "web-telemetry")
	flowsDir := filepath.Join(gameDir, "flows")

	resolvePrimaryDoc := func() (docPath, schemaPath string) {
		return resolvePrimaryDocPath(gameDir)
	}

	mux := http.NewServeMux()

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
		resp := map[string]any{
			"title":        raw["title"],
			"designWidth":  raw["designWidth"],
			"designHeight": raw["designHeight"],
			"resources":    ed["resources"],
			"live":         ed["live"],
		}
		_ = json.NewEncoder(w).Encode(resp)
	})

	mux.HandleFunc("/api/schema", func(w http.ResponseWriter, r *http.Request) {
		w.Header().Set("Content-Type", "application/json; charset=utf-8")
		_, schemaPath := resolvePrimaryDoc()
		if b, err := os.ReadFile(schemaPath); err == nil {
			_, _ = w.Write(b)
			return
		}
		_, _ = w.Write([]byte("{}"))
	})

	mux.HandleFunc("/api/doc", func(w http.ResponseWriter, r *http.Request) {
		w.Header().Set("Content-Type", "application/json; charset=utf-8")
		docPath, _ := resolvePrimaryDoc()
		if r.Method == http.MethodPost {
			b, err := io.ReadAll(r.Body)
			if err != nil {
				http.Error(w, err.Error(), 400)
				return
			}
			var tmp any
			if err := json.Unmarshal(b, &tmp); err != nil {
				http.Error(w, err.Error(), 400)
				return
			}
			pretty, _ := json.MarshalIndent(tmp, "", "  ")
			if err := os.WriteFile(docPath, append(pretty, '\n'), 0o644); err != nil {
				http.Error(w, err.Error(), http.StatusInternalServerError)
				return
			}
			_, _ = w.Write([]byte(`{"ok":true}`))
			return
		}
		if b, err := os.ReadFile(docPath); err == nil {
			_, _ = w.Write(b)
			return
		}
		_, _ = w.Write([]byte("{}"))
	})

	registerAiMemoRoutes(mux, gameDir)

	mux.HandleFunc("/api/flows", func(w http.ResponseWriter, r *http.Request) {
		w.Header().Set("Content-Type", "application/json; charset=utf-8")
		if r.Method == http.MethodPost {
			b, err := io.ReadAll(r.Body)
			if err != nil {
				http.Error(w, err.Error(), 400)
				return
			}
			var f map[string]any
			if err := json.Unmarshal(b, &f); err != nil {
				http.Error(w, err.Error(), 400)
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
			if err := os.MkdirAll(flowsDir, 0o755); err != nil {
				http.Error(w, err.Error(), http.StatusInternalServerError)
				return
			}
			pretty, _ := json.MarshalIndent(f, "", "  ")
			if err := os.WriteFile(filepath.Join(flowsDir, id+".flow.json"), append(pretty, '\n'), 0o644); err != nil {
				http.Error(w, err.Error(), http.StatusInternalServerError)
				return
			}
			_ = json.NewEncoder(w).Encode(map[string]any{"ok": true, "flow": f})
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

	mux.HandleFunc("/game/", func(w http.ResponseWriter, r *http.Request) {
		rel := strings.TrimPrefix(r.URL.Path, "/game/")
		if rel == "" {
			rel = "index.html"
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

func serveStaticFile(w http.ResponseWriter, r *http.Request, baseDir, rel string) {
	clean := filepath.Clean(rel)
	if strings.HasPrefix(clean, "..") || filepath.IsAbs(clean) {
		http.Error(w, "Forbidden", 403)
		return
	}
	full := filepath.Join(baseDir, clean)
	info, err := os.Stat(full)
	if err != nil || info.IsDir() {
		http.NotFound(w, r)
		return
	}
	w.Header().Set("Cache-Control", "no-store")
	if strings.HasSuffix(full, ".br") {
		inner := strings.TrimSuffix(full, ".br")
		if ct := liveMimeType(filepath.Ext(inner)); ct != "" {
			w.Header().Set("Content-Type", ct)
		}
		w.Header().Set("Content-Encoding", "br")
	} else if ct := liveMimeType(filepath.Ext(full)); ct != "" {
		w.Header().Set("Content-Type", ct)
	}
	http.ServeFile(w, r, full)
}

func liveMimeType(ext string) string {
	switch strings.ToLower(ext) {
	case ".html":
		return "text/html; charset=utf-8"
	case ".js":
		return "application/javascript; charset=utf-8"
	case ".css":
		return "text/css; charset=utf-8"
	case ".json":
		return "application/json; charset=utf-8"
	case ".wasm":
		return "application/wasm"
	case ".png":
		return "image/png"
	case ".webp":
		return "image/webp"
	case ".svg":
		return "image/svg+xml"
	case ".wav":
		return "audio/wav"
	case ".webm":
		return "audio/webm"
	default:
		return ""
	}
}
