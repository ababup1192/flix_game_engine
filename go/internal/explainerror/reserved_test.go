package explainerror

import (
	"io/fs"
	"os"
	"path/filepath"
	"strings"
	"testing"
)

func flixFilesUnder(t *testing.T, patterns ...string) []string {
	t.Helper()
	var files []string
	for _, p := range patterns {
		dirs, _ := filepath.Glob(filepath.Join(repoRoot(), p))
		for _, d := range dirs {
			_ = filepath.WalkDir(d, func(path string, e fs.DirEntry, err error) error {
				if err == nil && !e.IsDir() && strings.HasSuffix(path, ".flix") {
					files = append(files, path)
				}
				return nil
			})
		}
	}
	return files
}

// 正しい .flix の全行に名前の位置の判定を当てて、語が名指される行が 0 件であること。
// WhyNot: 誤報が 1 件でも出る形は、規則の段階で外すか、その位置の名指しをやめる。後から例外を足さない。
func TestNoReservedFalsePositive(t *testing.T) {
	r := load(t)
	files := flixFilesUnder(t, "engine*/src", "engine*/test", "templates/*/src", "templates/*/test", "test", "src")
	if len(files) < 50 {
		t.Fatalf("走査する .flix が少なすぎる: %d", len(files))
	}
	lines, bad := 0, 0
	for _, f := range files {
		data, err := os.ReadFile(f)
		if err != nil {
			continue
		}
		src := strings.Split(string(data), "\n")
		for i, l := range cleanSource(src) {
			lines++
			if c := r.reservedCandidates(l); len(c) > 0 {
				bad++
				if bad <= 20 {
					t.Errorf("誤報 %s:%d %v\n  %s", f, i+1, c, src[i])
				}
			}
		}
	}
	t.Logf("走査 %d ファイル・%d 行・誤報 %d", len(files), lines, bad)
}

func TestReservedAtLineNamesOnlyNamePositions(t *testing.T) {
	r := load(t)
	cases := []struct {
		src  []string
		line int
		want string
	}{
		{[]string{"pub def damage(atk: Int32, def: Int32): Int32 = atk - def"}, 1, "def"},
		{[]string{"pub def run(x: Int32): Int32 = x"}, 1, "run"},
		{[]string{"let run = 1"}, 1, "run"},
		{[]string{"    { spawn = 1, y = 2 }"}, 1, "spawn"},
		{[]string{"    p#select"}, 1, "select"},
		{[]string{"pub def f(a: Int32,", "    from: Int32,", "    b: Int32): Int32 = a"}, 3, "from"},
		// 式の頭の語・演算子の隣・リテラルは名指さない。
		{[]string{"let x = if (a) b else c"}, 1, ""},
		{[]string{"    case Some(true) => 1"}, 1, ""},
		{[]string{"    x :: rest"}, 1, ""},
		{[]string{"    a == true"}, 1, ""},
		{[]string{`let s = "def: Int32"`}, 1, ""},
		{[]string{"// def: Int32"}, 1, ""},
		{[]string{"/*", "def: Int32", "*/"}, 2, ""},
		// 候補が 2 つあれば名指さない。
		{[]string{"pub def f(from: Int32, run: Int32): Int32 = 1"}, 1, ""},
	}
	for _, c := range cases {
		if got := r.reservedAtLine(c.src, c.line); got != c.want {
			t.Errorf("%q 行 %d: got %q want %q", c.src, c.line, got, c.want)
		}
	}
}
