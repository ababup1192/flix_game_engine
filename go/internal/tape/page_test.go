package tape

import (
	"encoding/json"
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

// testdata/yarn-lines/hash.json は Flix 側（engine_world の TestYarnLines）と同じ表。
// 頁の fnv1a（JS）は Go の New32a と同じ計算なので、この表が頁側の見張りになる。
func TestYarnLinesHashTableMatchesGoHash(t *testing.T) {
	var table map[string]string
	if err := json.Unmarshal(readFile(t, "../../../testdata/yarn-lines/hash.json"), &table); err != nil {
		t.Fatal(err)
	}
	if len(table) == 0 {
		t.Fatal("hash.json が空")
	}
	for text, want := range table {
		if got := fnvHex(text); got != want {
			t.Errorf("%q: got %s（want %s）", text, got, want)
		}
	}
}

func fnvHex(s string) string {
	h := fnv.New32a()
	io.WriteString(h, s)
	return fmt.Sprintf("%08x", h.Sum32())
}
