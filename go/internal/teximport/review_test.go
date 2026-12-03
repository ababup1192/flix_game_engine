package teximport

import (
	"image/color"
	"os"
	"path/filepath"
	"strings"
	"testing"
)

func TestNormalDirectXAndOpenGLSpellingsAreRecognized(t *testing.T) {
	for n, want := range map[string]Flavor{
		"Rock_Normal_DirectX.png": FlavorDX, "rock_normal_dx.png": FlavorDX, "rock_nrm_directx.png": FlavorDX,
		"Rock_Normal_OpenGL.png": FlavorGL, "rock_normal_ogl.png": FlavorGL, "rock_nrm_opengl.png": FlavorGL,
	} {
		r, f := roleOf(t, n)
		if r != RoleNormal || f != want {
			t.Errorf("%s: %s / %v、期待 normal / %v", n, r, f, want)
		}
	}
	in, out := t.TempDir(), filepath.Join(t.TempDir(), "r")
	writeAll(t, in, map[string][]byte{
		"r_albedo.png": solid(1, 1, color.NRGBA{1, 1, 1, 255}), "r_Normal_DirectX.png": solid(1, 1, color.NRGBA{128, 40, 255, 255}), "r_roughness.png": gray(1, 1, 5),
	})
	files, _ := LoadFolder(in)
	if _, err := Import(files, Options{OutDir: out}, Meta{}); err != nil {
		t.Fatal(err)
	}
	if got := pixel(t, filepath.Join(out, "normal.png")); got != (color.NRGBA{128, 215, 255, 255}) {
		t.Errorf("DirectX の緑を反転する: %v", got)
	}
}

func TestSameIDInTwoPlacesGetsTwoCreditsRows(t *testing.T) {
	in := t.TempDir()
	writeAll(t, in, map[string][]byte{
		"a_albedo.png": solid(1, 1, color.NRGBA{1, 1, 1, 255}), "a_normal.png": solid(1, 1, color.NRGBA{128, 128, 255, 255}), "a_roughness.png": gray(1, 1, 5),
	})
	game := t.TempDir()
	credits := filepath.Join(game, "CREDITS.md")
	files, _ := LoadFolder(in)
	for _, d := range []string{"assets/textures/rock", "assets/props/rock"} {
		if _, err := Import(files, Options{OutDir: filepath.Join(game, d), CreditsPath: credits}, Meta{License: "CC0 1.0"}); err != nil {
			t.Fatal(err)
		}
	}
	b, _ := os.ReadFile(credits)
	if !strings.Contains(string(b), "| assets/textures/rock/ |") || !strings.Contains(string(b), "| assets/props/rock/ |") {
		t.Errorf("同じ id でも置き場ごとに別の行: %s", b)
	}
	// 同じ置き場をもう一度取り込んでも行は増えない
	_, _ = Import(files, Options{OutDir: filepath.Join(game, "assets/props/rock"), CreditsPath: credits}, Meta{License: "CC0 1.0"})
	b, _ = os.ReadFile(credits)
	if strings.Count(string(b), "| assets/props/rock/ |") != 1 {
		t.Errorf("行が増えた: %s", b)
	}
	if n, missing := Check(game, credits); n != 2 || len(missing) != 0 {
		t.Errorf("check: %d %v", n, missing)
	}
}

func TestFindGameRootWalksUpToFlixToml(t *testing.T) {
	root := t.TempDir()
	_ = os.WriteFile(filepath.Join(root, "flix.toml"), []byte(""), 0o644)
	deep := filepath.Join(root, "a", "b")
	_ = os.MkdirAll(deep, 0o755)
	got, ok := FindGameRoot(deep)
	want, _ := filepath.EvalSymlinks(root)
	gotReal, _ := filepath.EvalSymlinks(got)
	if !ok || gotReal != want {
		t.Errorf("根を上へ探す: %q %v", got, ok)
	}
	if _, ok := FindGameRoot(t.TempDir()); ok {
		t.Error("flix.toml が無ければ見つからない")
	}
}

func TestImportStopsOnOversizedPictureUnlessAllowed(t *testing.T) {
	in := t.TempDir()
	writeAll(t, in, map[string][]byte{
		"a_albedo.png": solid(MaxSide+1, 1, color.NRGBA{1, 1, 1, 255}), "a_normal.png": solid(MaxSide+1, 1, color.NRGBA{128, 128, 255, 255}), "a_roughness.png": gray(MaxSide+1, 1, 5),
	})
	files, _ := LoadFolder(in)
	_, err := Import(files, Options{OutDir: filepath.Join(t.TempDir(), "o")}, Meta{})
	if err == nil || !strings.Contains(err.Error(), "上限") {
		t.Fatalf("上限超えを止める: %v", err)
	}
	if _, err := Import(files, Options{OutDir: filepath.Join(t.TempDir(), "o"), AllowLarge: true}, Meta{}); err != nil {
		t.Errorf("--force 相当なら通る: %v", err)
	}
}

func TestImportStopsWhenPictureSizesDiffer(t *testing.T) {
	in := t.TempDir()
	writeAll(t, in, map[string][]byte{
		"a_albedo.png": solid(4, 4, color.NRGBA{1, 1, 1, 255}), "a_normal.png": solid(2, 2, color.NRGBA{128, 128, 255, 255}), "a_roughness.png": gray(4, 4, 5),
	})
	files, _ := LoadFolder(in)
	if _, err := Import(files, Options{OutDir: filepath.Join(t.TempDir(), "o")}, Meta{}); err == nil || !strings.Contains(err.Error(), "そろっていない") {
		t.Errorf("色と法線の大きさの違いを止める: %v", err)
	}
}
