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

func TestAudioTimingHint(t *testing.T) {
	d := t.TempDir()
	put(t, d, "project.json", `{"title":"音"}`)
	const pair = "a#age>=a#delay and b#age<b#delay"
	for _, tc := range []struct {
		src  string
		want bool
	}{
		{pair, true}, {"old#elapsed < beat and\n now#elapsed >= beat", true},
		{"a#time>=0.125 and b#time<0.125", true},
		{"a#time>=0.125 and b#time<0.25", false},
		{"a#time>=limit and b#time<limit + dt", false},
		{"a#hp>=threshold and b#hp<threshold", false},
		{"a#age>=lo and a#age<hi", false},
		{"a#time>=lo and b#time<hi", false},
		{"// " + pair, false}, {"/* " + pair + " */", false}, {`"` + pair + `"`, false},
		{pair + "; Timeline.soundsOn()", false},
	} {
		put(t, d, "src/Sound.flix", "mod Sound {\n"+tc.src+"\n}")
		got := CheckHints(d)
		if (len(got) > 0) != tc.want || tc.want && (!strings.Contains(got[0], "Sound.flix:2") || !strings.Contains(got[0], "guide time-audio")) {
			t.Errorf("%s: %q", tc.src, got)
		}
	}
}
