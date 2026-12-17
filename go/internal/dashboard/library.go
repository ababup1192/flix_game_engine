package dashboard

import (
	"encoding/json"
	"errors"
	"net/http"
	"os"
	"os/exec"
	"path/filepath"
	"runtime"
	"strings"
	"sync"
	"unicode"

	"github.com/ababup1192/flix_game_engine/go/internal/fgehome"
)

func projectModified(dir string) int64 {
	if fi, err := os.Stat(filepath.Join(dir, "project.json")); err == nil {
		return fi.ModTime().UnixMilli()
	}
	return 0
}

var libraryMu sync.Mutex

func (s *Server) library(w http.ResponseWriter, r *http.Request) {
	if r.Method != http.MethodPost {
		http.Error(w, "POST だけです", 405)
		return
	}
	var q struct{ Action, Name, Dir, Title string }
	if json.NewDecoder(http.MaxBytesReader(w, r.Body, 8192)).Decode(&q) != nil {
		http.Error(w, "入力を確認してください", 400)
		return
	}
	libraryMu.Lock()
	defer libraryMu.Unlock()
	unlock, err := fgehome.Lock(fgehome.LockPath(), nil)
	if err != nil {
		http.Error(w, "一覧をロックできません", 500)
		return
	}
	defer unlock()
	ws, err := fgehome.ReadWorkspace()
	if err != nil {
		http.Error(w, "一覧を読み込めません", 500)
		return
	}
	switch q.Action {
	case "skip":
		ws.Shortcut = "skip"
	case "shortcut":
		if err := createShortcut(); err != nil {
			http.Error(w, err.Error(), 409)
			return
		}
		ws.Shortcut = "created"
		if runtime.GOOS == "darwin" {
			ws.Shortcut = "applications"
		}
	default:
		var game *fgehome.Game
		for i, g := range ws.Games {
			if g.Name == q.Name && g.Dir == q.Dir {
				game = &ws.Games[i]
				break
			}
		}
		if game == nil {
			http.Error(w, "ゲームが見つかりません", 404)
			return
		}
		switch q.Action {
		case "rename":
			title := strings.TrimSpace(q.Title)
			if len([]rune(title)) > 80 || strings.IndexFunc(title, unicode.IsControl) >= 0 {
				http.Error(w, "表示名は80文字以内で入力してください", 400)
				return
			}
			game.DisplayName = title
		case "remove":
			live := s.live.state(game.Dir)
			if live.Busy || live.URL != "" || s.desktop.state(game.Dir).Running {
				http.Error(w, "先にゲームとライブエディタを終了してください", 409)
				return
			}
			game.Removed = true
		case "restore":
			game.Removed = false
		default:
			http.Error(w, "操作を確認してください", 400)
			return
		}
	}
	if err := fgehome.WriteWorkspace(ws); err != nil {
		http.Error(w, "一覧を保存できません", 500)
		return
	}
	writeJSON(w, true)
}

func createShortcut() error {
	home, err := os.UserHomeDir()
	if err != nil {
		return err
	}
	bin := filepath.Join(fgehome.BinDir(), fgeExeName())
	if info, e := os.Stat(bin); e != nil || !info.Mode().IsRegular() {
		return errors.New("インストール済みの fge が見つかりません")
	}
	desktop := filepath.Join(home, "Desktop")
	switch runtime.GOOS {
	case "darwin":
		err := writeLauncher("/Applications", bin, "darwin")
		if !errors.Is(err, os.ErrPermission) {
			return err
		}
		apps := filepath.Join(home, "Applications")
		if err := os.MkdirAll(apps, 0755); err != nil {
			return err
		}
		return writeLauncher(apps, bin, "darwin")
	case "windows":
		cmd := exec.Command("powershell.exe", "-NoProfile", "-NonInteractive", "-Command", `
 $ErrorActionPreference='Stop'
 $path=Join-Path ([Environment]::GetFolderPath('DesktopDirectory')) 'Flix_GE.lnk'
 if(Test-Path -LiteralPath $path){exit 1}
 $s=(New-Object -ComObject WScript.Shell).CreateShortcut($path)
 $s.TargetPath=$env:FLIX_SHORTCUT_BIN
 $s.Arguments='dashboard'
 $s.WorkingDirectory=[Environment]::GetFolderPath('UserProfile')
 $s.WindowStyle=7
 $s.Save()`)
		cmd.Env = append(os.Environ(), "FLIX_SHORTCUT_BIN="+bin)
		if cmd.Run() != nil {
			return errors.New("ショートカットを作成できません。同名のファイルがないか確認してください")
		}
		return nil
	case "linux":
		if out, e := exec.Command("xdg-user-dir", "DESKTOP").Output(); e == nil && filepath.IsAbs(strings.TrimSpace(string(out))) {
			desktop = strings.TrimSpace(string(out))
		}
	}
	return writeLauncher(desktop, bin, runtime.GOOS)
}

func writeLauncher(destination, bin, platform string) error {
	path := filepath.Join(destination, "Flix_GE")
	var data string
	switch platform {
	case "darwin":
		app := path + ".app"
		if err := os.Mkdir(app, 0755); err != nil {
			return err
		}
		path = filepath.Join(app, "Contents", "MacOS", "Flix_GE")
		if err := os.MkdirAll(filepath.Dir(path), 0755); err != nil {
			return err
		}
		resources := filepath.Join(app, "Contents", "Resources")
		if err := os.MkdirAll(resources, 0755); err != nil {
			return err
		}
		if err := os.WriteFile(filepath.Join(resources, "Flix_GE.icns"), macIcon, 0644); err != nil {
			return err
		}
		if err := os.WriteFile(filepath.Join(app, "Contents", "Info.plist"), []byte(`<plist version="1.0"><dict><key>CFBundleIconFile</key><string>Flix_GE.icns</string><key>CFBundleIdentifier</key><string>dev.flixge.dashboard</string><key>CFBundleName</key><string>Flix_GE</string><key>CFBundleExecutable</key><string>Flix_GE</string><key>CFBundlePackageType</key><string>APPL</string><key>LSUIElement</key><true/></dict></plist>`), 0644); err != nil {
			return err
		}
		quote := func(v string) string { return "'" + strings.ReplaceAll(v, "'", "'\\''") + "'" }
		data = "#!/bin/sh\ncd \"$HOME\" || exit 1\nexport FGE_HOME=" + quote(fgehome.Home()) + "\n/usr/bin/nohup " + quote(bin) + " dashboard </dev/null >/dev/null 2>&1 &\n"
	case "linux":
		path += ".desktop"
		escaped := strings.NewReplacer("\\", "\\\\\\\\", "\"", "\\\\\"", "$", "\\\\$", "`", "\\\\`", "%", "%%").Replace(bin)
		data = "[Desktop Entry]\nType=Application\nName=Flix_GE\nTerminal=false\nExec=\"" + escaped + "\" dashboard\n"
	default:
		return errors.New("この OS には対応していません")
	}
	f, err := os.OpenFile(path, os.O_CREATE|os.O_EXCL|os.O_WRONLY, 0755)
	if err != nil {
		return err
	}
	_, err = f.WriteString(data)
	if closeErr := f.Close(); err == nil {
		err = closeErr
	}
	return err
}
