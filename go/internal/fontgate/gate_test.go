package fontgate

import (
	"crypto/sha256"
	"encoding/hex"
	"fmt"
	"os"
	"path/filepath"
	"strings"
	"testing"

	"github.com/ababup1192/flix_game_engine/go/internal/fontcatalog"
)

func put(t *testing.T, game, rel, body string) {
	t.Helper()
	p := filepath.Join(game, rel)
	if err := os.MkdirAll(filepath.Dir(p), 0o755); err != nil {
		t.Fatal(err)
	}
	if err := os.WriteFile(p, []byte(body), 0o644); err != nil {
		t.Fatal(err)
	}
}

func sum(s string) string {
	h := sha256.Sum256([]byte(s))
	return hex.EncodeToString(h[:])
}

func row(name string, extra string) string {
	return fmt.Sprintf(`{"name": %q, "path": "assets/a.ttf", "license": "assets/OFL.txt", "licenseSha256": %q, "source": "s", "sha256": %q, "reason": "r"%s}`,
		name, sum("lic"), sum("ttf"), extra)
}

func game(t *testing.T, selection string, rows ...string) string {
	t.Helper()
	dir := t.TempDir()
	put(t, dir, "assets/a.ttf", "ttf")
	put(t, dir, "assets/OFL.txt", "lic")
	put(t, dir, "src/Theme.flix", `UiTheme.custom("default", 23.0, palette)`)
	field := ""
	if selection != "" {
		field = fmt.Sprintf(`"fontSelection": %q, `, selection)
	}
	put(t, dir, "project.json", "{"+field+`"fonts": [`+strings.Join(rows, ",")+"]}")
	return dir
}

const tempRow = `{"name": "default", "path": "assets/a.ttf", "fontSize": 10.0}`

func expect(t *testing.T, dir string, state State, work, ship bool) {
	t.Helper()
	r := Check(dir)
	if r.State != state || r.Blocks(false) != work || r.Blocks(true) != ship {
		t.Errorf("state=%q work=%v ship=%v（%s）", r.State, r.Blocks(false), r.Blocks(true), r.Message(true))
	}
}

func TestRequiredUnselectedBlocksWorkAndShip(t *testing.T) {
	expect(t, game(t, "required", tempRow), Unselected, true, true)
}

func TestOneUnselectedRowIsEnoughToBlock(t *testing.T) {
	expect(t, game(t, "required", row("default", ""), `{"name": "strong", "path": "assets/a.ttf"}`), Unselected, true, true)
}

func TestProvisionalBlocksOnlyShip(t *testing.T) {
	expect(t, game(t, "required", row("default", `, "provisional": true`)), Provisional, false, true)
}

func TestSelectedPasses(t *testing.T) {
	expect(t, game(t, "required", row("default", ""), row("strong", "")), Selected, false, false)
}

func TestNoFieldNeverBlocks(t *testing.T) {
	expect(t, game(t, "", tempRow), NotRequired, false, false)
}

func TestProvisionalRowBlocksShipWithoutField(t *testing.T) {
	expect(t, game(t, "", row("default", `, "provisional": true`)), Provisional, false, true)
}

func TestNoProjectJSONNeverBlocks(t *testing.T) {
	expect(t, t.TempDir(), NotRequired, false, false)
}

func TestBrokenProjectJSONNeverBlocks(t *testing.T) {
	dir := t.TempDir()
	put(t, dir, "project.json", "{")
	expect(t, dir, NotRequired, false, false)
}

func TestChangedFontFileCountsAsUnselected(t *testing.T) {
	dir := game(t, "required", row("default", ""))
	put(t, dir, "assets/a.ttf", "other")
	expect(t, dir, Unselected, true, true)
}

func TestMissingLicenseCountsAsUnselected(t *testing.T) {
	dir := game(t, "required", row("default", ""))
	os.Remove(filepath.Join(dir, "assets/OFL.txt"))
	expect(t, dir, Unselected, true, true)
}

func TestPathOutsideGameCountsAsUnselected(t *testing.T) {
	outside := filepath.Join(t.TempDir(), "a.ttf")
	os.WriteFile(outside, []byte("ttf"), 0o644)
	dir := game(t, "required", strings.Replace(row("default", ""), `"assets/a.ttf"`, fmt.Sprintf("%q", outside), 1))
	expect(t, dir, Unselected, true, true)
}

func notices(t *testing.T, dir string) string {
	t.Helper()
	return strings.Join(Check(dir).Notices, "\n")
}

func TestBundledDefaultWithoutReasonIsOnlyNoticed(t *testing.T) {
	c := fontcatalog.Load()
	e, _ := c.Find("pixelmplus10")
	body, err := os.ReadFile(filepath.Join("..", "..", "..", filepath.FromSlash(e.Files[0].Path)))
	if err != nil {
		t.Fatal(err)
	}
	dir := game(t, "", tempRow)
	put(t, dir, "assets/a.ttf", string(body))
	if !strings.Contains(notices(t, dir), "PixelMplus10") {
		t.Errorf("知らせが無い: %q", notices(t, dir))
	}
}

func TestPixelRowWithoutCustomPixelIsNoticed(t *testing.T) {
	dir := game(t, "required", row("default", `, "antialias": false`))
	if !strings.Contains(notices(t, dir), "customPixel") {
		t.Errorf("知らせが無い: %q", notices(t, dir))
	}
}

func TestCustomPixelWithSmoothFontsIsNoticed(t *testing.T) {
	dir := game(t, "required", row("default", ""))
	put(t, dir, "src/Theme.flix", `UiTheme.customPixel("default", 10.0, palette)`)
	if !strings.Contains(notices(t, dir), "customPixel") {
		t.Errorf("知らせが無い: %q", notices(t, dir))
	}
}

func TestScaledToDifferingFromDesignHeightIsNoticed(t *testing.T) {
	dir := game(t, "required", row("default", ""))
	put(t, dir, "src/Theme.flix", "// fge font:\nUiTheme.custom(\"default\", 23.0, palette) |> UiTheme.scaledTo(720.0)\n")
	body, _ := os.ReadFile(filepath.Join(dir, "project.json"))
	put(t, dir, "project.json", `{"designHeight": 1080,`+string(body[1:]))
	if !strings.Contains(notices(t, dir), "1080") {
		t.Errorf("知らせが無い: %q", notices(t, dir))
	}
}

func TestMissingLicenseBlocksShipEvenWithoutTheField(t *testing.T) {
	dir := game(t, "", row("default", ""))
	os.Remove(filepath.Join(dir, "assets/OFL.txt"))
	expect(t, dir, NotRequired, false, true)
}

func TestLicensesListsEachDeclaredFileOnce(t *testing.T) {
	got := Licenses(game(t, "", row("default", ""), row("strong", ""), tempRow))
	if len(got) != 1 || got[0] != "assets/OFL.txt" {
		t.Errorf("%v", got)
	}
}

func TestLicenseNamedWithoutHashDoesNotStopRelease(t *testing.T) {
	expect(t, game(t, "", `{"name": "default", "path": "assets/a.ttf", "license": "OFL"}`), NotRequired, false, false)
}

func TestProvisionalRowNeedsNoLicenseText(t *testing.T) {
	one := fmt.Sprintf(`{"name": "default", "path": "assets/a.ttf", "source": "s", "sha256": %q, "reason": "r", "provisional": true}`, sum("ttf"))
	expect(t, game(t, "required", one), Provisional, false, true)
}
