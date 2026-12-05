package tape

import (
	"strings"
	"testing"
)

// 起動画面の動きは Chrome を使わない検査で守れないので、ここには埋め込む材料の確かめだけを置く。

func TestRenderEmbedsSplashMaterials(t *testing.T) {
	tp, err := Parse(readFile(t, otherPath))
	if err != nil {
		t.Fatal(err)
	}
	page, err := Render(tp, "abc", sampleStrip, Splash{Logo: "data:image/png;base64,TE9HTw==", Glyphs: "0041", CellH: 11})
	if err != nil {
		t.Fatal(err)
	}
	if want := `const SPLASH = {"logo":"data:image/png;base64,TE9HTw==","glyphs":"0041","cellH":11};`; !strings.Contains(string(page), want) {
		t.Errorf("頁に %s が無い", want)
	}
}
