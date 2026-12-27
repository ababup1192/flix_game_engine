package fontcatalog

import (
	"os"
	"path/filepath"
	"strings"
	"testing"
)

const starterTheme = `mod MenuTheme {
        // fge font display: 下の 1 行は題名の書体と大きさ。fge font add が書き替える
        let display = { font = "default", size = 30.0 };
        // fge font: 下の 1 行は fge font add が書き替える
        UiTheme.customPixel("default", 10.0, palette)
}
`

func menuThemeRig(t *testing.T) rig {
	t.Helper()
	r := newRig(t)
	os.Remove(filepath.Join(r.env.Game, ThemePath))
	put(t, r.env.Game, "src/MenuTheme.flix", starterTheme)
	return r
}

func addedMenuTheme(t *testing.T, role string) string {
	t.Helper()
	r := menuThemeRig(t)
	if _, err := r.env.Add(r.plan(t, role+"=dot"), AddOptions{Reason: "x", Download: true}); err != nil {
		t.Fatal(err)
	}
	b, err := os.ReadFile(filepath.Join(r.env.Game, "src/MenuTheme.flix"))
	if err != nil {
		t.Fatal(err)
	}
	return string(b)
}

func TestAddWritesTheStarterMenuTheme(t *testing.T) {
	if got := addedMenuTheme(t, "Body"); !strings.Contains(got, `UiTheme.customPixel("default", 16.0, palette)`) {
		t.Error(got)
	}
}

// pixel の本文だけを替えても、題名が default のままなら整数倍の大きさにする。
func TestAddResizesTheTitleToTheNewPixelBody(t *testing.T) {
	if got := addedMenuTheme(t, "Body"); !strings.Contains(got, `let display = { font = "default", size = 32.0 };`) {
		t.Error(got)
	}
}

func TestAddPointsTheTitleAtTheDisplayFont(t *testing.T) {
	if got := addedMenuTheme(t, "Display"); !strings.Contains(got, `let display = { font = "display", size = 32.0 };`) {
		t.Error(got)
	}
}

func TestSmoothTitleIsATenthOfTheScreen(t *testing.T) {
	if got := DisplaySize(0, 720); got != 72 {
		t.Error(got)
	}
}

func TestThemeFlixWinsOverMenuTheme(t *testing.T) {
	r := menuThemeRig(t)
	put(t, r.env.Game, ThemePath, themeFile(`UiTheme.customPixel("default", 10.0, palette)`))
	if got := ThemeFile(r.env.Game); got != ThemePath {
		t.Error(got)
	}
}
