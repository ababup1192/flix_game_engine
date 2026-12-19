package px

import (
	"image/color"
	"testing"
)

func materialScene() sceneSpec {
	return sceneSpec{Width: 19, Height: 19, Materials: map[string][]string{"cloth": {"#eeeeee", "#999999", "#555555", "#111111"}}, Layers: []sceneLayer{
		{Name: "coat", Regions: []sceneRegion{{Material: "cloth", Points: [][]int{{1, 1}, {17, 1}, {17, 17}, {1, 17}}}}},
		{Name: "pin", X: 2, Y: 3, Rows: []string{"a."}, Colors: map[string]string{"a": "#ee0022"}},
	}}
}

func TestComposeMaterialLighting(t *testing.T) {
	s := materialScene()
	check := func(x, y int, want color.RGBA) {
		t.Helper()
		im, _, err := composeScene("", "sample", s)
		if err != nil {
			t.Fatal(err)
		}
		if got := im.RGBAAt(x, y); got != want {
			t.Fatalf("%d,%d got %v want %v", x, y, got, want)
		}
	}
	gray := func(n uint8) color.RGBA { return color.RGBA{n, n, n, 255} }
	check(0, 0, color.RGBA{})
	check(1, 1, gray(238))
	check(17, 17, gray(85))
	check(9, 9, gray(153))
	check(2, 3, color.RGBA{238, 0, 34, 255})
	s.Light = []float64{1, 1, 1}
	check(1, 1, gray(85))
	s.Light = nil
	s.Layers[0].Regions = append(s.Layers[0].Regions, sceneRegion{Material: "cloth", Points: [][]int{{5, 5}, {7, 5}, {7, 7}, {5, 7}}, Cast: []int{3, 3}})
	check(7, 8, gray(17))
	check(10, 10, gray(85))
	s.Flat = true
	check(10, 10, gray(153))
	check(7, 8, gray(17))
	s.Layers[0].Regions[0].Group = "coat"
	s.Layers[0].Regions[1].Group = "coat"
	check(7, 8, gray(153))
	s.Flat = false
	zero := 0.
	s.Layers[0].Regions[0].Volume = &zero
	check(1, 1, gray(153))
	check(10, 10, gray(153))
}

func TestComposeInvalidRegion(t *testing.T) {
	for _, change := range []func(*sceneSpec){
		func(s *sceneSpec) { s.Materials = nil },
		func(s *sceneSpec) { s.Materials["cloth"] = []string{"#cc0000"} },
		func(s *sceneSpec) { s.Light = []float64{0, 0, 0} },
		func(s *sceneSpec) { s.Layers[0].Regions[0].Cast = []int{3} },
		func(s *sceneSpec) { s.Layers[0].Regions[0].Points[2] = []int{4} },
		func(s *sceneSpec) { s.Layers[0].Regions[0].Tilt = []float64{1, 2} },
		func(s *sceneSpec) { s.Layers[0].Rows = []string{"."} },
	} {
		s := materialScene()
		change(&s)
		if _, _, err := composeScene("", "sample", s); err == nil {
			t.Errorf("invalid scene accepted: %v", s)
		}
	}
}

func TestComposeMerge(t *testing.T) {
	s := materialScene()
	s.Merge = true
	_, data, err := composeScene("", "test", s)
	if err != nil {
		t.Fatal(err)
	}
	root := t.TempDir()
	sceneWrite(t, root, "a.sprite.json", string(data))
	s.Layers = []sceneLayer{{Name: "result", File: "a.sprite.json"}}
	s.Merge = false
	im, _, err := composeScene(root, "actual", s)
	if err != nil {
		t.Fatal(err)
	}
	if im.RGBAAt(2, 3) != (color.RGBA{238, 0, 34, 255}) || im.RGBAAt(1, 1).R != 238 || im.RGBAAt(0, 0).A != 0 {
		t.Fatal("合成後の位置・上書き・透明部分が一致しません")
	}
}
