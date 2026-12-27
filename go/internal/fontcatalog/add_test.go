package fontcatalog

import (
	"bytes"
	"crypto/sha1"
	"crypto/sha256"
	"encoding/hex"
	"encoding/json"
	"fmt"
	"io"
	"io/fs"
	"net/http"
	"os"
	"path/filepath"
	"strings"
	"testing"
)

type fakeSource struct {
	files    map[string][]byte
	redirect map[string]string
	asked    []string
	onAsk    func()
}

func (s *fakeSource) RoundTrip(r *http.Request) (*http.Response, error) {
	s.asked = append(s.asked, r.URL.String())
	if s.onAsk != nil {
		s.onAsk()
		s.onAsk = nil
	}
	if to, ok := s.redirect[r.URL.String()]; ok {
		return &http.Response{StatusCode: 302, Header: http.Header{"Location": {to}}, Body: io.NopCloser(strings.NewReader("")), Request: r}, nil
	}
	b, ok := s.files[r.URL.String()]
	if !ok {
		return &http.Response{StatusCode: 404, Body: io.NopCloser(strings.NewReader("")), Request: r}, nil
	}
	return &http.Response{StatusCode: 200, Body: io.NopCloser(bytes.NewReader(b)), Request: r}, nil
}

func fileOf(path, weight string, body []byte) File {
	g := sha1.New()
	fmt.Fprintf(g, "blob %d\x00", len(body))
	g.Write(body)
	s := sha256.Sum256(body)
	return File{Weight: weight, Path: path, Bytes: int64(len(body)), GitSHA1: hex.EncodeToString(g.Sum(nil)), SHA256: hex.EncodeToString(s[:])}
}

type rig struct {
	env Env
	src *fakeSource
	url string
}

func newRig(t *testing.T) rig {
	t.Helper()
	body, bold, lic := []byte("regular-font"), []byte("semibold-font"), []byte("OFL text")
	c := Catalog{Commit: "abc123", Fonts: []Entry{{
		ID: "klee", Name: "Klee One", License: "OFL-1.1",
		Files:       []File{fileOf("ofl/klee/K-Regular.ttf", "Regular", body), fileOf("ofl/klee/K-SemiBold.ttf", "SemiBold", bold)},
		LicenseFile: fileOf("ofl/klee/OFL.txt", "", lic),
	}, {
		ID: "dot", Name: "Dot", License: "OFL-1.1", PixelSize: 16,
		Files:       []File{fileOf("ofl/dot/D-Regular.ttf", "Regular", body)},
		LicenseFile: fileOf("ofl/dot/OFL.txt", "", lic),
	}}}
	src := &fakeSource{files: map[string][]byte{}, redirect: map[string]string{}}
	for _, e := range c.Fonts {
		src.files[c.URL(e.LicenseFile)] = lic
		for _, f := range e.Files {
			src.files[c.URL(f)] = map[string][]byte{"Regular": body, "SemiBold": bold}[f.Weight]
		}
	}
	game := t.TempDir()
	put(t, game, "project.json", "{\n  \"// note\": \"n\",\n  \"designHeight\": 300,\n  \"fonts\": [\n    {\"name\": \"default\", \"path\": \"assets/P.ttf\", \"fontSize\": 10.0}\n  ],\n  \"sounds\": []\n}\n")
	put(t, game, "src/Theme.flix", themeFile("UiTheme.customPixel(\"default\", 10.0, palette)"))
	env := Env{Catalog: c, Engine: t.TempDir(), Home: t.TempDir(), Game: game, Transport: src}
	return rig{env: env, src: src, url: c.URL(c.Fonts[0].Files[0])}
}

func themeFile(line string) string {
	return "mod Theme {\n    // fge font: 下の 1 行は fge font add が書き替える\n        " + line + "\n}\n"
}

func put(t *testing.T, root, rel, text string) {
	t.Helper()
	p := filepath.Join(root, filepath.FromSlash(rel))
	os.MkdirAll(filepath.Dir(p), 0o755)
	if err := os.WriteFile(p, []byte(text), 0o644); err != nil {
		t.Fatal(err)
	}
}

func read(t *testing.T, root, rel string) string {
	t.Helper()
	b, _ := os.ReadFile(filepath.Join(root, filepath.FromSlash(rel)))
	return string(b)
}

func snapshot(root string) string {
	var sb strings.Builder
	filepath.WalkDir(root, func(p string, d fs.DirEntry, err error) error {
		if err == nil && !d.IsDir() {
			b, _ := os.ReadFile(p)
			fmt.Fprintf(&sb, "%s %x\n", p, sha256.Sum256(b))
		}
		return nil
	})
	return sb.String()
}

func (r rig) plan(t *testing.T, specs ...string) Plan {
	t.Helper()
	p, err := r.env.MakePlan(specs)
	if err != nil {
		t.Fatal(err)
	}
	return p
}

func TestPlanFillsOmittedRoles(t *testing.T) {
	p := newRig(t).plan(t, "Body=klee:Regular")
	got := fmt.Sprintf("%s %s %s", p.Roles["Strong"].Weight, p.Roles["Display"].Weight, p.Roles["Numeric"].Weight)
	if got != "SemiBold SemiBold Regular" {
		t.Errorf("got %s", got)
	}
}

func TestPlanDoesNotDownload(t *testing.T) {
	r := newRig(t)
	r.plan(t, "Body=klee")
	if len(r.src.asked) != 0 {
		t.Errorf("取りに行った: %v", r.src.asked)
	}
}

func TestPlanRefusesUnknownFont(t *testing.T) {
	if _, err := newRig(t).env.MakePlan([]string{"Body=nope"}); err == nil {
		t.Error("通った")
	}
}

func TestAddRefusesUnknownPlanID(t *testing.T) {
	if _, err := newRig(t).env.LoadPlan("0000000000"); err == nil {
		t.Error("通った")
	}
}

func TestAddWritesVerifiedRow(t *testing.T) {
	r := newRig(t)
	if _, err := r.env.Add(r.plan(t, "Body=klee"), AddOptions{Reason: "物語", Download: true}); err != nil {
		t.Fatal(err)
	}
	row := rowOf(t, r.env.Game, "default")
	f := r.env.Catalog.Fonts[0]
	want := []any{"assets/fonts/klee/K-Regular.ttf", "assets/fonts/klee/OFL.txt", f.Files[0].SHA256, f.LicenseFile.SHA256, "物語", r.url, 48.0, true}
	got := []any{row["path"], row["license"], row["sha256"], row["licenseSha256"], row["reason"], row["source"], row["fontSize"], row["antialias"]}
	if fmt.Sprint(got) != fmt.Sprint(want) {
		t.Errorf("got %v want %v", got, want)
	}
}

func TestAddRewritesThemeLineForSmoothFont(t *testing.T) {
	r := newRig(t)
	rep, err := r.env.Add(r.plan(t, "Body=klee"), AddOptions{Reason: "x", Download: true})
	if err != nil {
		t.Fatal(err)
	}
	want := "UiTheme.custom(\"default\", 23.0, palette) |> UiTheme.scaledTo(300.0)"
	if read(t, r.env.Game, "src/Theme.flix") != themeFile(want) || rep.ThemeLine != want {
		t.Errorf("theme = %q line = %q", read(t, r.env.Game, "src/Theme.flix"), rep.ThemeLine)
	}
}

func TestAddWritesPixelThemeLine(t *testing.T) {
	r := newRig(t)
	rep, err := r.env.Add(r.plan(t, "Body=dot"), AddOptions{Reason: "x", Download: true})
	if err != nil || rep.ThemeLine != "UiTheme.customPixel(\"default\", 16.0, palette)" {
		t.Errorf("line = %q err = %v", rep.ThemeLine, err)
	}
}

func TestAddKeepsOtherProjectJSON(t *testing.T) {
	r := newRig(t)
	r.env.Add(r.plan(t, "Body=klee"), AddOptions{Reason: "x", Download: true})
	got := read(t, r.env.Game, "project.json")
	if !strings.HasPrefix(got, "{\n  \"// note\": \"n\",\n  \"designHeight\": 300,\n  \"fonts\": [") || !strings.HasSuffix(got, "],\n  \"sounds\": []\n}\n") {
		t.Errorf("他の欄が変わった:\n%s", got)
	}
}

func TestAddTouchesNothingWhenThemeCannotBeRewritten(t *testing.T) {
	marker := "// fge font: x\n"
	for name, theme := range map[string]string{
		"目印なし":    "UiTheme.customPixel(\"default\", 10.0, palette)\n",
		"手で直した行":  marker + "UiTheme.customPixel(\"body\", 10.0, palette)\n",
		"目印 2 つ":  marker + "UiTheme.customPixel(\"default\", 10.0, palette)\n" + marker,
		"後ろに足した行": marker + "UiTheme.customPixel(\"default\", 10.0, palette) |> f\n",
	} {
		r := newRig(t)
		p := r.plan(t, "Body=klee")
		put(t, r.env.Game, "src/Theme.flix", theme)
		before := snapshot(r.env.Game)
		_, err := r.env.Add(p, AddOptions{Reason: "x", Download: true})
		if err == nil || !strings.Contains(err.Error(), "scaledTo(300.0)") || snapshot(r.env.Game) != before {
			t.Errorf("%s: err=%v changed=%v", name, err, snapshot(r.env.Game) != before)
		}
	}
}

func TestBadDownloadLeavesNothing(t *testing.T) {
	for name, breakIt := range map[string]func(r rig){
		"決めた外のホストへの転送": func(r rig) {
			r.src.redirect[r.url] = "https://evil.example/x"
			r.src.files["https://evil.example/x"] = []byte("regular-font")
		},
		"http への転送": func(r rig) {
			r.src.redirect[r.url] = "http://raw.githubusercontent.com/x"
			r.src.files["http://raw.githubusercontent.com/x"] = []byte("regular-font")
		},
		"大きすぎる": func(r rig) { r.src.files[r.url] = []byte("regular-font-and-more") },
		"中身が違う": func(r rig) { r.src.files[r.url] = []byte("regular-fonT") },
	} {
		r := newRig(t)
		breakIt(r)
		p := r.plan(t, "Body=klee:Regular", "Strong=klee:Regular")
		before := snapshot(r.env.Game)
		if _, err := r.env.Add(p, AddOptions{Reason: "x", Download: true}); err == nil {
			t.Errorf("%s: 通った", name)
		}
		if snapshot(r.env.Game) != before || strings.Contains(snapshot(r.env.Home), ".ttf") || strings.Contains(snapshot(r.env.Home), "tmp") {
			t.Errorf("%s: 残った:\n%s", name, snapshot(r.env.Home))
		}
	}
}

func TestAddByNameNeverDownloads(t *testing.T) {
	r := newRig(t)
	_, err := r.env.Add(r.plan(t, "Body=klee"), AddOptions{Reason: "x"})
	if err == nil || len(r.src.asked) != 0 {
		t.Errorf("err=%v asked=%v", err, r.src.asked)
	}
}

func TestProvisionalIsMarkedAndCleared(t *testing.T) {
	r := newRig(t)
	p := r.plan(t, "Body=klee")
	r.env.Add(p, AddOptions{Reason: "x", Download: true, Provisional: true})
	first := rowOf(t, r.env.Game, "default")["provisional"]
	r.env.Add(p, AddOptions{Reason: "x"})
	if first != true || rowOf(t, r.env.Game, "default")["provisional"] != nil {
		t.Errorf("first=%v after=%v", first, rowOf(t, r.env.Game, "default")["provisional"])
	}
}

func TestAddBundledWorksOffline(t *testing.T) {
	r := newRig(t)
	body := []byte("bundled")
	put(t, r.env.Engine, "templates/game-starter/assets/P.ttf", string(body))
	f := fileOf("templates/game-starter/assets/P.ttf", "Regular", body)
	r.env.Catalog.Fonts = append(r.env.Catalog.Fonts, Entry{ID: "bundledfont", Name: "B", License: "M+", PixelSize: 10, Bundled: true, Files: []File{f}})
	if _, err := r.env.Add(r.plan(t, "Body=bundledfont"), AddOptions{Reason: "ドット絵"}); err != nil || len(r.src.asked) != 0 {
		t.Errorf("err=%v asked=%v", err, r.src.asked)
	}
}

func TestAddOwnFile(t *testing.T) {
	r := newRig(t)
	own := t.TempDir()
	put(t, own, "My.ttf", smallFont())
	put(t, own, "LICENSE.txt", "my license")
	_, err := r.env.AddFile(filepath.Join(own, "My.ttf"), filepath.Join(own, "LICENSE.txt"), "Display", 0, AddOptions{Reason: "自作"})
	if err != nil || rowOf(t, r.env.Game, "display")["path"] != "assets/fonts/my/My.ttf" {
		t.Errorf("err=%v row=%v", err, rowOf(t, r.env.Game, "display"))
	}
}

func rowOf(t *testing.T, game, name string) map[string]any {
	t.Helper()
	var p struct {
		Fonts []map[string]any `json:"fonts"`
	}
	if err := json.Unmarshal([]byte(read(t, game, "project.json")), &p); err != nil {
		t.Fatal(err)
	}
	for _, r := range p.Fonts {
		if r["name"] == name {
			return r
		}
	}
	return map[string]any{}
}
