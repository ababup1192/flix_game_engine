package teximport

import (
	"archive/zip"
	"bytes"
	"image"
	"image/color"
	"image/png"
	"os"
	"path/filepath"
	"strings"
	"testing"
	"time"
)

func solid(w, h int, c color.NRGBA) []byte {
	img := image.NewNRGBA(image.Rect(0, 0, w, h))
	for i := 0; i < w*h; i++ {
		img.Pix[i*4], img.Pix[i*4+1], img.Pix[i*4+2], img.Pix[i*4+3] = c.R, c.G, c.B, c.A
	}
	var buf bytes.Buffer
	_ = png.Encode(&buf, img)
	return buf.Bytes()
}

func gray(w, h int, v uint8) []byte {
	img := image.NewGray(image.Rect(0, 0, w, h))
	for i := range img.Pix {
		img.Pix[i] = v
	}
	var buf bytes.Buffer
	_ = png.Encode(&buf, img)
	return buf.Bytes()
}

func writeAll(t *testing.T, dir string, files map[string][]byte) {
	t.Helper()
	for n, b := range files {
		p := filepath.Join(dir, n)
		if err := os.MkdirAll(filepath.Dir(p), 0o755); err != nil {
			t.Fatal(err)
		}
		if err := os.WriteFile(p, b, 0o644); err != nil {
			t.Fatal(err)
		}
	}
}

func pixel(t *testing.T, path string) color.NRGBA {
	t.Helper()
	f, err := os.Open(path)
	if err != nil {
		t.Fatal(err)
	}
	defer f.Close()
	img, err := png.Decode(f)
	if err != nil {
		t.Fatal(err)
	}
	return color.NRGBAModel.Convert(img.At(0, 0)).(color.NRGBA)
}

func roleOf(t *testing.T, name string) (Role, Flavor) {
	t.Helper()
	r, f, ok := RoleOfName(name)
	if !ok {
		t.Fatalf("%s の役が当たらない", name)
	}
	return r, f
}

func TestRoleOfNameCoversVariants(t *testing.T) {
	cases := map[string]Role{
		"Diffuse.jpg": RoleAlbedo, "rock_diff_1k.png": RoleAlbedo, "albedo.png": RoleAlbedo, "BaseColor.png": RoleAlbedo,
		"base_color.png": RoleAlbedo, "col_01.jpg": RoleAlbedo, "Rock030_1K-JPG_Color.jpg": RoleAlbedo, "x_col.png": RoleAlbedo,
		"nor_gl.png": RoleNormal, "Rock030_1K-JPG_NormalGL.jpg": RoleNormal, "normal.png": RoleNormal,
		"rough.png": RoleRough, "Rock030_Roughness.jpg": RoleRough,
		"ao.png": RoleAO, "occlusion.png": RoleAO, "Rock030_AmbientOcclusion.jpg": RoleAO,
		"metal.png": RoleMetal, "Rock030_Metalness.jpg": RoleMetal, "metallic.png": RoleMetal,
		"rock_arm_1k.png": RoleARM, "rock_orm.png": RoleARM,
		"Rock030_Displacement.jpg": RoleHeight, "height.png": RoleHeight,
	}
	for n, want := range cases {
		if got, _ := roleOf(t, n); got != want {
			t.Errorf("%s: 役 %s、期待 %s", n, got, want)
		}
	}
}

func TestRoleOfNameFlavorAndMaterialNameDoesNotLeak(t *testing.T) {
	if _, f := roleOf(t, "a_nor_dx_1k.png"); f != FlavorDX {
		t.Error("nor_dx は DX")
	}
	if _, f := roleOf(t, "a_nor_gl_1k.png"); f != FlavorGL {
		t.Error("nor_gl は GL")
	}
	if _, f := roleOf(t, "normal.png"); f != FlavorPlain {
		t.Error("normal は向きの印なし")
	}
	// 素材名に metal が入っていても、後ろの diff が役を決める
	if r, _ := roleOf(t, "metal_plate_diff_1k.png"); r != RoleAlbedo {
		t.Errorf("素材名の metal に引かれた: %s", r)
	}
}

func TestSelectPrefersGLThenPlainThenDXAndFlips(t *testing.T) {
	base := []string{"d_diff.png", "r_rough.png"}
	sel, err := Select(append([]string{"n_nor_dx.png", "n_nor_gl.png"}, base...))
	if err != nil || sel.FlipGreen {
		t.Fatalf("GL があれば反転しない: %v %v", sel.FlipGreen, err)
	}
	sel, err = Select(append([]string{"n_nor_dx.png"}, "d_diff.png", "r_rough.png"))
	if err != nil || !sel.FlipGreen {
		t.Fatalf("DX だけなら反転する: %v %v", sel.FlipGreen, err)
	}
	sel, err = Select([]string{"normal.png", "diffuse.png", "rough.png"})
	if err != nil || sel.FlipGreen || !strings.Contains(sel.NormalNote, "印が名前に無い") {
		t.Fatalf("向きの印なしは GL とみなして記録する: %+v %v", sel, err)
	}
}

func TestSelectMissingSaysWhatIsMissingAndListsFiles(t *testing.T) {
	_, err := Select([]string{"foo_diffuse.png", "foo_bump_normalish.png", "foo.exr"})
	if err == nil {
		t.Fatal("足りないのに通った")
	}
	for _, want := range []string{"法線", "粗さ", "foo_diffuse.png", "foo_bump_normalish.png"} {
		if !strings.Contains(err.Error(), want) {
			t.Errorf("誤りに %q が無い: %v", want, err)
		}
	}
	if strings.Contains(err.Error(), "足りない絵: 色") {
		t.Errorf("色は足りている: %v", err)
	}
}

func TestSelectPrefersPngOverJpgForEveryRole(t *testing.T) {
	sel, err := Select([]string{"x_diff.jpg", "x_diff.png", "x_nor_gl.jpg", "x_nor_gl.png", "x_arm.jpg", "x_arm.png"})
	if err != nil {
		t.Fatal(err)
	}
	want := []string{"x_diff.png", "x_nor_gl.png", "x_arm.png"}
	for i, p := range sel.Picks {
		if p.Name != want[i] {
			t.Errorf("%d 番目 %s、期待 %s", i, p.Name, want[i])
		}
	}
}

func TestSelectPicksLargerResolutionAndSaysSo(t *testing.T) {
	sel, err := Select([]string{"a_diff_1k.png", "a_diff_2k.png", "a_nor_gl_1k.png", "a_arm_1k.png"})
	if err != nil {
		t.Fatal(err)
	}
	if p, _ := sel.PickOf(RoleAlbedo); p.Name != "a_diff_2k.png" {
		t.Errorf("大きい方を選ぶ: %s", p.Name)
	}
	if len(sel.Choices) != 1 || !strings.Contains(sel.Choices[0], "a_diff_1k.png") {
		t.Errorf("何を選んだかの 1 行: %v", sel.Choices)
	}
}

func TestSelectPrefersPlainAOOverRoughAO(t *testing.T) {
	sel, err := Select([]string{"AO.png", "rough_ao.png", "Diffuse.png", "col_01.jpg", "col_02.jpg", "nor_gl.png", "Rough.png"})
	if err != nil {
		t.Fatal(err)
	}
	if p, _ := sel.PickOf(RoleAO); p.Name != "AO.png" {
		t.Errorf("ao: %s", p.Name)
	}
	if p, _ := sel.PickOf(RoleAlbedo); p.Name != "Diffuse.png" {
		t.Errorf("albedo: %s", p.Name)
	}
	if len(sel.Choices) != 2 {
		t.Errorf("役 2 つの選んだ行: %v", sel.Choices)
	}
}

func TestSelectColorVariantsPickLowestNumber(t *testing.T) {
	sel, err := Select([]string{"col_02.jpg", "col_01.jpg", "nor_gl.png", "arm.png"})
	if err != nil {
		t.Fatal(err)
	}
	if p, _ := sel.PickOf(RoleAlbedo); p.Name != "col_01.jpg" {
		t.Errorf("albedo: %s", p.Name)
	}
}

func TestPackORMPutsAOInRoughInGMetalInB(t *testing.T) {
	dec := func(b []byte) image.Image { i, _ := png.Decode(bytes.NewReader(b)); return i }
	out, err := PackORM(ChannelInputs{AO: dec(gray(2, 2, 200)), Rough: dec(gray(2, 2, 100)), Metal: dec(gray(2, 2, 50))})
	if err != nil {
		t.Fatal(err)
	}
	if got := out.NRGBAAt(1, 1); got != (color.NRGBA{200, 100, 50, 255}) {
		t.Errorf("R=AO G=粗さ B=金属 のはず: %v", got)
	}
	out, _ = PackORM(ChannelInputs{Rough: dec(gray(2, 2, 100))})
	if got := out.NRGBAAt(0, 0); got != (color.NRGBA{255, 100, 0, 255}) {
		t.Errorf("無い物は AO=白・金属=黒: %v", got)
	}
	if _, err := PackORM(ChannelInputs{Rough: dec(gray(2, 2, 1)), AO: dec(gray(4, 4, 1))}); err == nil {
		t.Error("大きさが違うのに通った")
	}
}

func TestImportFromFolderWritesThreeImagesAndSource(t *testing.T) {
	in, out := t.TempDir(), filepath.Join(t.TempDir(), "assets", "textures", "rock")
	writeAll(t, in, map[string][]byte{
		"rock_diff.png":   solid(2, 2, color.NRGBA{10, 20, 30, 255}),
		"rock_nor_dx.png": solid(2, 2, color.NRGBA{128, 40, 255, 255}),
		"rock_rough.png":  gray(2, 2, 90),
		"rock_ao.png":     gray(2, 2, 220),
		"rock_disp.png":   gray(2, 2, 1),
		"sub/readme.txt":  []byte("x"),
	})
	files, err := LoadFolder(in)
	if err != nil {
		t.Fatal(err)
	}
	credits := filepath.Join(t.TempDir(), "CREDITS.md")
	res, err := Import(files, Options{OutDir: out, CreditsPath: credits}, Meta{Name: "Rock", License: "CC0 1.0", Authors: map[string]string{"Someone": "Photo"}, Page: "https://example.test/rock"})
	if err != nil {
		t.Fatal(err)
	}
	if got := pixel(t, filepath.Join(out, "albedo.png")); got != (color.NRGBA{10, 20, 30, 255}) {
		t.Errorf("albedo: %v", got)
	}
	if got := pixel(t, filepath.Join(out, "normal.png")); got != (color.NRGBA{128, 215, 255, 255}) {
		t.Errorf("DX の緑が反転していない: %v", got)
	}
	if got := pixel(t, filepath.Join(out, "orm.png")); got != (color.NRGBA{220, 90, 0, 255}) {
		t.Errorf("orm: %v", got)
	}
	if res.Source.NormalConvention == "" || !strings.Contains(res.Source.Packing, "金属の絵が無い") {
		t.Errorf("詰め方と向きを記録する: %+v", res.Source)
	}
	if !OutputsIntact(out, res.Source) {
		t.Error("出力の sha256 が記録と合わない")
	}
	cb, _ := os.ReadFile(credits)
	if !strings.Contains(string(cb), "(import:rock)") || !strings.Contains(string(cb), "Someone (Photo)") {
		t.Errorf("CREDITS.md の行: %s", cb)
	}
	n, missing := Check(filepath.Dir(out), credits)
	if n != 1 || len(missing) != 0 {
		t.Errorf("check: %d %v", n, missing)
	}
	_ = os.Remove(credits)
	if _, missing := Check(filepath.Dir(out), credits); len(missing) != 1 {
		t.Errorf("出典を消したら止まる: %v", missing)
	}
}

func TestImportFromZipWithArmUsesItAsIs(t *testing.T) {
	var zbuf bytes.Buffer
	zw := zip.NewWriter(&zbuf)
	for n, b := range map[string][]byte{
		"M/M_Color.png":    solid(1, 1, color.NRGBA{1, 2, 3, 255}),
		"M/M_NormalGL.png": solid(1, 1, color.NRGBA{128, 128, 255, 255}),
		"M/M_arm.png":      solid(1, 1, color.NRGBA{7, 8, 9, 255}),
		"M/M.usdc":         []byte("x"),
	} {
		w, _ := zw.Create(n)
		_, _ = w.Write(b)
	}
	_ = zw.Close()
	zp := filepath.Join(t.TempDir(), "m.zip")
	_ = os.WriteFile(zp, zbuf.Bytes(), 0o644)
	files, err := LoadZip(zp)
	if err != nil {
		t.Fatal(err)
	}
	out := filepath.Join(t.TempDir(), "m")
	if _, err := Import(files, Options{OutDir: out}, Meta{}); err != nil {
		t.Fatal(err)
	}
	if got := pixel(t, filepath.Join(out, "orm.png")); got != (color.NRGBA{7, 8, 9, 255}) {
		t.Errorf("arm はそのまま: %v", got)
	}
}

func TestImportKeepsHandWrittenSourceJSON(t *testing.T) {
	in, out := t.TempDir(), t.TempDir()
	writeAll(t, in, map[string][]byte{
		"a_albedo.png": solid(1, 1, color.NRGBA{1, 1, 1, 255}), "a_normal.png": solid(1, 1, color.NRGBA{128, 128, 255, 255}), "a_roughness.png": gray(1, 1, 5),
	})
	_ = os.WriteFile(filepath.Join(out, "source.json"), []byte(`{"provider":"texturescom","id":"T1","license":"自作","page":"https://example.test/t1"}`), 0o644)
	files, _ := LoadFolder(in)
	res, err := Import(files, Options{OutDir: out}, Meta{FetchedAt: time.Now().Format("2006-01-02")})
	if err != nil {
		t.Fatal(err)
	}
	if res.Source.Provider != "texturescom" || res.Source.License != "自作" || res.Source.Page != "https://example.test/t1" {
		t.Errorf("手書きの欄を引き継ぐ: %+v", res.Source)
	}
}
