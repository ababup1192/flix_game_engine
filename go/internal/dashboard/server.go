package dashboard

import (
	"bytes"
	"embed"
	"encoding/json"
	"errors"
	"io"
	"net"
	"net/http"
	"net/url"
	"os"
	"path/filepath"
	"regexp"
	"runtime"
	"strconv"
	"strings"
	"sync"
	"time"

	"github.com/ababup1192/flix_game_engine/go/internal/catalog"
	"github.com/ababup1192/flix_game_engine/go/internal/fetchengine"
	"github.com/ababup1192/flix_game_engine/go/internal/fgehome"
	"github.com/ababup1192/flix_game_engine/go/internal/fgeinstall"
	"github.com/ababup1192/flix_game_engine/go/internal/fontgate"
	"github.com/ababup1192/flix_game_engine/go/internal/newgame"
	"github.com/ababup1192/flix_game_engine/go/internal/posts"
)

//go:embed language.js
var languageJS []byte

//go:embed page.html
var pageHTML []byte

//go:embed crest.jpg
var guideBackdrop []byte

//go:embed icons/*
var toolIcons embed.FS

//go:embed icon.png
var brandIcon []byte

// AppName は /_api/whoami が返す名前。既に立っているサーバーが自分の物かを見分ける。
const AppName = "flix-ge-dashboard"

var templateNameRe = regexp.MustCompile(`^[a-z0-9][a-z0-9_-]*$`)

// Server はワークスペースのサーバーの頁と API。
type Server struct {
	scans sync.Map // directory -> *gameScan until the filesystem responds
	mu    sync.Mutex
	port  int

	install       *installState
	startInstall  func()
	latest        func() (fgehome.Latest, bool)
	installedList func() []string
	games         *gameProxies
	live          liveManager
	desktop       desktopManager
}

// NewServer は port で待つ前提の Server を作る。startInstall は engine を取る仕事を裏で始める（走っていれば何もしない）。
func NewServer(port int, install *installState, startInstall func(), latest func() (fgehome.Latest, bool)) *Server {
	return &Server{
		port:          port,
		install:       install,
		startInstall:  startInstall,
		latest:        latest,
		installedList: fgeinstall.InstalledVersions,
		live:          liveManager{build: buildLive, render: renderCover},
		games:         newGameProxies(execLauncher{log: os.Stderr, goos: runtime.GOOS}),
	}
}

// SetLauncher は子の bin/fge dashboard を起こす口を替える。
func (s *Server) SetLauncher(l Launcher) {
	s.games = newGameProxies(l)
}

// Close は起こした子を全部止める。
func (s *Server) Close() {
	s.desktop.close()
	s.live.close()
	s.games.stopAll()
}

func (s *Server) getPort() int {
	s.mu.Lock()
	defer s.mu.Unlock()
	return s.port
}

func (s *Server) allowedHosts() []string {
	p := strconv.Itoa(s.getPort())
	return []string{"127.0.0.1:" + p, "localhost:" + p}
}

func (s *Server) ServeHTTP(w http.ResponseWriter, r *http.Request) {
	if !guard(w, r, s.allowedHosts()) {
		return
	}
	path := r.URL.Path
	switch {
	case path == "/_studio/four":
		servePage(w, fourPage)
	case path == "/_studio":
		servePage(w, studioPage)
	case strings.HasPrefix(path, "/_api/studio/"):
		serveStudio(w, r)
	case path == "/_api/crest.jpg":
		w.Header().Set("Content-Type", "image/jpeg")
		w.Header().Set("Cache-Control", "private, max-age=86400")
		w.Write(guideBackdrop)
	case strings.HasPrefix(path, "/_api/icons/"):
		name := strings.TrimPrefix(path, "/_api/")
		data, err := toolIcons.ReadFile(name)
		if err != nil {
			http.NotFound(w, r)
			return
		}
		if strings.HasSuffix(name, ".svg") {
			w.Header().Set("Content-Type", "image/svg+xml")
		} else {
			w.Header().Set("Content-Type", "image/png")
		}
		w.Header().Set("Cache-Control", "private, max-age=86400")
		w.Write(data)
	case path == "/_api/icon.png":
		w.Header().Set("Content-Type", "image/png")
		w.Write(brandIcon)
	case path == "/_api/library":
		s.library(w, r)
	case path == "/_api/desktop/start":
		s.desktop.start(w, r)
	case path == "/_api/cover":
		g, ok := findGame(r.URL.Query().Get("name"))
		if ok {
			for _, rel := range []string{"build/shots/main.png", "build/shots/title.png", "reference/title.png"} {
				if file, valid := insideDir(g.Dir, filepath.Join(g.Dir, rel)); valid && strings.EqualFold(filepath.Ext(file), ".png") {
					w.Header().Set("Content-Type", "image/png")
					w.Header().Set("Cache-Control", "private, no-cache")
					http.ServeFile(w, r, file)
					return
				}
			}
		}
		http.NotFound(w, r)
	case path == "/_api/whoami":
		s.whoami(w)
	case strings.HasPrefix(path, "/_api/live/"):
		s.liveAction(w, r)
	case path == "/_api/state":
		s.state(w, r)
	case path == "/_api/engines/install":
		if r.Method != http.MethodPost {
			http.Error(w, "POST だけです", http.StatusMethodNotAllowed)
			return
		}
		s.startInstall()
		writeJSON(w, map[string]bool{"started": true})
	case strings.HasPrefix(path, "/_api/templates/"):
		s.templateImage(w, r)
	case strings.HasPrefix(path, "/_api/"):
		http.NotFound(w, r)
	case path == "/":
		s.page(w)
	default:
		s.gamePath(w, r)
	}
}

// guard は Host と（POST の時は）Origin が hosts のどれかの時だけ true を返す。違えば断りを書いて false。
func guard(w http.ResponseWriter, r *http.Request, hosts []string) bool {
	// WhyNot: Host を見ずに答えない — 外のサイトが DNS rebinding で自分の名前を 127.0.0.1 に向けると、頁と API を読まれる。
	if !contains(hosts, r.Host) {
		http.Error(w, "Host が違います", http.StatusForbidden)
		return false
	}
	if r.Method == http.MethodPost {
		if !isOwnOrigin(hosts, r.Header.Get("Origin")) {
			http.Error(w, "Origin が違います", http.StatusForbidden)
			return false
		}
	} else if r.Method != http.MethodGet && r.Method != http.MethodHead {
		http.Error(w, "GET と POST だけです", http.StatusMethodNotAllowed)
		return false
	}
	w.Header().Set("X-Content-Type-Options", "nosniff")
	w.Header().Set("Referrer-Policy", "no-referrer")
	return true
}

func isOwnOrigin(hosts []string, origin string) bool {
	for _, h := range hosts {
		if origin == "http://"+h {
			return true
		}
	}
	return false
}

func (s *Server) page(w http.ResponseWriter) {
	servePage(w, pageHTML)
}

func servePage(w http.ResponseWriter, html []byte) {
	w.Header().Set("Content-Type", "text/html; charset=utf-8")
	// WhyNot: 外の CDN や inline の外の物を読まない — 手元だけで開く頁で、網が無くても同じに見せる。
	w.Header().Set("Content-Security-Policy", "default-src 'self'; img-src 'self' data:; style-src 'unsafe-inline'; script-src 'unsafe-inline'; connect-src 'self'")
	w.Header().Set("Cache-Control", "no-store")
	w.Write(bytes.Replace(html, []byte("/* dashboard-language */"), languageJS, 1))
}

// gamePath は /<ゲーム名>/ の下を、workspace.json にある名前の時だけそのゲームの子へ中継する。
// 子を起こせない（ダッシュボードより前の版など）時は、/<ゲーム名>/ だけをワークスペースの頁で返し、理由を出す。
func (s *Server) gamePath(w http.ResponseWriter, r *http.Request) {
	name, rest, slash := strings.Cut(strings.TrimPrefix(r.URL.Path, "/"), "/")
	g, ok := findGame(name)
	if !ok {
		http.NotFound(w, r)
		return
	}
	if !slash {
		http.Redirect(w, r, "/"+url.PathEscape(name)+"/", http.StatusFound)
		return
	}
	// WhyNot: 外のサイトからの読み込みで子を起こさない — Host と Origin の検査を通る img や iframe の GET でも、プロセスは起きる。
	site := r.Header.Get("Sec-Fetch-Site")
	mayStart := site == "" || site == "same-origin" || site == "none"
	proxy, _, err := s.games.get(g, mayStart)
	if errors.Is(err, errNotStarted) {
		http.Error(w, "このゲームの頁はダッシュボードの頁から開いてください", http.StatusForbidden)
		return
	}
	if proxy != nil {
		proxy.ServeHTTP(w, r)
		return
	}
	if rest != "" {
		http.NotFound(w, r)
		return
	}
	s.page(w)
}

func findGame(name string) (fgehome.Game, bool) {
	if name == "" {
		return fgehome.Game{}, false
	}
	ws, err := fgehome.ReadWorkspace()
	if err != nil {
		return fgehome.Game{}, false
	}
	for _, g := range ws.Games {
		if g.Name == name {
			return g, true
		}
	}
	return fgehome.Game{}, false
}

func (s *Server) whoami(w http.ResponseWriter) {
	writeJSON(w, map[string]any{"app": AppName, "pid": os.Getpid()})
}

// State は /_api/state の形。頁はこれだけを読んで描く。
type State struct {
	Creating     []fgehome.Creation `json:"creating,omitempty"`
	CustomHome   string             `json:"customHome,omitempty"`
	Platform     string             `json:"platform"`
	Shortcut     string             `json:"shortcut"`
	WorkspaceDir string             `json:"workspaceDir"`
	FgePath      string             `json:"fgePath"`
	Engines      []string           `json:"engines"`
	Newest       string             `json:"newest,omitempty"`
	Latest       string             `json:"latest,omitempty"`
	Newer        bool               `json:"newer"`
	Templates    []TemplateCard     `json:"templates"`
	Games        []GameCard         `json:"games"`
	Install      InstallView        `json:"install"`
}

// TemplateCard はテンプレートのカード 1 枚。
type TemplateCard struct {
	Name     string `json:"name"`
	Title    string `json:"title,omitempty"`
	Summary  string `json:"summary,omitempty"`
	ImageURL string `json:"imageUrl,omitempty"`
}

// GameCard はゲームの一覧の 1 行。
type GameCard struct {
	Checking        bool         `json:"checking,omitempty"`
	Denied          bool         `json:"denied,omitempty"`
	Removed         bool         `json:"removed,omitempty"`
	DisplayName     string       `json:"displayName,omitempty"`
	ProjectModified int64        `json:"projectModified"`
	Title           string       `json:"title,omitempty"`
	CoverVersion    string       `json:"coverVersion,omitempty"`
	AIUpdatedAt     string       `json:"aiUpdatedAt,omitempty"`
	WebBuiltAt      string       `json:"webBuiltAt,omitempty"`
	HasCatalog      bool         `json:"hasCatalog,omitempty"` // bin/fge catalog build のページがある
	Desktop         DesktopState `json:"desktop"`
	Live            LiveState    `json:"live"`
	Name            string       `json:"name"`
	Dir             string       `json:"dir"`
	EngineVersion   string       `json:"engineVersion,omitempty"`
	Exists          bool         `json:"exists"`
	FontProvisional bool         `json:"fontProvisional,omitempty"`
	// Note はこのゲームの頁を中継できなかった理由（まだ開いていない・開けた時は空）。
	Note string `json:"note,omitempty"`
}

func (s *Server) state(w http.ResponseWriter, r *http.Request) {
	ws, err := fgehome.ReadWorkspace()
	if err != nil {
		http.Error(w, "workspace.json を読めません: "+err.Error(), http.StatusInternalServerError)
		return
	}
	st := State{Creating: fgehome.PendingCreations(ws),
		CustomHome: os.Getenv("FGE_HOME"), Platform: runtime.GOOS,
		Shortcut:     ws.Shortcut,
		WorkspaceDir: ws.Dir,
		FgePath:      filepath.Join(fgehome.BinDir(), fgeExeName()),
		Engines:      s.installedList(),
		Templates:    []TemplateCard{},
		Games:        []GameCard{},
		Install:      s.install.view(),
	}
	if runtime.GOOS == "darwin" {
		home, _ := os.UserHomeDir()
		if st.Shortcut == "created" || st.Shortcut == "applications" {
			st.Shortcut = ""
		}
		for _, dir := range []string{"/Applications", filepath.Join(home, "Applications")} {
			if _, err := os.Stat(filepath.Join(dir, "Flix_GE.app")); err == nil {
				st.Shortcut = "created"
				break
			}
		}
	}
	if st.Engines == nil {
		st.Engines = []string{}
	}
	if n := len(st.Engines); n > 0 {
		st.Newest = st.Engines[n-1]
		st.Templates = templateCards(fgehome.EngineDir(st.Newest))
	}
	if l, ok := s.latest(); ok {
		st.Latest = l.Version
		st.Newer = st.Newest != "" && fetchengine.IsNewer(st.Newest, l.Version)
	}
	scans := make([]*gameScan, len(ws.Games))
	for i, g := range ws.Games {
		if !g.Removed {
			scans[i] = s.scanGame(g.Dir)
		}
	}
	// A macOS permission prompt or a disconnected volume can block a filesystem call.
	// Bound the whole response, and reuse outstanding reads on the next poll.
	deadline := time.NewTimer(400 * time.Millisecond)
	defer deadline.Stop()
	expired := false
	for i, g := range ws.Games {
		var card GameCard
		if scan := scans[i]; scan != nil {
			if !expired {
				select {
				case <-scan.done:
				case <-deadline.C:
					expired = true
				case <-r.Context().Done():
					return
				}
			}
			select {
			case <-scan.done:
				card = scan.card
			default:
				card.Checking = true
			}
		}
		card.Name, card.Dir, card.Removed, card.DisplayName = g.Name, g.Dir, g.Removed, g.DisplayName
		card.Desktop = s.desktop.state(g.Dir)
		card.Live = s.live.state(g.Dir)
		card.Note = s.games.note(g.Name)
		st.Games = append(st.Games, card)
	}
	writeJSON(w, st)
}

type gameScan struct {
	done chan struct{}
	card GameCard
}

func (s *Server) scanGame(dir string) *gameScan {
	scan := &gameScan{done: make(chan struct{})}
	if existing, ok := s.scans.LoadOrStore(dir, scan); ok {
		return existing.(*gameScan)
	}
	go func() {
		defer close(scan.done)
		defer s.scans.Delete(dir)
		info, err := os.Stat(dir)
		if err != nil || !info.IsDir() {
			scan.card.Denied = os.IsPermission(err)
			return
		}
		if _, err := os.Stat(filepath.Join(dir, "project.json")); os.IsPermission(err) {
			scan.card.Denied = true
			return
		}
		_, noCatalog := os.Stat(filepath.Join(dir, filepath.FromSlash(catalog.PageFile)))
		scan.card = GameCard{
			HasCatalog: noCatalog == nil,
			Exists:     true, ProjectModified: projectModified(dir), Title: gameTitle(dir),
			CoverVersion:    activityTime(dir, "shots/main.png", "shots/title.png"),
			AIUpdatedAt:     activityTime(dir, "last-ai-edit"),
			WebBuiltAt:      activityTime(dir, "last-web-build", "web-telemetry-export/export.inputs"),
			EngineVersion:   fgehome.ReadGameEngineVersion(dir),
			FontProvisional: fontgate.Check(dir).State == fontgate.Provisional,
		}
	}()
	return scan
}

func templateCards(engineDir string) []TemplateCard {
	list, err := newgame.ListTemplates(engineDir)
	if err != nil {
		return []TemplateCard{}
	}
	cards := make([]TemplateCard, 0, len(list))
	for _, t := range list {
		c := TemplateCard{Name: t.Name, Title: t.Title, Summary: t.Summary}
		if _, err := os.Stat(templateImagePath(engineDir, t.Name)); err == nil {
			c.ImageURL = "/_api/templates/" + t.Name + "/title.png"
		}
		cards = append(cards, c)
	}
	return cards
}

func templateImagePath(engineDir, name string) string {
	return filepath.Join(engineDir, "templates", name, "reference", "title.png")
}

// templateImage は手元の最新の engine の templates/<名>/reference/title.png だけを出す。
func (s *Server) templateImage(w http.ResponseWriter, r *http.Request) {
	name, file, ok := strings.Cut(strings.TrimPrefix(r.URL.Path, "/_api/templates/"), "/")
	versions := s.installedList()
	if !ok || file != "title.png" || !templateNameRe.MatchString(name) || len(versions) == 0 {
		http.NotFound(w, r)
		return
	}
	engineDir := fgehome.EngineDir(versions[len(versions)-1])
	path, ok := insideDir(filepath.Join(engineDir, "templates"), templateImagePath(engineDir, name))
	if !ok {
		http.NotFound(w, r)
		return
	}
	w.Header().Set("Content-Type", "image/png")
	w.Header().Set("Cache-Control", "max-age=300")
	http.ServeFile(w, r, path)
}

// insideDir は path の symlink を辿った先が root の下にある時だけ、辿った先を返す。
func insideDir(root, path string) (string, bool) {
	realRoot, err := filepath.EvalSymlinks(root)
	if err != nil {
		return "", false
	}
	realPath, err := filepath.EvalSymlinks(path)
	if err != nil {
		return "", false
	}
	if !posts.Inside(realRoot, realPath) {
		return "", false
	}
	info, err := os.Stat(realPath)
	if err != nil || !info.Mode().IsRegular() {
		return "", false
	}
	return realPath, true
}

func fgeExeName() string {
	if os.PathSeparator == '\\' {
		return "fge.exe"
	}
	return "fge"
}

func writeJSON(w http.ResponseWriter, v any) {
	w.Header().Set("Content-Type", "application/json; charset=utf-8")
	w.Header().Set("Cache-Control", "no-store")
	json.NewEncoder(w).Encode(v)
}

func contains(list []string, v string) bool {
	for _, x := range list {
		if x == v {
			return true
		}
	}
	return false
}

// listenLocal は 127.0.0.1:port で待つ。塞がっていれば空いた番号で待つ。
func listenLocal(port int) (net.Listener, error) {
	ln, err := net.Listen("tcp", net.JoinHostPort("127.0.0.1", strconv.Itoa(port)))
	if err == nil || port == 0 {
		return ln, err
	}
	return net.Listen("tcp", "127.0.0.1:0")
}

func gameTitle(dir string) string {
	path, ok := insideDir(dir, filepath.Join(dir, "project.json"))
	if !ok {
		return ""
	}
	f, err := os.Open(path)
	if err != nil {
		return ""
	}
	defer f.Close()
	var meta struct {
		Title string `json:"title"`
	}
	if json.NewDecoder(io.LimitReader(f, 2<<20)).Decode(&meta) != nil {
		return ""
	}
	return strings.TrimSpace(meta.Title)
}
