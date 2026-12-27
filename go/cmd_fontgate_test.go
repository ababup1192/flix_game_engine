package main

import (
	"os"
	"path/filepath"
	"strings"
	"testing"
)

func provisionalGame(t *testing.T) string {
	t.Helper()
	dir := t.TempDir()
	body := `{"fonts": [{"name": "default", "path": "a.ttf", "provisional": true}]}`
	if err := os.WriteFile(filepath.Join(dir, "project.json"), []byte(body), 0o644); err != nil {
		t.Fatal(err)
	}
	return dir
}

func TestExportWebStopsForProvisionalFont(t *testing.T) {
	var out, errOut strings.Builder
	code := cmdExportWeb(&out, &errOut, []string{provisionalGame(t)}, false)
	if code != 1 || !strings.Contains(errOut.String(), "書体が仮") {
		t.Errorf("code=%d err=%q", code, errOut.String())
	}
}

func TestDistStopsForProvisionalFontEvenWithAJar(t *testing.T) {
	var out, errOut strings.Builder
	code := cmdDist(&out, &errOut, []string{"macos", "--dir", provisionalGame(t), "--jar", "x.jar"}, false)
	if code != 1 || !strings.Contains(errOut.String(), "書体が仮") {
		t.Errorf("code=%d err=%q", code, errOut.String())
	}
}

func TestWebExportCarriesTheFontLicense(t *testing.T) {
	game, out := t.TempDir(), t.TempDir()
	os.MkdirAll(filepath.Join(game, "assets/fonts/klee-one"), 0o755)
	os.WriteFile(filepath.Join(game, "assets/fonts/klee-one/OFL.txt"), []byte("lic"), 0o644)
	os.WriteFile(filepath.Join(game, "project.json"), []byte(`{"fonts": [{"name": "default", "license": "assets/fonts/klee-one/OFL.txt", "licenseSha256": "x"}]}`), 0o644)
	if err := copyFontLicenses(game, out); err != nil {
		t.Fatal(err)
	}
	if b, _ := os.ReadFile(filepath.Join(out, "licenses/klee-one-OFL.txt")); string(b) != "lic" {
		t.Errorf("%q", b)
	}
}

func TestDraftExportsAreNotStoppedByAProvisionalFont(t *testing.T) {
	game := provisionalGame(t)
	for _, o := range []exportWebOptions{{Game: game, Draft: true}, {Game: game, Telemetry: true}, {Game: game, LiveDemo: true}} {
		if msg := exportFontStop(o); msg != "" {
			t.Errorf("%+v: %s", o, msg)
		}
	}
}

func TestDraftReasonsSayTheFontIsProvisional(t *testing.T) {
	if got := fontDraftReasons(provisionalGame(t)); len(got) != 1 || !strings.Contains(got[0], "書体が仮") {
		t.Errorf("%v", got)
	}
}
