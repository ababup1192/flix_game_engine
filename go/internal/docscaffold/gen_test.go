package docscaffold

import (
	"flag"
	"os"
	"strings"
	"testing"
)

var update = flag.Bool("update", false, "golden を書き直す")

func mustDoc(t *testing.T, name string, args ...string) Doc {
	t.Helper()
	fs, err := ParseFields(args)
	if err != nil {
		t.Fatal(err)
	}
	return Doc{Name: strings.ToUpper(name[:1]) + name[1:], ID: strings.ToLower(name[:1]) + name[1:], Prefix: "mygame", Fields: fs}
}

func golden(t *testing.T, file, got string) {
	t.Helper()
	path := "testdata/" + file
	if *update {
		if err := os.WriteFile(path, []byte(got), 0o644); err != nil {
			t.Fatal(err)
		}
	}
	want, err := os.ReadFile(path)
	if err != nil {
		t.Fatal(err)
	}
	if string(want) != got {
		t.Errorf("%s が違う（go test -update で書き直す）:\n%s", file, got)
	}
}

func TestFlixGoldenText(t *testing.T) {
	golden(t, "text.flix.golden", mustDoc(t, "game", `title:text=My Game@表紙の題`, `hint:text="Press Enter"`).Flix())
}

func TestFlixGoldenNumbersAndFlags(t *testing.T) {
	golden(t, "numbers.flix.golden", mustDoc(t, "tuning", `speed:float=3.0[0,10]@速さ`, `lives:int=3[1,9]`, `debug:bool`).Flix())
}

func TestFlixGoldenColors(t *testing.T) {
	golden(t, "colors.flix.golden", mustDoc(t, "palette", `bg:hex=#081820@背景`, `gain:rgb=1.05,0.99,0.9[0,4]`).Flix())
}

func TestFlixGoldenVec2AndTextList(t *testing.T) {
	golden(t, "vec2list.flix.golden", mustDoc(t, "spawn", `at:vec2=1.5,-2[-9,9]`, `names:textList=a;b`).Flix())
}

func TestFlixGoldenLongDefaultsWrapOnePerLine(t *testing.T) {
	golden(t, "long.flix.golden", mustDoc(t, "wide",
		`alphaTitle:text=Alpha title here`, `betaTitle:text=Beta title here`, `gammaTitle:text=Gamma title here`, `deltaTitle:text=Delta title here`).Flix())
}
