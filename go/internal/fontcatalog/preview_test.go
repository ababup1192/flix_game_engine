package fontcatalog

import (
	"os"
	"path/filepath"
	"strings"
	"testing"
)

func TestPreviewNamesTheSheetAndPlaceInTheAskedOrder(t *testing.T) {
	c := Load()
	lines, err := c.Preview("../../..", []string{c.Fonts[5].ID, c.Fonts[0].ID})
	got := strings.Join(lines, "\n")
	first := strings.Index(got, filepath.Join("sheet-2.png")+"（右上）")
	if err != nil || first < 0 || !strings.Contains(got[first:], "sheet-1.png（左上）") {
		t.Errorf("%v %s", err, got)
	}
}

func TestEveryFontHasASheet(t *testing.T) {
	c := Load()
	for _, e := range c.Fonts {
		file, _ := c.Sample(e.ID)
		if _, err := os.Stat(filepath.Join("../../..", file)); err != nil {
			t.Error(e.ID, err)
		}
	}
}

func TestPreviewRefusesAnUnknownName(t *testing.T) {
	if _, err := Load().Preview(t.TempDir(), []string{"nothing"}); err == nil {
		t.Error("知らない名前を通した")
	}
}
