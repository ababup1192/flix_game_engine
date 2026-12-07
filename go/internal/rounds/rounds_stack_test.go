package rounds

import (
	"os"
	"path/filepath"
	"strings"
	"testing"

	"github.com/ababup1192/flix_game_engine/go/internal/pxlib"
)

const (
	redSprite = `{"version":1,"legend":{"a":"#ff0000"},"sprites":{"s":{"frames":{"0":["a.","aa"]}}}}`
	blueWide  = `{"version":1,"legend":{"b":"#0000ff"},"sprites":{"s":{"frames":{"0":["bbbbbbbb","bbbbbbbb"]}}}}`
)

func writeFile(t *testing.T, root, name, body string) {
	t.Helper()
	if err := os.WriteFile(filepath.Join(root, name), []byte(body), 0o644); err != nil {
		t.Fatal(err)
	}
}

func histFile(t *testing.T, root, name, file string) string {
	t.Helper()
	return filepath.Join(root, loadRules(t).HistoryDir, name, file)
}

// 複数の sprite.json は上から順に縦へ積み、案内に上から順のファイル名とコマ数が出る。
func TestSnapStacksSpritesTopToBottom(t *testing.T) {
	root := newGame(t)
	writeFile(t, root, "a.sprite.json", redSprite)
	writeFile(t, root, "b.sprite.json", blueWide)
	code, out, errOut := run(t, root, "snap", "g", "a.sprite.json", "b.sprite.json", "art/hero.src.py")
	if code != 0 {
		t.Fatalf("code %d: %s", code, errOut)
	}
	if !strings.Contains(out, "1 段目: a.sprite.json（1 コマ）") || !strings.Contains(out, "2 段目: b.sprite.json（1 コマ）") {
		t.Errorf("上から順のファイル名が出ていない:\n%s", out)
	}
	img, err := pxlib.LoadPNG(histFile(t, root, "g", "r1.png"))
	if err != nil {
		t.Fatal(err)
	}
	if got := img.RGBAt(sheetGap, sheetGap); got != 0xff0000 {
		t.Errorf("1 段目の最初の画素 = %06x, want ff0000", got)
	}
	// 1 段目は 4 倍の 2 行（8 画素）の上下に sheetGap。2 段目はその直下から始まる。
	firstH := sheetGap + 2*4 + sheetGap
	if got := img.RGBAt(sheetGap, firstH+sheetGap); got != 0x0000ff {
		t.Errorf("2 段目の最初の画素 = %06x, want 0000ff", got)
	}
}

// 狭い段の右の余白は背景色になり、幅は最大にそろう。
func TestSnapStackPadsNarrowSheetWithBackground(t *testing.T) {
	root := newGame(t)
	writeFile(t, root, "a.sprite.json", redSprite)
	writeFile(t, root, "b.sprite.json", blueWide)
	run(t, root, "snap", "g", "a.sprite.json", "b.sprite.json", "art/hero.src.py")
	img, err := pxlib.LoadPNG(histFile(t, root, "g", "r1.png"))
	if err != nil {
		t.Fatal(err)
	}
	if got := img.RGBAt(img.W-1, sheetGap); got != 0x2a2a33 {
		t.Errorf("1 段目の右端 = %06x, want 背景 2a2a33", got)
	}
}

func TestSnapRefusesMixedPicturesWhenMany(t *testing.T) {
	root := newGame(t)
	writeFile(t, root, "a.sprite.json", redSprite)
	code, _, errOut := run(t, root, "snap", "g", "a.sprite.json", "pic.png", "art/hero.src.py")
	if code != 2 || !strings.Contains(errOut, "sprite.json だけ") {
		t.Errorf("混在を断らない: %d %s", code, errOut)
	}
}

// r1 には批評の依頼文（合言葉と note の口）と brief.md が出て、r2 には出ない。
func TestSnapR1GuidesCriticAndWritesBrief(t *testing.T) {
	root := newGame(t)
	writeFile(t, root, "a.sprite.json", redSprite)
	_, out, _ := run(t, root, "snap", "g", "a.sprite.json", "art/hero.src.py")
	word := Fingerprint([]string{filepath.Join(root, "a.sprite.json")})
	if !strings.Contains(out, "r1 の批評") || !strings.Contains(out, word) || !strings.Contains(out, "rounds note g") {
		t.Errorf("r1 に批評の依頼文（合言葉・note の口）が無い:\n%s", out)
	}
	if _, err := os.Stat(histFile(t, root, "g", "brief.md")); err != nil {
		t.Errorf("brief.md が無い: %v", err)
	}
	_, out2, _ := run(t, root, "snap", "g", "a.sprite.json", "art/hero.src.py")
	if strings.Contains(out2, "r1 の批評") {
		t.Errorf("r2 にも批評の依頼文が出た:\n%s", out2)
	}
}

func TestNoteStacksCriticAndChecksWord(t *testing.T) {
	root := newGame(t)
	writeFile(t, root, "a.sprite.json", redSprite)
	run(t, root, "snap", "g", "a.sprite.json", "art/hero.src.py")
	word := Fingerprint([]string{filepath.Join(root, "a.sprite.json")})
	writeFile(t, root, "bad.md", "合言葉なし\nBLOCKING 1 段目\n")
	if code, _, _ := run(t, root, "note", "g", "bad.md"); code != 1 {
		t.Errorf("合言葉の無い返りを積んだ: %d", code)
	}
	writeFile(t, root, "ok.md", word+"\nBLOCKING 1 段目の主役\nNOTE 影\n")
	code, out, errOut := run(t, root, "note", "g", "ok.md")
	if code != 0 || !strings.Contains(out, "BLOCKING を含む行 1") {
		t.Fatalf("積めない: %d %s %s", code, out, errOut)
	}
	if _, err := os.Stat(histFile(t, root, "g", "r1.critic.md")); err != nil {
		t.Errorf("r1.critic.md が無い: %v", err)
	}
}

func TestNoteRefusesWithoutRound(t *testing.T) {
	root := newGame(t)
	writeFile(t, root, "ok.md", "x\n")
	if code, _, _ := run(t, root, "note", "g", "ok.md"); code != 1 {
		t.Errorf("周が無いのに積めた: %d", code)
	}
}
