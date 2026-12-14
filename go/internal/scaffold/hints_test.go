package scaffold

import (
	"strings"
	"testing"
)

func TestCheckHintsReadCurrentGameAndDesignSize(t *testing.T) {
	d := t.TempDir()
	put(t, d, "project.json", `{"title":"My Game","designWidth":960,"designHeight":540}`)
	put(t, d, "assets/port.game.json", `{"title":"My Game"}`)
	put(t, d, "src/World.flix", "    def designWidth(): Int32 = 480\n    def designHeight(): Int32 = 300\n")
	got := CheckHints(d)
	if len(got) != 2 || !strings.Contains(got[0], "assets/port.game.json") || !strings.Contains(got[0], "project.json") || !strings.Contains(got[1], "960×540") || !strings.Contains(got[1], "480×300") {
		t.Fatalf("got %q", got)
	}
	put(t, d, "project.json", `{"title":"夜市","designWidth":480,"designHeight":300,"windowWidth":1920,"windowHeight":1080}`)
	put(t, d, "assets/port.game.json", `{"title":"夜市"}`)
	if got := CheckHints(d); len(got) != 0 {
		t.Errorf("got %q", got)
	}
}

func TestCheckHintsIgnoreUnknownDesignSize(t *testing.T) {
	d := t.TempDir()
	put(t, d, "project.json", `{"designWidth":960,"designHeight":540}`)
	put(t, d, "src/World.flix", "// def designWidth(): Int32 = 480\ndef designWidth(): Int32 = 480 * 2\ndef designHeight(): Int32 = 300\n")
	put(t, d, "assets/port.game.json", "{")
	if got := CheckHints(d); len(got) != 0 {
		t.Errorf("got %q", got)
	}
}
