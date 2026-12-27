package catalog

import (
	"image"
	"os"
	"path/filepath"
	"strings"
	"testing"
	"time"
)

func put(t *testing.T, root, rel, text string) {
	t.Helper()
	p := filepath.Join(root, filepath.FromSlash(rel))
	if err := os.MkdirAll(filepath.Dir(p), 0o755); err != nil {
		t.Fatal(err)
	}
	if err := os.WriteFile(p, []byte(text), 0o644); err != nil {
		t.Fatal(err)
	}
}

func TestPicturesThatSayNothingAreStopped(t *testing.T) {
	blank := image.NewNRGBA(image.Rect(0, 0, 40, 40))
	for name, c := range map[string]struct {
		edit func(root string)
		want string
	}{
		"描けていない絵":  {func(root string) { _ = os.Remove(filepath.Join(root, PicturesDir, "4.png")) }, "src/Move.flix:9 動き/Floor(0)（床）の絵 " + PicturesDir + "/4.png が無い"},
		"1 色の絵":    {func(root string) { put(t, root, PicturesDir+"/4.png", pngOf(t, blank)) }, "ほとんど 1 色"},
		"動かない説明":   {func(root string) { put(t, root, PicturesDir+"/1.gif", gifOf(t, frame(10), frame(10))) }, "動き/Run（走る）の絵 " + PicturesDir + "/1.gif はほとんど動かない"},
		"別の項目と同じ絵": {func(root string) { put(t, root, PicturesDir+"/4.png", pngOf(t, frame(50))) }, "動き/Floor(0)（床）の絵が 動き/Dash と同じ"},
	} {
		t.Run(name, func(t *testing.T) {
			root := game(t)
			c.edit(root)
			if code, _, errOut := check(t, root); code != 1 || !strings.Contains(errOut, c.want) {
				t.Fatalf("code=%d want=%q\n%s", code, c.want, errOut)
			}
		})
	}
}

func TestPicturesInTheListAreChecked(t *testing.T) {
	for name, c := range map[string]struct{ from, to, want string }{
		"絵の無い項目":        {`"pictures": [ { "from": "drawing", "file": "4.png", "caption": "" } ]`, `"pictures": []`, "動き/Floor(0)（床）の絵が無い"},
		"見出しの無い 2 枚目":   {`"caption": "靴"`, `"caption": " "`, "動き/Dash（ダッシュ）の2 枚目の絵に見出しが無い"},
		"どの画面にも出ていない部品": {`{ "from": "drawing", "file": "4.png"`, `{ "from": "onScreen", "file": ""`, "動き/Floor(0)（床）の絵は onScreen だが、どの画面にも出ていない"},
		"名前の重なる絵":       {`"file": "4.png"`, `"file": "3.PNG"`, "動き/Floor(0)（床）の絵のファイルの名前が 動き/Dash と重なる"},
		"画面の外の部品だけ":     {`[[100, 50, 200, 100]]`, `[[1200, 600, 200, 100]]`, "動き/Dash（ダッシュ）の絵は onScreen だが、どの画面にも出ていない"},
	} {
		t.Run(name, func(t *testing.T) {
			if code, _, errOut := check(t, game(t, [3]string{File, c.from, c.to})); code != 1 || !strings.Contains(errOut, c.want) {
				t.Fatalf("code=%d want=%q\n%s", code, c.want, errOut)
			}
		})
	}
}

func TestClipFramesBecomeOneGIFAndAStill(t *testing.T) {
	root := t.TempDir()
	put(t, root, PicturesDir+"/7/000.png", pngOf(t, frame(10)))
	put(t, root, PicturesDir+"/7/001.png", pngOf(t, frame(60)))
	if err := packClips(root); err != nil {
		t.Fatal(err)
	}
	b, err := os.ReadFile(filepath.Join(root, PicturesDir, "7.gif"))
	if err != nil {
		t.Fatal(err)
	}
	if n := len(played(t, b)); n != 2 {
		t.Errorf("コマ %d", n)
	}
	for rel, want := range map[string]bool{"7.png": true, "7": false} {
		if _, err := os.Stat(filepath.Join(root, PicturesDir, rel)); (err == nil) != want {
			t.Errorf("%s: %v", rel, err)
		}
	}
}

func TestPartIsCutFromTheScreen(t *testing.T) {
	root := game(t)
	screen := image.NewNRGBA(image.Rect(0, 0, 1000, 500))
	put(t, root, "debug/main.png", pngOf(t, screen))
	_, book := load(t, root)
	if err := cutParts(root, book); err != nil {
		t.Fatal(err)
	}
	img, err := decodeFile(filepath.Join(root, filepath.FromSlash(book.crops[0].to)))
	if err != nil {
		t.Fatal(err)
	}
	area := book.crops[0].area
	if w := float64(img.Bounds().Dx()); w <= area[2]*1000 || w > area[2]*1000+60 {
		t.Errorf("幅 %v、枠 %v", w, area[2]*1000)
	}
}

func TestOnlyTheNamedPicturesAreRemoved(t *testing.T) {
	root := t.TempDir()
	put(t, root, PicturesDir+"/武器_Axe-0.png", "a")
	put(t, root, PicturesDir+"/武器_Sword-0.png", "b")
	if err := removePictures(root, fileName("武器/Axe")); err != nil {
		t.Fatal(err)
	}
	for rel, want := range map[string]bool{"武器_Axe-0.png": false, "武器_Sword-0.png": true} {
		if _, err := os.Stat(filepath.Join(root, PicturesDir, rel)); (err == nil) != want {
			t.Errorf("%s: %v", rel, err)
		}
	}
}

func TestPicturesOlderThanTheirSourceStop(t *testing.T) {
	later := time.Now().Add(time.Hour)
	touch := func(root, rel string) {
		if err := os.Chtimes(filepath.Join(root, filepath.FromSlash(rel)), later, later); err != nil {
			t.Fatal(err)
		}
	}
	// 1 つだけ描き直して、一覧だけが新しくなった時。
	root := game(t)
	touch(root, "src/Court.flix")
	touch(root, File)
	touch(root, PicturesDir+"/4.png")
	if code, _, errOut := check(t, root); code != 1 || !strings.Contains(errOut, "3 個の項目の絵が、今のソースより古い: 全体/pacing 動き/Run 動き/Dash（") {
		t.Errorf("code=%d %s", code, errOut)
	}
	// 動く説明にする flow だけを直した時。
	root = game(t, [3]string{File, `"from": "clip", "key": "run"`, `"from": "clip", "path": "e2e/run.flow", "key": "run"`})
	put(t, root, "e2e/run.flow", "wait 1")
	touch(root, "e2e/run.flow")
	if code, _, errOut := check(t, root); code != 1 || !strings.Contains(errOut, "1 個の項目の絵が、今のソースより古い: 動き/Run（") {
		t.Errorf("code=%d %s", code, errOut)
	}
}

func TestPartIsTakenFromInsideTheScreen(t *testing.T) {
	_, book := load(t, game(t, [3]string{File, `[[100, 50, 200, 100]]`, `[[1200, 600, 900, 900], [100, 50, 200, 100]]`}))
	if got := book.crops[0].area; got != [4]float64{0.1, 0.1, 0.2, 0.2} {
		t.Errorf("切り出す枠 %v", got)
	}
}

func TestFailedWritingLeavesNoPictures(t *testing.T) {
	root := game(t)
	var out, errOut strings.Builder
	run := Runner{Prebuild: func() int { return 0 }, Write: func() int { put(t, root, PicturesDir+"/4.png", "途中"); return 1 }}
	if code, err := Build(&out, &errOut, root, run, ""); code != 1 || err != nil {
		t.Fatalf("code=%d err=%v", code, err)
	}
	if n, err := countPictures(root, ""); n != 0 || err != nil {
		t.Errorf("絵が %d 枚残った: %v", n, err)
	}
}

func TestBuildOfAnUnknownItemStops(t *testing.T) {
	root := game(t)
	var out, errOut strings.Builder
	run := Runner{Prebuild: func() int { return 0 }, Write: func() int { put(t, root, File, bookJSON); return 0 }}
	if code, err := Build(&out, &errOut, root, run, "動き/Dsah"); code == 0 || err == nil || !strings.Contains(err.Error(), "動き/Dsah") {
		t.Fatalf("code=%d err=%v", code, err)
	}
}
