package tape

import (
	"fmt"
	"hash/fnv"
	"io"
	"os"
	"testing"
)

// fnvPair は頁の fnv1a とゲームの側の FNV-1a 32bit が同じ字に同じ 8 桁を出すことを確かめる組。
// fnvPairs はその他の組（空・ASCII・「／」入り）。ゲームの側（テンプレの TestScriptEdits）にも同じ組を置く。
var fnvPair = [2]string{"こいつを持っていきな", "e05227c0"}
var fnvPairs = [][2]string{fnvPair, {"", "811c9dc5"}, {"abc", "1a47e90b"}, {"今夜は風が強い。／船は来るだろうか", "db27e017"}}

func TestFNV1aPairMatchesGoHash(t *testing.T) {
	for _, pair := range fnvPairs {
		if got := fnvHex(pair[0]); got != pair[1] {
			t.Errorf("%q: got %s（want %s）", pair[0], got, pair[1])
		}
	}
}

func copyFile(t *testing.T, src, dst string) {
	t.Helper()
	if err := os.WriteFile(dst, readFile(t, src), 0o644); err != nil {
		t.Fatal(err)
	}
}

func fnvHex(s string) string {
	h := fnv.New32a()
	io.WriteString(h, s)
	return fmt.Sprintf("%08x", h.Sum32())
}
