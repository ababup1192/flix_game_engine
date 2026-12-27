package fontcatalog

import (
	"os"
	"testing"
)

func TestCoverageReadsCmap(t *testing.T) {
	b, err := os.ReadFile("../../../templates/game-starter/assets/PixelMplus10-Regular.ttf")
	if err != nil {
		t.Skip("同梱の書体がありません")
	}
	has, err := coverage(b)
	if err != nil || !has('A') || !has('あ') || !has('漢') || has(0x1F600) {
		t.Errorf("err=%v A=%v あ=%v 漢=%v", err, has != nil && has('A'), has != nil && has('あ'), has != nil && has('漢'))
	}
}

func TestMissingGlyphsReportsDocChars(t *testing.T) {
	game := t.TempDir()
	put(t, game, "assets/a.game.json", `{"title": "ab😀", "// memo": "🐟"}`)
	got := missingDocGlyphs(game, func(r rune) bool { return r < 128 })
	if string(got) != "😀" {
		t.Errorf("got %q", string(got))
	}
}
