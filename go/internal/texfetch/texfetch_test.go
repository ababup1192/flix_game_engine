package texfetch

import (
	"archive/zip"
	"bytes"
	"fmt"
	"image"
	"image/color"
	"image/png"
	"net/http"
	"net/http/httptest"
	"os"
	"path/filepath"
	"strings"
	"testing"
	"time"

	"github.com/ababup1192/flix_game_engine/go/internal/teximport"
)

func pngBytes(w, h int, c color.NRGBA) []byte {
	img := image.NewNRGBA(image.Rect(0, 0, w, h))
	for i := 0; i < w*h; i++ {
		img.Pix[i*4], img.Pix[i*4+1], img.Pix[i*4+2], img.Pix[i*4+3] = c.R, c.G, c.B, c.A
	}
	var buf bytes.Buffer
	_ = png.Encode(&buf, img)
	return buf.Bytes()
}

func fixture(t *testing.T, name string) []byte {
	t.Helper()
	b, err := os.ReadFile(filepath.Join("testdata", name))
	if err != nil {
		t.Fatal(err)
	}
	return b
}

// fakeNet は API の答えの見本と、URL ごとの中身を返す。取りに行った URL を数える。
type fakeNet struct {
	bodies map[string][]byte
	hits   map[string]int
}

func (f *fakeNet) get(url string) ([]byte, error) {
	f.hits[url]++
	b, ok := f.bodies[url]
	if !ok {
		return nil, fmt.Errorf("見本に無い URL: %s", url)
	}
	return b, nil
}

func fixedNow() time.Time { return time.Date(2026, 12, 3, 0, 0, 0, 0, time.UTC) }

func polyHavenNet(t *testing.T) *fakeNet {
	files := fixture(t, "files_arm.json")
	n := &fakeNet{hits: map[string]int{}, bodies: map[string][]byte{
		"https://api.polyhaven.com/files/rock_boulder_dry": files,
		"https://api.polyhaven.com/info/rock_boulder_dry":  fixture(t, "info_rock.json"),
	}}
	// 画像の中身は、URL の md5 でなく見本の md5 と合う必要があるので、md5 の検査を通す物だけ用意する
	return n
}

func TestPolyHavenPlanKeepsOnlyPicturesAtTheChosenSize(t *testing.T) {
	n := polyHavenNet(t)
	r, err := polyHaven{}.Plan(n.get, "rock_boulder_dry", "1k")
	if err != nil {
		t.Fatal(err)
	}
	var names []string
	for _, f := range r.Files {
		names = append(names, f.Name)
	}
	got := strings.Join(names, ",")
	for _, want := range []string{"Diffuse.jpg", "Diffuse.png", "nor_gl.png", "nor_dx.png", "arm.png", "Rough.png", "AO.png"} {
		if !strings.Contains(got, want) {
			t.Errorf("%s が無い: %s", want, got)
		}
	}
	for _, bad := range []string{"gltf", "blend", "2k"} {
		if strings.Contains(got, bad) {
			t.Errorf("絵でない物・別の大きさが入った: %s", got)
		}
	}
	if r.Meta.License != "CC0 1.0" || r.Meta.Name != "Rock Boulder Dry" || r.Meta.Authors["Rico Cilliers"] != "Processing" {
		t.Errorf("出典: %+v", r.Meta)
	}
	if _, err := (polyHaven{}).Plan(n.get, "rock_boulder_dry", "8k"); err == nil || !strings.Contains(err.Error(), "ある大きさ") {
		t.Errorf("無い大きさは、ある大きさを言って止まる: %v", err)
	}
}

func TestPolyHavenPicksUnderUnusualKeysViaTheImportTable(t *testing.T) {
	// 鍵の揺れ（col_01・nor_dx だけ・小文字の rough・ao・Metal）が取り込みの表で当たる
	n := &fakeNet{hits: map[string]int{}, bodies: map[string][]byte{
		"https://api.polyhaven.com/info/x": []byte(`{"name":"X","authors":{}}`),
	}}
	r, err := planFromAPI(n.get, "x", "1k", fixture(t, "files_split.json"))
	if err != nil {
		t.Fatal(err)
	}
	names := make([]string, len(r.Files))
	for i, f := range r.Files {
		names[i] = f.Name
	}
	sel, err := teximport.Select(names)
	if err != nil {
		t.Fatal(err)
	}
	if !sel.FlipGreen || len(sel.Picks) != 5 {
		t.Errorf("dx の反転と 5 枚（色・法線・粗さ・AO・金属）: %+v", sel)
	}
}

func TestFetchPolyHavenWritesThreeImagesThenSkipsWhenUnchanged(t *testing.T) {
	n := polyHavenNet(t)
	// 見本の URL に、md5 を付けない自前の中身を差し込むため、API の答えの md5 を空にした版を使う
	files := strings.NewReplacer(`"md5": "`, `"md5x": "`).Replace(string(fixture(t, "files_arm.json")))
	n.bodies["https://api.polyhaven.com/files/rock_boulder_dry"] = []byte(files)
	n.bodies["https://dl.polyhaven.org/file/ph-assets/Textures/png/1k/rock_boulder_dry/rock_boulder_dry_diff_1k.png"] = pngBytes(2, 2, color.NRGBA{9, 8, 7, 255})
	n.bodies["https://dl.polyhaven.org/file/ph-assets/Textures/png/1k/rock_boulder_dry/rock_boulder_dry_nor_gl_1k.png"] = pngBytes(2, 2, color.NRGBA{128, 128, 255, 255})
	n.bodies["https://dl.polyhaven.org/file/ph-assets/Textures/png/1k/rock_boulder_dry/rock_boulder_dry_arm_1k.png"] = pngBytes(2, 2, color.NRGBA{250, 100, 0, 255})

	dir := t.TempDir()
	out, credits := filepath.Join(dir, "assets", "textures", "rock_boulder_dry"), filepath.Join(dir, "CREDITS.md")
	args := []string{"polyhaven:rock_boulder_dry", "--out", out, "--credits", credits}
	var stdout, stderr bytes.Buffer
	if code := Run(args, &stdout, &stderr, Deps{Get: n.get, Now: fixedNow}); code != 0 {
		t.Fatalf("code %d: %s", code, stderr.String())
	}
	for _, f := range []string{"albedo.png", "normal.png", "orm.png", "source.json"} {
		if _, err := os.Stat(filepath.Join(out, f)); err != nil {
			t.Errorf("%s が無い", f)
		}
	}
	if !strings.Contains(stdout.String(), "Scene3d.withMetallicRoughnessTexture") {
		t.Error("貼れる Flix を出す")
	}
	cb, _ := os.ReadFile(credits)
	if !strings.Contains(string(cb), "(polyhaven:rock_boulder_dry)") || !strings.Contains(string(cb), "CC0 1.0") || !strings.Contains(string(cb), "Dimitrios Savva (Photography)") {
		t.Errorf("CREDITS.md: %s", cb)
	}
	if n.hits["https://dl.polyhaven.org/file/ph-assets/Textures/png/1k/rock_boulder_dry/rock_boulder_dry_nor_dx_1k.png"] != 0 {
		t.Error("選ばれない nor_dx を落とした")
	}

	// 2 回目: 元のファイルが同じなら絵を取りに行かない
	before := n.hits["https://dl.polyhaven.org/file/ph-assets/Textures/png/1k/rock_boulder_dry/rock_boulder_dry_diff_1k.png"]
	stdout.Reset()
	if code := Run(args, &stdout, &stderr, Deps{Get: n.get, Now: fixedNow}); code != 0 {
		t.Fatalf("2 回目 code %d: %s", code, stderr.String())
	}
	if n.hits["https://dl.polyhaven.org/file/ph-assets/Textures/png/1k/rock_boulder_dry/rock_boulder_dry_diff_1k.png"] != before || !strings.Contains(stdout.String(), "取りに行かない") {
		t.Errorf("取り直した: %s", stdout.String())
	}
	// --force なら取り直す
	if code := Run(append(args, "--force"), &stdout, &stderr, Deps{Get: n.get, Now: fixedNow}); code != 0 || n.hits["https://dl.polyhaven.org/file/ph-assets/Textures/png/1k/rock_boulder_dry/rock_boulder_dry_diff_1k.png"] == before {
		t.Error("--force で取り直さない")
	}
}

func TestFetchRejectsBrokenDownloadByMD5(t *testing.T) {
	n := polyHavenNet(t)
	n.bodies["https://dl.polyhaven.org/file/ph-assets/Textures/png/1k/rock_boulder_dry/rock_boulder_dry_diff_1k.png"] = []byte("truncated")
	var stdout, stderr bytes.Buffer
	code := Run([]string{"polyhaven:rock_boulder_dry", "--out", t.TempDir(), "--credits", filepath.Join(t.TempDir(), "C.md")}, &stdout, &stderr, Deps{Get: n.get, Now: fixedNow})
	if code != 1 || !strings.Contains(stderr.String(), "md5") {
		t.Errorf("md5 の違いを止める: %d %s", code, stderr.String())
	}
}

func TestAmbientCGPlanPrefersPngZipAndFetchUnpacksIt(t *testing.T) {
	r, err := planAmbientCG("Rock030", "1k", fixture(t, "ambientcg_rock030.json"))
	if err != nil {
		t.Fatal(err)
	}
	if !strings.HasSuffix(r.Archive, "Rock030_1K-PNG.zip") || r.Meta.License != "CC0 1.0" || r.Meta.Name != "Rock 030" {
		t.Errorf("%+v", r)
	}
	if _, err := planAmbientCG("Rock030", "4k", fixture(t, "ambientcg_rock030.json")); err == nil {
		t.Error("無い大きさが通った")
	}

	var zbuf bytes.Buffer
	zw := zip.NewWriter(&zbuf)
	for name, b := range map[string][]byte{
		"Rock030_1K-PNG_Color.png":            pngBytes(1, 1, color.NRGBA{5, 5, 5, 255}),
		"Rock030_1K-PNG_NormalGL.png":         pngBytes(1, 1, color.NRGBA{128, 128, 255, 255}),
		"Rock030_1K-PNG_NormalDX.png":         pngBytes(1, 1, color.NRGBA{128, 128, 255, 255}),
		"Rock030_1K-PNG_Roughness.png":        pngBytes(1, 1, color.NRGBA{77, 77, 77, 255}),
		"Rock030_1K-PNG_AmbientOcclusion.png": pngBytes(1, 1, color.NRGBA{200, 200, 200, 255}),
		"Rock030_1K-PNG_Displacement.png":     pngBytes(1, 1, color.NRGBA{1, 1, 1, 255}),
	} {
		w, _ := zw.Create(name)
		_, _ = w.Write(b)
	}
	_ = zw.Close()
	n := &fakeNet{hits: map[string]int{}, bodies: map[string][]byte{
		"https://ambientcg.com/api/v2/full_json?id=Rock030&include=downloadData": fixture(t, "ambientcg_rock030.json"),
		"https://ambientcg.com/get?file=Rock030_1K-PNG.zip":                      zbuf.Bytes(),
	}}
	dir := t.TempDir()
	out := filepath.Join(dir, "rock030")
	args := []string{"ambientcg:Rock030", "--out", out, "--credits", filepath.Join(dir, "CREDITS.md")}
	var stdout, stderr bytes.Buffer
	if code := Run(args, &stdout, &stderr, Deps{Get: n.get, Now: fixedNow}); code != 0 {
		t.Fatalf("code %d: %s", code, stderr.String())
	}
	s, ok := teximport.ReadSource(filepath.Join(out, "source.json"))
	if !ok || s.Provider != "ambientcg" || s.Files[0].URL != "https://ambientcg.com/get?file=Rock030_1K-PNG.zip" {
		t.Errorf("source.json: %+v", s)
	}
	if !strings.Contains(s.Packing, "AO") || !strings.Contains(s.Packing, "金属の絵が無い") {
		t.Errorf("詰め方: %s", s.Packing)
	}
	zipURL := "https://ambientcg.com/get?file=Rock030_1K-PNG.zip"
	hits := n.hits[zipURL]
	_ = Run(args, &stdout, &stderr, Deps{Get: n.get, Now: fixedNow})
	if n.hits[zipURL] != hits {
		t.Error("同じ zip の URL なのに取り直した")
	}
}

func TestUnknownProviderAndBadIDAreUsageErrors(t *testing.T) {
	var stdout, stderr bytes.Buffer
	d := Deps{Get: func(string) ([]byte, error) { t.Fatal("ネットに出た"); return nil, nil }, Now: fixedNow}
	for _, a := range []string{"texturesdotcom:x", "polyhaven:../x", "polyhaven", "polyhaven:x --res"} {
		if code := Run(strings.Fields(a), &stdout, &stderr, d); code != 2 {
			t.Errorf("%q: code %d", a, code)
		}
	}
	if !strings.Contains(stderr.String(), "texture-import") {
		t.Error("手で落とした物は texture-import と案内する")
	}
}

func TestHTTPGetterSendsGenericUserAgentOnly(t *testing.T) {
	var ua string
	srv := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		ua = r.Header.Get("User-Agent")
		_, _ = w.Write([]byte("ok"))
	}))
	defer srv.Close()
	if _, err := HTTPGetter()(srv.URL); err != nil {
		t.Fatal(err)
	}
	if ua != "flix-game-engine-texture-fetch" {
		t.Errorf("User-Agent: %q", ua)
	}
}

// AO と rough_ao・色違いの albedo を同梱する資産でも、決まった順で 1 枚ずつ選べる。
func TestPolyHavenMultipleAOAndAlbedoCandidatesStillSelect(t *testing.T) {
	n := &fakeNet{hits: map[string]int{}, bodies: map[string][]byte{
		"https://api.polyhaven.com/files/multi": fixture(t, "files_multi.json"),
		"https://api.polyhaven.com/info/multi":  fixture(t, "info_rock.json"),
	}}
	r, err := polyHaven{}.Plan(n.get, "multi", "1k")
	if err != nil {
		t.Fatal(err)
	}
	var names []string
	for _, f := range r.Files {
		names = append(names, f.Name)
	}
	sel, err := teximport.Select(names)
	if err != nil {
		t.Fatal(err)
	}
	if p, _ := sel.PickOf(teximport.RoleAlbedo); p.Name != "Diffuse.png" {
		t.Errorf("albedo: %s", p.Name)
	}
	if len(sel.Choices) == 0 {
		t.Errorf("選んだ行が無い")
	}
}
