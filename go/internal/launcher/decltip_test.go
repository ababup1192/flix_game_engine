package launcher

import (
	"path/filepath"
	"runtime"
	"testing"
)

func TestErrorLocationReadsTheFirstFlixLineRelativeToRoot(t *testing.T) {
	drive := ""
	if runtime.GOOS == "windows" {
		drive = "C:"
	}
	at := func(p string) string { return filepath.FromSlash(drive + p) }
	root := at("/games/g")
	log := "\x1b[31m-- Type Error [E5252] ---\x1b[0m\n>> in " + at("/games/g/src/Game.flix") + ":42:7\nsecond " + at("/games/g/src/Other.flix") + ":3:1\n"
	rel, line, ok := errorLocation(log, root)
	if !ok || rel != "src/Game.flix" || line != 42 {
		t.Errorf("got %q %d %v", rel, line, ok)
	}
	if _, _, ok := errorLocation("-- Error\n"+at("/elsewhere/x.flix")+":1:1\n", root); ok {
		t.Error("ゲームの外のファイルは案内しない")
	}
	if _, _, ok := errorLocation("no location", root); ok {
		t.Error("場所が無ければ案内しない")
	}
}

func TestDeclAtLinePicksTheLastDeclarationStartingBeforeTheLine(t *testing.T) {
	answer := `{"found":[{"line":5,"kind":"def","sym":"Game.a"},{"line":9,"kind":"case","sym":"Game.A.X"},{"line":20,"kind":"def","sym":"Game.b"},{"line":60,"kind":"def","sym":"Game.c"}]}`
	if sym, ok := declAtLine(answer, 42); !ok || sym != "Game.b" {
		t.Errorf("got %q %v", sym, ok)
	}
	if _, ok := declAtLine(answer, 2); ok {
		t.Error("最初の宣言より前の行は宣言に当たらない")
	}
	if _, ok := declAtLine("refactor outline --cached: 索引が無い", 42); ok {
		t.Error("索引が無い時の文は読めない")
	}
}
