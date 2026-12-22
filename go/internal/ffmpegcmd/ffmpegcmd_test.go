package ffmpegcmd

import (
	"bytes"
	"os"
	"path/filepath"
	"strings"
	"testing"

	"github.com/ababup1192/flix_game_engine/go/internal/javacmd"
)

func touch(t *testing.T, path string) string {
	t.Helper()
	if err := os.MkdirAll(filepath.Dir(path), 0o755); err != nil {
		t.Fatal(err)
	}
	if err := os.WriteFile(path, nil, 0o755); err != nil {
		t.Fatal(err)
	}
	return path
}

func devboxFFmpeg(t *testing.T, root string) string {
	return touch(t, filepath.Join(javacmd.DevboxBinPath(root), exe()))
}

// world は探す場所を全部注入した偽の機械。works に在る道だけが -version を通す。
type world struct {
	env   map[string]string
	path  string
	works map[string]bool
	brew  []string
	nix   []string
	warn  bytes.Buffer
}

func setup(t *testing.T) *world {
	w := &world{env: map[string]string{}, works: map[string]bool{}}
	oldGet, oldLook, oldGlob, oldBrew, oldNix, oldWorks, oldWarn := getenv, lookPath, glob, brewBins, nixGlob, ffmpegWorks, warn
	getenv = func(k string) string { return w.env[k] }
	lookPath = func(string) (string, error) {
		if w.path == "" {
			return "", os.ErrNotExist
		}
		return w.path, nil
	}
	glob = func(string) ([]string, error) { return w.nix, nil }
	brewBins = nil
	ffmpegWorks = func(c string) bool { return w.works[c] }
	warn = &w.warn
	t.Cleanup(func() {
		getenv, lookPath, glob, brewBins, nixGlob, ffmpegWorks, warn = oldGet, oldLook, oldGlob, oldBrew, oldNix, oldWorks, oldWarn
	})
	return w
}

func resolve(t *testing.T, game, engine string) string {
	t.Helper()
	p, _, err := Resolve(game, engine)
	if err != nil {
		t.Fatal(err)
	}
	return p
}

func TestFFMPEGWinsOverPath(t *testing.T) {
	w := setup(t)
	w.env["FFMPEG"] = "/x/ff"
	w.works["/x/ff"], w.works["/p/ffmpeg"] = true, true
	w.path = "/p/ffmpeg"
	if got := resolve(t, "", ""); got != "/x/ff" {
		t.Fatalf("got %q", got)
	}
}

func TestBrokenFFMPEGIsReportedThenSkipped(t *testing.T) {
	w := setup(t)
	w.env["FFMPEG"] = "/x/broken"
	w.path = "/p/ffmpeg"
	w.works["/p/ffmpeg"] = true
	if got := resolve(t, "", ""); got != "/p/ffmpeg" {
		t.Fatalf("got %q", got)
	}
	if !strings.Contains(w.warn.String(), "FFMPEG=/x/broken は動かない") {
		t.Fatalf("warn %q", w.warn.String())
	}
}

func TestPathBeatsDevbox(t *testing.T) {
	w := setup(t)
	game := t.TempDir()
	w.works[devboxFFmpeg(t, game)], w.works["/p/ffmpeg"] = true, true
	w.path = "/p/ffmpeg"
	if got := resolve(t, game, ""); got != "/p/ffmpeg" {
		t.Fatalf("got %q", got)
	}
}

func TestGameRootDevboxBeatsEngineDevbox(t *testing.T) {
	w := setup(t)
	game, engine := t.TempDir(), t.TempDir()
	g, e := devboxFFmpeg(t, game), devboxFFmpeg(t, engine)
	w.works[g], w.works[e] = true, true
	if got := resolve(t, game, engine); got != g {
		t.Fatalf("got %q", got)
	}
}

func TestFallsToEngineDevbox(t *testing.T) {
	w := setup(t)
	game, engine := t.TempDir(), t.TempDir()
	e := devboxFFmpeg(t, engine)
	w.works[e] = true
	if got := resolve(t, game, engine); got != e {
		t.Fatalf("got %q", got)
	}
}

func TestWorktreeBorrowsMainCheckoutDevbox(t *testing.T) {
	w := setup(t)
	main := t.TempDir()
	wt := filepath.Join(main, ".claude", "worktrees", "a")
	gitdir := filepath.Join(main, ".git", "worktrees", "a")
	touch(t, filepath.Join(gitdir, "commondir"))
	if err := os.WriteFile(filepath.Join(gitdir, "commondir"), []byte("../..\n"), 0o644); err != nil {
		t.Fatal(err)
	}
	touch(t, filepath.Join(wt, ".git"))
	if err := os.WriteFile(filepath.Join(wt, ".git"), []byte("gitdir: "+gitdir+"\n"), 0o644); err != nil {
		t.Fatal(err)
	}
	m := devboxFFmpeg(t, main)
	w.works[m] = true
	if got := resolve(t, "", wt); got != m {
		t.Fatalf("got %q", got)
	}
}

func TestFallsToBrewBin(t *testing.T) {
	w := setup(t)
	brew := t.TempDir()
	b := touch(t, filepath.Join(brew, exe()))
	brewBins = []string{brew}
	w.works[b] = true
	if got := resolve(t, "", ""); got != b {
		t.Fatalf("got %q", got)
	}
}

func TestNixStorePicksNewestWorking(t *testing.T) {
	w := setup(t)
	w.nix = []string{"/nix/store/a-ffmpeg-6-bin/bin/ffmpeg", "/nix/store/b-ffmpeg-7-bin/bin/ffmpeg"}
	w.works[w.nix[0]], w.works[w.nix[1]] = true, true
	if got := resolve(t, "", ""); got != w.nix[1] {
		t.Fatalf("got %q", got)
	}
}

func TestNotFoundSaysHowToInstall(t *testing.T) {
	setup(t)
	_, tried, err := Resolve("", "")
	if err == nil {
		t.Fatal("見つからないはず")
	}
	for _, want := range []string{"devbox add ffmpeg", "brew install ffmpeg", "FFMPEG=<パス>", "探した所"} {
		if !strings.Contains(err.Error(), want) {
			t.Fatalf("%q が文に無い: %s", want, err)
		}
	}
	if len(tried) == 0 {
		t.Fatal("探した所が空")
	}
}

func TestWindowsLooksWhereInstallersPut(t *testing.T) {
	env := map[string]string{"LocalAppData": "L", "USERPROFILE": "U", "ProgramData": "D"}
	got := osBins("windows", func(k string) string { return env[k] })
	want := []string{filepath.Join("L", "Microsoft", "WinGet", "Links"), filepath.Join("U", "scoop", "shims"), filepath.Join("D", "chocolatey", "bin")}
	if strings.Join(got, "|") != strings.Join(want, "|") {
		t.Fatalf("got %v", got)
	}
}
