package newgame

import (
	"errors"
	"os"
	"path/filepath"
	"strings"
	"testing"

	"github.com/ababup1192/flix_game_engine/go/internal/fgehome"
	"github.com/ababup1192/flix_game_engine/go/internal/fgeinstall"
	"github.com/ababup1192/flix_game_engine/go/internal/scaffold"
)

func TestPackageNameReplacesHyphens(t *testing.T) {
	got, err := PackageName("tide-pool", "")
	if err != nil || got != "tide_pool" {
		t.Fatalf("got %q %v", got, err)
	}
}

func TestPackageNamePrefersTheNameFlag(t *testing.T) {
	got, err := PackageName("Tide-Pool", "tide")
	if err != nil || got != "tide" {
		t.Fatalf("got %q %v", got, err)
	}
}

func TestPackageNameRefusesAnUppercaseFolderAndSuggestsANameFlag(t *testing.T) {
	_, err := PackageName("Tide-Pool", "")
	if err == nil || !strings.Contains(err.Error(), "--name tide_pool") {
		t.Fatalf("--name の例が無い: %v", err)
	}
}

func TestPackageNameRefusesALeadingDigit(t *testing.T) {
	if _, err := PackageName("2048", ""); err == nil {
		t.Fatal("数字はじまりを受けた")
	}
}

func TestParseArgsReadsFlagsAfterTheFolder(t *testing.T) {
	o, err := parseArgs([]string{"tidepool", "--template", "game-starter-3d", "--title", "潮"}, &strings.Builder{})
	if err != nil || o.folder != "tidepool" || o.template != "game-starter-3d" || o.title != "潮" {
		t.Fatalf("o=%+v err=%v", o, err)
	}
}

func TestParseArgsReadsTopics(t *testing.T) {
	o, err := parseArgs([]string{"voxel", "--topics", "3d,web"}, &strings.Builder{})
	if err != nil || o.topics != "3d,web" {
		t.Fatalf("o=%+v err=%v", o, err)
	}
}

func TestInstallHintNamesXcodeOnMacOS(t *testing.T) {
	if !strings.Contains(installHint("darwin", []string{"make"}), "xcode-select --install") {
		t.Fatal("macOS の入れ方が無い")
	}
}

func makeEngine(t *testing.T) string {
	t.Helper()
	dir := t.TempDir()
	for name, readme := range map[string]string{
		"game-starter":    "# __TITLE__\n\nスターター。\n",
		"game-starter-3d": "# 立体の見本\n\n3D のスターター。\n",
	} {
		td := filepath.Join(dir, "templates", name)
		if err := os.MkdirAll(td, 0o755); err != nil {
			t.Fatal(err)
		}
		os.WriteFile(filepath.Join(td, "README.md"), []byte(readme), 0o644)
	}
	os.WriteFile(filepath.Join(dir, "templates", "game-starter-3d", "project.json"), []byte(`{"title": "立体の見本"}`), 0o644)
	os.WriteFile(filepath.Join(dir, "templates", "game-starter", "project.json"), []byte(`{"title": "__TITLE__"}`), 0o644)
	return dir
}

func TestListTemplatesReadsTitleAndSummary(t *testing.T) {
	list, err := ListTemplates(makeEngine(t))
	if err != nil || len(list) != 2 {
		t.Fatalf("list=%v err=%v", list, err)
	}
	want := Template{Name: "game-starter-3d", Title: "立体の見本", Summary: "3D のスターター。"}
	if list[1] != want {
		t.Fatalf("got %+v", list[1])
	}
}

func TestListTemplatesHidesAnUnreplacedTitle(t *testing.T) {
	list, _ := ListTemplates(makeEngine(t))
	if list[0].Name != "game-starter" || list[0].Title != "" {
		t.Fatalf("got %+v", list[0])
	}
}

type fakeRun struct {
	req       *scaffold.Request
	installed []string
}

func fakeDeps(t *testing.T, engine string, r *fakeRun) Deps {
	t.Helper()
	t.Setenv("FGE_HOME", t.TempDir())
	cwd := t.TempDir()
	return Deps{
		Install: func(v string) (fgeinstall.InstallResult, error) {
			r.installed = append(r.installed, v)
			return fgeinstall.InstallResult{Version: v, EngineDir: engine}, nil
		},
		Latest:    func() (string, error) { return "0.109.0", nil },
		Newest:    func() string { return "" },
		LookPath:  func(name string) (string, error) { return "/usr/bin/" + name, nil },
		NeedsMake: func() bool { return true },
		Create: func(req scaffold.Request) error {
			r.req = &req
			return nil
		},
		Getwd:    func() (string, error) { return cwd, nil },
		GOOS:     "linux",
		Progress: &strings.Builder{},
	}
}

func TestRunPassesTheRequestToScaffold(t *testing.T) {
	engine := makeEngine(t)
	r := &fakeRun{}
	d := fakeDeps(t, engine, r)
	cwd, _ := d.Getwd()

	var out, errOut strings.Builder
	if code := Run(&out, &errOut, []string{"tide-pool", "--template", "game-starter-3d", "--title", "潮"}, false, d); code != 0 {
		t.Fatalf("code=%d %s", code, errOut.String())
	}
	want := scaffold.Request{Engine: engine, Game: filepath.Join(cwd, "tide-pool"), Name: "tide_pool", Template: "game-starter-3d", Title: "潮", GOOS: "linux"}
	if r.req == nil || *r.req != want {
		t.Fatalf("got %+v", r.req)
	}
}

func TestWindowsNextStepsUseBinFge(t *testing.T) {
	r := &fakeRun{}
	d := fakeDeps(t, makeEngine(t), r)
	d.GOOS = "windows"

	var out, errOut strings.Builder
	if code := Run(&out, &errOut, []string{"tidepool"}, false, d); code != 0 {
		t.Fatalf("code=%d %s", code, errOut.String())
	}
	got := out.String()
	if !strings.Contains(got, "bin/fge run") || !strings.Contains(got, "bin/fge debug") || strings.Contains(got, "make ") {
		t.Errorf("案内:\n%s", got)
	}
}

func TestRunAddsTheGameToTheWorkspace(t *testing.T) {
	r := &fakeRun{}
	d := fakeDeps(t, makeEngine(t), r)
	cwd, _ := d.Getwd()

	var out, errOut strings.Builder
	if code := Run(&out, &errOut, []string{"tidepool"}, false, d); code != 0 {
		t.Fatalf("code=%d %s", code, errOut.String())
	}
	ws, err := fgehome.ReadWorkspace()
	if err != nil || len(ws.Games) != 1 || ws.Games[0] != (fgehome.Game{Name: "tidepool", Dir: filepath.Join(cwd, "tidepool")}) {
		t.Fatalf("ws=%+v err=%v", ws, err)
	}
}

func TestRunUsesTheLatestReleaseWhenNoEngineIsInstalled(t *testing.T) {
	r := &fakeRun{}
	d := fakeDeps(t, makeEngine(t), r)

	var out, errOut strings.Builder
	Run(&out, &errOut, []string{"tidepool"}, false, d)
	if len(r.installed) != 1 || r.installed[0] != "0.109.0" {
		t.Fatalf("got %v", r.installed)
	}
}

func TestRunUpgradesAnOlderInstalledDefault(t *testing.T) {
	r := &fakeRun{}
	d := fakeDeps(t, makeEngine(t), r)
	d.Newest = func() string { return "0.108.0" }

	var out, errOut strings.Builder
	Run(&out, &errOut, []string{"tidepool"}, false, d)
	if len(r.installed) != 1 || r.installed[0] != "0.109.0" {
		t.Fatalf("got %v", r.installed)
	}
}

func TestRunStopsBeforeDownloadingWhenMakeIsMissing(t *testing.T) {
	r := &fakeRun{}
	d := fakeDeps(t, makeEngine(t), r)
	d.LookPath = func(name string) (string, error) {
		if name == "make" {
			return "", errors.New("not found")
		}
		return "/usr/bin/" + name, nil
	}

	var out, errOut strings.Builder
	code := Run(&out, &errOut, []string{"tidepool"}, false, d)
	if code == 0 || len(r.installed) != 0 || !strings.Contains(errOut.String(), "make") {
		t.Fatalf("code=%d installed=%v err=%s", code, r.installed, errOut.String())
	}
}

func TestRunNeedsNeitherPerlNorMakeWhenFgeRunsTheChecks(t *testing.T) {
	r := &fakeRun{}
	d := fakeDeps(t, makeEngine(t), r)
	d.NeedsMake = func() bool { return false }
	d.LookPath = func(name string) (string, error) {
		if name == "git" {
			return "/usr/bin/git", nil
		}
		return "", errors.New("not found")
	}

	var out, errOut strings.Builder
	if code := Run(&out, &errOut, []string{"tidepool"}, false, d); code != 0 {
		t.Fatalf("code=%d err=%s", code, errOut.String())
	}
}

func TestRunRefusesAnExistingFolder(t *testing.T) {
	r := &fakeRun{}
	d := fakeDeps(t, makeEngine(t), r)
	cwd, _ := d.Getwd()
	os.MkdirAll(filepath.Join(cwd, "tidepool"), 0o755)

	var out, errOut strings.Builder
	if code := Run(&out, &errOut, []string{"tidepool"}, false, d); code == 0 || r.req != nil {
		t.Fatalf("既にあるフォルダへ作った: code=%d", code)
	}
}

func TestRunRefusesAnUnknownTemplate(t *testing.T) {
	r := &fakeRun{}
	d := fakeDeps(t, makeEngine(t), r)

	var out, errOut strings.Builder
	code := Run(&out, &errOut, []string{"tidepool", "--template", "shmup-starter"}, false, d)
	if code == 0 || r.req != nil || !strings.Contains(errOut.String(), "game-starter-3d") {
		t.Fatalf("code=%d err=%s", code, errOut.String())
	}
}

func TestRunRefusesAFolderNameWithASlash(t *testing.T) {
	r := &fakeRun{}
	d := fakeDeps(t, makeEngine(t), r)

	var out, errOut strings.Builder
	if code := Run(&out, &errOut, []string{"a/b"}, false, d); code == 0 {
		t.Fatal("/ 入りの名前を受けた")
	}
}

func TestRunRemovesTheHalfMadeFolderWhenMakeStops(t *testing.T) {
	r := &fakeRun{}
	d := fakeDeps(t, makeEngine(t), r)
	cwd, _ := d.Getwd()
	dir := filepath.Join(cwd, "tidepool")
	d.Create = func(scaffold.Request) error {
		os.MkdirAll(filepath.Join(dir, "assets"), 0o755)
		return errors.New("exit status 2")
	}

	var out, errOut strings.Builder
	Run(&out, &errOut, []string{"tidepool"}, false, d)
	if _, err := os.Lstat(dir); !os.IsNotExist(err) {
		t.Fatalf("作りかけが残った: %v", err)
	}
}

func TestRunSaysItRemovedTheHalfMadeFolder(t *testing.T) {
	r := &fakeRun{}
	d := fakeDeps(t, makeEngine(t), r)
	cwd, _ := d.Getwd()
	d.Create = func(scaffold.Request) error {
		os.MkdirAll(filepath.Join(cwd, "tidepool"), 0o755)
		return errors.New("exit status 2")
	}

	var out, errOut strings.Builder
	Run(&out, &errOut, []string{"tidepool"}, false, d)
	if got := d.Progress.(*strings.Builder).String(); !strings.Contains(got, "作りかけの "+filepath.Join(cwd, "tidepool")+" を消しました") {
		t.Fatalf("消したと出ていない: %s", got)
	}
}

func TestRunKeepsAFolderThatWasThereBefore(t *testing.T) {
	r := &fakeRun{}
	d := fakeDeps(t, makeEngine(t), r)
	cwd, _ := d.Getwd()
	keep := filepath.Join(cwd, "tidepool", "mine.txt")
	os.MkdirAll(filepath.Dir(keep), 0o755)
	os.WriteFile(keep, []byte("x"), 0o644)
	d.Create = func(scaffold.Request) error { return errors.New("exit status 2") }

	var out, errOut strings.Builder
	Run(&out, &errOut, []string{"tidepool"}, false, d)
	if _, err := os.Stat(keep); err != nil {
		t.Fatalf("前からあったフォルダを消した: %v", err)
	}
}

func TestRunKeepsTheGameWhenMakeSucceeds(t *testing.T) {
	r := &fakeRun{}
	d := fakeDeps(t, makeEngine(t), r)
	cwd, _ := d.Getwd()
	dir := filepath.Join(cwd, "tidepool")
	d.Create = func(scaffold.Request) error { return os.MkdirAll(dir, 0o755) }

	var out, errOut strings.Builder
	Run(&out, &errOut, []string{"tidepool"}, false, d)
	if _, err := os.Stat(dir); err != nil {
		t.Fatalf("できたゲームを消した: %v", err)
	}
}

func TestRunTellsNewGameNotToPrintThePackNote(t *testing.T) {
	r := &fakeRun{}
	d := fakeDeps(t, makeEngine(t), r)

	var out, errOut strings.Builder
	Run(&out, &errOut, []string{"tidepool"}, false, d)
	if r.req == nil || r.req.PackNote {
		t.Fatalf("got %+v", r.req)
	}
}

func TestRunTellsNewGameNotToPrintItsNextSteps(t *testing.T) {
	r := &fakeRun{}
	d := fakeDeps(t, makeEngine(t), r)

	var out, errOut strings.Builder
	Run(&out, &errOut, []string{"tidepool"}, false, d)
	if r.req == nil || r.req.NextSteps {
		t.Fatalf("got %+v", r.req)
	}
}

func TestPickEngineExplicitAndOffline(t *testing.T) {
	d := Deps{Newest: func() string { return "0.138.0" }, Latest: func() (string, error) { return "0.137.0", nil }}
	if v, err := pickEngine("", d); err != nil || v != "0.138.0" {
		t.Fatalf("downgrade: %q %v", v, err)
	}
	d.Latest = func() (string, error) { return "", errors.New("offline") }
	if v, err := pickEngine("", d); err != nil || v != "0.138.0" {
		t.Fatalf("offline: %q %v", v, err)
	}
	if v, err := pickEngine("0.130.0", Deps{}); err != nil || v != "0.130.0" {
		t.Fatalf("pin: %q %v", v, err)
	}
}
