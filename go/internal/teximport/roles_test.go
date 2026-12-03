package teximport

import (
	"image/color"
	"os"
	"path/filepath"
	"strings"
	"testing"
)

func TestRoleWordsInTheMaterialNameAreNotRoles(t *testing.T) {
	// 名前の頭にある語（素材の名前）を役と取り違えない。役は末尾（大きさ・形式を除く）の語だけ。
	for _, n := range []string{"rough_stone.png", "metal_plate.jpg", "ao_house_1k.png", "normal_map_fix.png", "height_field.png"} {
		if r, _, ok := RoleOfName(n); ok {
			t.Errorf("%s を役 %s に取り違えた", n, r)
		}
	}
	cases := map[string]Role{
		"rough_stone_diff_1k.jpg": RoleAlbedo, "metal_plate_rough_2k.png": RoleRough, "rock_ao_1k-jpg.jpg": RoleAO,
		"metal_plate_metallic_roughness.png": RoleMR,
	}
	for n, want := range cases {
		if got, _ := roleOf(t, n); got != want {
			t.Errorf("%s: 役 %s、期待 %s", n, got, want)
		}
	}
}

func TestPackedMetallicRoughnessIsNotReadAsRoughnessAlone(t *testing.T) {
	r, _, _ := RoleOfName("m_metallicRoughness.png")
	if r != RoleMR {
		t.Fatalf("詰めた物は roughness 単体と分ける: %s", r)
	}
	in, out := t.TempDir(), filepath.Join(t.TempDir(), "m")
	writeAll(t, in, map[string][]byte{
		"m_albedo.png":            solid(2, 2, color.NRGBA{1, 2, 3, 255}),
		"m_normal.png":            solid(2, 2, color.NRGBA{128, 128, 255, 255}),
		"m_metallicRoughness.png": solid(2, 2, color.NRGBA{9, 120, 60, 255}), // G = 粗さ・B = 金属（R は使わない）
		"m_ao.png":                gray(2, 2, 200),
	})
	files, err := LoadFolder(in)
	if err != nil {
		t.Fatal(err)
	}
	res, err := Import(files, Options{OutDir: out}, Meta{})
	if err != nil {
		t.Fatal(err)
	}
	if got := pixel(t, filepath.Join(out, "orm.png")); got != (color.NRGBA{200, 120, 60, 255}) {
		t.Errorf("R = 別の AO・G・B は詰めた物から: %v", got)
	}
	if !strings.Contains(res.Source.Packing, "metallicRoughness") {
		t.Errorf("詰め方に残す: %s", res.Source.Packing)
	}

	// AO が無ければ R は白（詰めた物の R は使わない）
	aoPath := filepath.Join(in, "m_ao.png")
	_ = os.Remove(aoPath)
	files, _ = LoadFolder(in)
	if _, err := Import(files, Options{OutDir: out}, Meta{}); err != nil {
		t.Fatal(err)
	}
	if got := pixel(t, filepath.Join(out, "orm.png")); got != (color.NRGBA{255, 120, 60, 255}) {
		t.Errorf("AO が無い時 R は白: %v", got)
	}
}
