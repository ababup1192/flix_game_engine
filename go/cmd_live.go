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
	"os"
	"os/exec"
	"os/signal"
	"path/filepath"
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

	// 2. For Yarn novel projects, launch the full Novel Live Editor (yarn-api.ts + local game static server)
	// so .yarn scripts, line playback (/api/play), and audio audition (/api/game-file) connect directly to this game.
	if kind == "novel" {
		if novelEditorRoot := resolveNovelEditorSource(editorDir); novelEditorRoot != "" {
			return runNovelLiveServer(absGame, title, novelEditorRoot, port, portSet, errOut)
		}
	}

	// 2b. Resolve static editor bundle (cache -> GitHub Release -> local dev fallback)
	resolvedEditorDir, err := resolveEditorBundle(kind, editorDir)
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

	srv := &http.Server{Handler: newLiveHandler(absGame, resolvedEditorDir)}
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
	for _, r := range proj.Editor.Resources {
		if strings.ToLower(strings.TrimSpace(r.ID)) == "yarn" || strings.Contains(strings.ToLower(r.Pattern), ".yarn") {
			return title, "novel"
		}
	}
	if matches, _ := filepath.Glob(filepath.Join(filepath.Dir(projPath), "assets", "talk", "*.yarn")); len(matches) > 0 {
		return title, "novel"
	}
	return title, kind
}

func projectHasPortraitDesign(projPath string) bool {
	body, err := os.ReadFile(projPath)
	if err != nil {
		return false
	}
	var proj struct {
		Web struct {
			PortraitDesign struct {
				Width     float64 `json:"width"`
				MinHeight float64 `json:"minHeight"`
			} `json:"portraitDesign"`
		} `json:"web"`
	}
	if json.Unmarshal(body, &proj) != nil {
		return false
	}
	return proj.Web.PortraitDesign.Width > 0 && proj.Web.PortraitDesign.MinHeight > 0
}

func resolveNovelEditorSource(override string) string {
	isNovelSrc := func(d string) bool {
		if d == "" {
			return false
		}
		_, errApi := os.Stat(filepath.Join(d, "server", "yarn-api.ts"))
		_, errVite := os.Stat(filepath.Join(d, "node_modules", ".bin", "vite"))
		return errApi == nil && errVite == nil
	}
	if isNovelSrc(override) {
		abs, _ := filepath.Abs(override)
		return abs
	}
	if env := os.Getenv("FGE_NOVEL_EDITOR_SRC"); isNovelSrc(env) {
		abs, _ := filepath.Abs(env)
		return abs
	}
	home, _ := os.UserHomeDir()
	candidates := []string{
		filepath.Join(home, "Desktop", "flix-novel-editor", "editor"),
		filepath.Join(home, "flix-novel-editor", "editor"),
	}
	for _, c := range candidates {
		if isNovelSrc(c) {
			return c
		}
	}
	return ""
}

func findNodeBinDir() string {
	if p, err := exec.LookPath("node"); err == nil {
		return filepath.Dir(p)
	}
	matches, _ := filepath.Glob("/nix/store/*nodejs*/bin/node")
	if len(matches) > 0 {
		return filepath.Dir(matches[0])
	}
	return ""
}

func runNovelLiveServer(absGame, title, novelEditorDir string, port int, portSet bool, errOut io.Writer) int {
	// 1. Serve the game's build/web-telemetry (or build/web) on an ephemeral localhost port
	gameLn, err := net.Listen("tcp", "127.0.0.1:0")
	if err != nil {
		fmt.Fprintf(errOut, "live: ゲーム配信ポート確保に失敗: %v\n", err)
		return 1
	}
	gamePort := gameLn.Addr().(*net.TCPAddr).Port
	gameURL := fmt.Sprintf("http://127.0.0.1:%d/", gamePort)
	if projectHasPortraitDesign(filepath.Join(absGame, "project.json")) {
		gameURL += "?fge=portrait"
	}

	gameMux := http.NewServeMux()
	gameMux.HandleFunc("/", func(w http.ResponseWriter, r *http.Request) {
		w.Header().Set("Cache-Control", "no-store")
		w.Header().Set("Access-Control-Allow-Origin", "*")
		gameDist := filepath.Join(absGame, "build", "web-telemetry")
		if _, err := os.Stat(filepath.Join(gameDist, "index.html")); err != nil {
			gameDist = filepath.Join(absGame, "build", "web")
		}
		if _, err := os.Stat(filepath.Join(gameDist, "index.html")); err != nil {
			http.Error(w, "Web ビルドがまだありません。bin/fge export-web . --telemetry を実行してください。", http.StatusServiceUnavailable)
			return
		}
		http.FileServer(http.Dir(gameDist)).ServeHTTP(w, r)
	})
	gameSrv := &http.Server{Handler: gameMux}
	go func() { _ = gameSrv.Serve(gameLn) }()
	defer gameSrv.Close()

	// 2. Pick a free port for the Novel Live Editor Vite server
	ln, chosenPort, err := listenLivePort(port, portSet)
	if err != nil {
		fmt.Fprintf(errOut, "live: ポート確保に失敗: %v\n", err)
		return 1
	}
	_ = ln.Close()
	serverURL := fmt.Sprintf("http://127.0.0.1:%d/", chosenPort)

	// 3. Locate engine dir & node
	engineDir := os.Getenv("FGE_ENGINE")
	if engineDir == "" {
		if exe, err := os.Executable(); err == nil {
			cand := filepath.Dir(filepath.Dir(exe))
			if _, err := os.Stat(filepath.Join(cand, "bin", "fge")); err == nil {
				engineDir = cand
			}
		}
	}
	if engineDir == "" {
		home, _ := os.UserHomeDir()
		engineDir = filepath.Join(home, "Desktop", "flix_game_engine")
	}

	viteBin := filepath.Join(novelEditorDir, "node_modules", ".bin", "vite")
	cmd := exec.Command(viteBin, "--host", "127.0.0.1", "--port", strconv.Itoa(chosenPort), "--strictPort", "--bypass-lock")
	cmd.Dir = novelEditorDir
	env := os.Environ()
	if nodeDir := findNodeBinDir(); nodeDir != "" {
		env = append(env, "PATH="+nodeDir+":/opt/homebrew/bin:/usr/local/bin:"+os.Getenv("PATH"))
	}
	env = append(env,
		"GAME_DIR="+absGame,
		"GAME_URL="+gameURL,
		"FGE_ENGINE="+engineDir,
	)
	cmd.Env = env
	cmd.Stdout = io.Discard
	cmd.Stderr = io.Discard

	if err := cmd.Start(); err != nil {
		fmt.Fprintf(errOut, "live: ノベルライブエディタ起動に失敗: %v\n", err)
		return 1
	}

	// Wait until the Vite server responds (up to 10s)
	client := &http.Client{Timeout: 400 * time.Millisecond}
	ready := false
	for i := 0; i < 40; i++ {
		if resp, err := client.Get(serverURL); err == nil {
			_ = resp.Body.Close()
			ready = true
			break
		}
		time.Sleep(250 * time.Millisecond)
	}
	if !ready {
		_ = cmd.Process.Kill()
		fmt.Fprintf(errOut, "live: ノベルライブエディタ (%s) の起動がタイムアウトしました\n", serverURL)
		return 1
	}

	entry := liveServerEntry{
		PID:       os.Getpid(),
		Port:      chosenPort,
		URL:       serverURL,
		GameDir:   absGame,
		Title:     title,
		Kind:      "novel",
		StartedAt: time.Now().Format(time.RFC3339),
	}
	active := append(loadActiveLiveServers(), entry)
	saveLiveServers(active)
	defer func() {
		if cmd.Process != nil {
			_ = cmd.Process.Kill()
		}
		var rem []liveServerEntry
		for _, e := range loadActiveLiveServers() {
			if e.PID != os.Getpid() {
				rem = append(rem, e)
			}
		}
		saveLiveServers(rem)
	}()

	fmt.Fprint(os.Stdout, formatLiveBanner(serverURL, title, "novel", false))

	sigCh := make(chan os.Signal, 1)
	signal.Notify(sigCh, os.Interrupt, syscall.SIGTERM)
	doneCh := make(chan error, 1)
	go func() { doneCh <- cmd.Wait() }()

	select {
	case <-sigCh:
		if cmd.Process != nil {
			_ = cmd.Process.Signal(syscall.SIGTERM)
		}
		return 0
	case <-doneCh:
		return 0
	}
}

func resolveEditorBundle(kind, override string) (string, error) {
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
	cacheDir := filepath.Join(fgehome.Home(), "editors", kind+"-live")
	if hasIndex(cacheDir) {
		return cacheDir, nil
	}

	// Local dev sibling repos fallback (works offline during development)
	if home, err := os.UserHomeDir(); err == nil {
		var candidates []string
		if kind == "novel" {
			candidates = []string{
				filepath.Join(home, "Desktop", "flix-novel-editor", "dist"),
				filepath.Join(home, "Desktop", "flix-ge-lp", "novel-editor", "demo"),
			}
		} else {
			candidates = []string{
				filepath.Join(home, "Desktop", "flix-game-live-editor", "editor", "dist"),
				filepath.Join(home, "Desktop", "flix-ge-lp", "live-editor", "demo"),
			}
		}
		for _, c := range candidates {
			if hasIndex(c) {
				return c, nil
			}
		}
	}

	// Download pre-built static dist.tar.gz from GitHub Releases into ~/.flix_ge/editors/<kind>-live/
	repo := "flix-game-live-editor"
	if kind == "novel" {
		repo = "flix-novel-editor"
	}
	tarURL := fmt.Sprintf("https://github.com/ababup1192/%s/releases/latest/download/dist.tar.gz", repo)
	if err := downloadAndExtractTarGz(tarURL, cacheDir); err != nil {
		return "", fmt.Errorf("GitHub Release (%s) の取得に失敗: %w（--editor-dir で手元の dist を指定できます）", tarURL, err)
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

func newLiveHandler(gameDir, editorDir string) http.Handler {
	projPath := filepath.Join(gameDir, "project.json")
	webDir := filepath.Join(gameDir, "build", "web-telemetry")
	memoDir := filepath.Join(gameDir, "debug", "ai-memos")
	flowsDir := filepath.Join(gameDir, "flows")

	resolvePrimaryDoc := func() (docPath, schemaPath string) {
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
			_ = os.WriteFile(docPath, append(pretty, '\n'), 0o644)
			_, _ = w.Write([]byte(`{"ok":true}`))
			return
		}
		if b, err := os.ReadFile(docPath); err == nil {
			_, _ = w.Write(b)
			return
		}
		_, _ = w.Write([]byte("{}"))
	})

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
			docPath, _ := resolvePrimaryDoc()
			var curDoc any = map[string]any{}
			if db, err := os.ReadFile(docPath); err == nil {
				_ = json.Unmarshal(db, &curDoc)
			}
			title, _ := detectLiveProject(projPath)
			inboxObj := map[string]any{
				"schemaVersion": 1,
				"updatedAt":     time.Now().UTC().Format(time.RFC3339),
				"project":       map[string]any{"title": title},
				"currentDoc":    curDoc,
				"memos":         payload["inbox"],
			}
			if ib, err := json.MarshalIndent(inboxObj, "", "  "); err == nil {
				_ = os.WriteFile(inboxPath, append(ib, '\n'), 0o644)
			}
			if payload["archive"] != nil {
				if ab, err := json.MarshalIndent(payload["archive"], "", "  "); err == nil {
					_ = os.WriteFile(archivePath, append(ab, '\n'), 0o644)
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
			_ = os.MkdirAll(flowsDir, 0o755)
			pretty, _ := json.MarshalIndent(f, "", "  ")
			_ = os.WriteFile(filepath.Join(flowsDir, filepath.Base(id)+".flow.json"), append(pretty, '\n'), 0o644)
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

	return mux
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
