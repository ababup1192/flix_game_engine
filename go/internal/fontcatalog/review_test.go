package fontcatalog

import (
	"encoding/binary"
	"fmt"
	"os"
	"path/filepath"
	"slices"
	"strings"
	"testing"
)

const rows4 = `{
  "designHeight": 300,
  "fonts": [
    {"name": "default", "path": "assets/P.ttf"},
    {"name": "strong", "path": "assets/P.ttf"},
    {"name": "display", "path": "assets/D.ttf", "reason": "前に選んだ"},
    {"name": "numeric", "path": "assets/P.ttf", "reason": "仮に決めた", "provisional": true}
  ]
}
`

func TestOmittedRoleKeepsAChosenRow(t *testing.T) {
	r := newRig(t)
	put(t, r.env.Game, "project.json", rows4)
	if _, err := r.env.Add(r.plan(t, "Body=klee"), AddOptions{Reason: "x", Download: true}); err != nil {
		t.Fatal(err)
	}
	got := []any{rowOf(t, r.env.Game, "display")["path"], rowOf(t, r.env.Game, "strong")["reason"], rowOf(t, r.env.Game, "numeric")["reason"]}
	if fmt.Sprint(got) != "[assets/D.ttf x x]" {
		t.Errorf("%v", got)
	}
}

func TestPlanListsOnlyRowsToWrite(t *testing.T) {
	r := newRig(t)
	put(t, r.env.Game, "project.json", `{"designHeight": 300, "fonts": [{"name": "default"}, {"name": "strong", "reason": "選んだ"}]}`)
	p := r.plan(t, "Body=klee")
	items, err := r.env.Items(p)
	if err != nil || !slices.Equal(p.Writes, []string{"Body"}) || len(items) != 1 {
		t.Errorf("writes=%v items=%d err=%v", p.Writes, len(items), err)
	}
}

func TestEditsMadeWhileDownloadingSurvive(t *testing.T) {
	r := newRig(t)
	p := r.plan(t, "Body=klee")
	r.src.onAsk = func() {
		put(t, r.env.Game, "project.json", `{"title": "直した", "designHeight": 600, "fonts": [{"name": "default"}]}`)
		put(t, r.env.Game, "src/Theme.flix", themeFile(`UiTheme.customPixel("default", 10.0, palette)`)+"// 足した行\n")
	}
	if _, err := r.env.Add(p, AddOptions{Reason: "x", Download: true}); err != nil {
		t.Fatal(err)
	}
	project, theme := read(t, r.env.Game, "project.json"), read(t, r.env.Game, "src/Theme.flix")
	if !strings.Contains(project, "直した") || !strings.Contains(theme, "// 足した行") || !strings.Contains(theme, "scaledTo(600.0)") {
		t.Errorf("project=%s\ntheme=%s", project, theme)
	}
}

func TestFailureOfTheSecondRenameRestoresTheFirst(t *testing.T) {
	r := newRig(t)
	p := r.plan(t, "Body=klee")
	project, theme := read(t, r.env.Game, "project.json"), read(t, r.env.Game, "src/Theme.flix")
	calls := 0
	r.env.Rename = func(from, to string) error {
		if calls++; calls == 2 {
			return fmt.Errorf("落ちた")
		}
		return os.Rename(from, to)
	}
	_, err := r.env.Add(p, AddOptions{Reason: "x", Download: true})
	left, _ := filepath.Glob(filepath.Join(r.env.Game, "*.tmp*"))
	if err == nil || read(t, r.env.Game, "project.json") != project || read(t, r.env.Game, "src/Theme.flix") != theme || len(left) != 0 {
		t.Errorf("err=%v left=%v project=%s", err, left, read(t, r.env.Game, "project.json"))
	}
}

func TestEditedPlanFileIsRefused(t *testing.T) {
	r := newRig(t)
	p := r.plan(t, "Body=klee")
	r.env.SavePlan(p)
	path := "build/font-plan/" + p.ID + ".json"
	put(t, r.env.Game, path, strings.ReplaceAll(read(t, r.env.Game, path), "SemiBold", "Regular"))
	if _, err := r.env.LoadPlan(p.ID); err == nil {
		t.Error("中身を書き替えた plan を通した")
	}
}

func TestPlanReportsWhatAddCannotWrite(t *testing.T) {
	for name, files := range map[string][2]string{
		"Theme なし":        {`{"designHeight": 300, "fonts": [{"name": "default"}]}`, ""},
		"designHeight なし": {`{"fonts": [{"name": "default"}]}`, themeFile(`UiTheme.customPixel("default", 10.0, palette)`)},
		"fonts なし":        {`{"designHeight": 300}`, themeFile(`UiTheme.customPixel("default", 10.0, palette)`)},
	} {
		r := newRig(t)
		put(t, r.env.Game, "project.json", files[0])
		put(t, r.env.Game, "src/Theme.flix", files[1])
		if _, err := r.env.MakePlan([]string{"Body=klee"}); err == nil || !strings.Contains(err.Error(), "次") {
			t.Errorf("%s: %v", name, err)
		}
	}
}

func TestFontWithoutLicenseTextGoesInAsProvisional(t *testing.T) {
	r := newRig(t)
	body := []byte("bundled")
	put(t, r.env.Engine, "templates/P.ttf", string(body))
	r.env.Catalog.Fonts = append(r.env.Catalog.Fonts, Entry{ID: "nolicense", Name: "N", License: "M+", PixelSize: 10, Bundled: true, Files: []File{fileOf("templates/P.ttf", "Regular", body)}})
	rep, err := r.env.Add(r.plan(t, "Body=nolicense"), AddOptions{Reason: "ドット絵"})
	row := rowOf(t, r.env.Game, "default")
	if err != nil || row["license"] != nil || row["provisional"] != true || !strings.Contains(strings.Join(rep.Warnings, " "), "配布") {
		t.Errorf("err=%v row=%v warnings=%v", err, row, rep.Warnings)
	}
}

// smallFont は字 A だけを持つ cmap（format 12）の書体。
func smallFont() string {
	b := make([]byte, 28+12+28)
	be := binary.BigEndian
	be.PutUint16(b[4:], 1)
	copy(b[12:], "cmap")
	be.PutUint32(b[20:], 28)
	be.PutUint16(b[30:], 1)
	be.PutUint32(b[36:], 12)
	sub := b[40:]
	be.PutUint16(sub, 12)
	be.PutUint32(sub[12:], 1)
	be.PutUint32(sub[16:], 'A')
	be.PutUint32(sub[20:], 'A')
	return string(b)
}

func TestOwnFileWithoutReadableCmapIsRefused(t *testing.T) {
	r := newRig(t)
	own := t.TempDir()
	put(t, own, "My.ttf", "not a font")
	put(t, own, "LICENSE.txt", "lic")
	before := snapshot(r.env.Game)
	_, err := r.env.AddFile(filepath.Join(own, "My.ttf"), filepath.Join(own, "LICENSE.txt"), "Display", 0, AddOptions{Reason: "x"})
	if err == nil || snapshot(r.env.Game) != before {
		t.Errorf("err=%v", err)
	}
}

func TestReplacedFontLeftBehindIsNoticed(t *testing.T) {
	r := newRig(t)
	r.env.Add(r.plan(t, "Body=dot"), AddOptions{Reason: "x", Download: true})
	rep, err := r.env.Add(r.plan(t, "Body=klee"), AddOptions{Reason: "y", Download: true})
	if err != nil || !strings.Contains(strings.Join(rep.Warnings, " "), "assets/fonts/dot") {
		t.Errorf("err=%v %v", err, rep.Warnings)
	}
}

func TestMissingPunctuationIsReported(t *testing.T) {
	got := strings.Join(glyphReport(t.TempDir(), t.TempDir(), "a.ttf", []byte(smallFont())), " ")
	for _, r := range "―—…〜" {
		if !strings.ContainsRune(got, r) {
			t.Errorf("%c が出ていない: %s", r, got)
		}
	}
}

func TestOnlyTheRawHostIsAllowed(t *testing.T) {
	if len(allowedHosts) != 1 || !allowedHosts["raw.githubusercontent.com"] {
		t.Errorf("%v", allowedHosts)
	}
}
