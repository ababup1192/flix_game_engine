package headlessrun

import (
	"path/filepath"
	"testing"
)

// limitedFlix は、メモリの上限 FGE_MAX_RAM_PERCENT が need でない時に、bin/flix と同じ知らせを出して終了コード 3 で終わる偽の flix を置く。
func limitedFlix(t *testing.T, game, need string) {
	t.Helper()
	write(t, filepath.Join(filepath.Dir(game), "fakeflix"),
		"#!/bin/sh\n[ \"$FGE_MAX_RAM_PERCENT\" = "+need+" ] || { echo '[flix] メモリの上限（物理メモリの 12.5%）に届いた。' >&2; exit 3; }\nmkdir -p artifact\necho jar > artifact/game.jar\n", 0o755)
}

func TestJarBuildWidensTheHeapOnce(t *testing.T) {
	t.Setenv("FGE_MAX_RAM_PERCENT", "")
	game := fakeGame(t)
	limitedFlix(t, game, "50")
	if code, stderr := run(t, game, "--build-only"); code != 0 {
		t.Fatalf("終わりの番号 %d: %s", code, stderr)
	}
}

// 広げても足りなかった失敗は、人が上限を上げて流し直せば作り直す。
func TestJarBuildRetriesWhenTheHeapIsGiven(t *testing.T) {
	t.Setenv("FGE_MAX_RAM_PERCENT", "")
	game := fakeGame(t)
	limitedFlix(t, game, "80")
	if code, _ := run(t, game, "--build-only"); code != 3 {
		t.Fatalf("終わりの番号 %d（狙い 3）", code)
	}
	t.Setenv("FGE_MAX_RAM_PERCENT", "80")
	if code, stderr := run(t, game, "--build-only"); code != 0 {
		t.Fatalf("終わりの番号 %d: %s", code, stderr)
	}
}
