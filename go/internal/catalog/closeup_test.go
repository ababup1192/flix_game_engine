package catalog

// 何を守るか: 新しく作ったゲームで、場所を測れている物の 1 枚目が画面全体なら止まること。
// ルール・画面いっぱいの部品・前の版で作ったゲームは止まらないこと。小さい絵が似すぎていれば知らせること。

import (
	"strings"
	"testing"
)

const dashPicture = `{ "from": "onScreen", "file": "", "caption": "" }`

func dashShows(picture string) [3]string { return [3]string{File, dashPicture, picture} }

func TestWholeScreenPictureOfAMeasuredPartStops(t *testing.T) {
	want := "動き/Dash（ダッシュ）の 1 枚目が画面全体で、その物が小さい"
	for name, picture := range map[string]string{
		"場面の絵": `{ "from": "shot", "key": "main", "area": "whole", "file": "1.png", "caption": "" }`,
		"動く説明": `{ "from": "clip", "key": "dash", "area": "whole", "file": "動き_Dash-0", "caption": "" }`,
	} {
		put := func(root string) string {
			_, _, errOut := check(t, root)
			return errOut
		}
		if got := put(newGame(t, listed, dashShows(picture))); !strings.Contains(got, want) || !strings.Contains(got, "src/Move.flix:") {
			t.Errorf("%s: 止まらない: %s", name, got)
		}
		if got := put(game(t, dashShows(picture))); strings.Contains(got, want) {
			t.Errorf("%s: 前からのゲームが止まる: %s", name, got)
		}
	}
}

func TestPicturesThatAlreadyShowThePartPass(t *testing.T) {
	whole := `{ "from": "shot", "key": "main", "area": "whole", "file": "1.png", "caption": "" }`
	for name, edits := range map[string][][3]string{
		"画面から切り出す":   {listed},
		"場面の一部":      {listed, dashShows(strings.Replace(whole, "whole", "part", 1))},
		"画面いっぱいの部品":  {listed, dashShows(whole), {File, "[[100, 50, 200, 100]]", "[[0, 0, 1000, 5000]]"}},
		"場所を測れないルール": {listed, {File, `"key": "run",`, `"key": "run", "area": "whole",`}},
	} {
		if code, _, errOut := check(t, newGame(t, edits...)); code != 0 {
			t.Errorf("%s: %s", name, errOut)
		}
	}
}

func TestThumbnailsThatLookTheSameAreNoted(t *testing.T) {
	root := game(t)
	almost := frame(60) // 走るの小さい絵と同じ所に、1 画素だけ違う点
	almost.Pix[0] = 255
	put(t, root, PicturesDir+"/4.png", pngOf(t, almost))
	if code, out, errOut := check(t, root); code != 0 || !strings.Contains(out, "見分けられない: 動き/Run と 動き/Floor(0)") {
		t.Errorf("code=%d %s%s", code, out, errOut)
	}
	if _, out, _ := check(t, game(t)); strings.Contains(out, "見分けられない") {
		t.Errorf("違う絵を知らせた: %s", out)
	}
}
