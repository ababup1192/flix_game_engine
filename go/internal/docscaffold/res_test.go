package docscaffold

import (
	"strings"
	"testing"
)

const resSample = `mod Res {
    /// 描く元の束。
    pub type alias Res = {
        game = GameDoc.Doc,
        shader = ShaderDoc.Spec
    }

    pub def defaults(): Res =
        let (baked, key) = bake();
        { game = GameDoc.defaults(),
          shader = ShaderDoc.demoSurface() }

    pub def docRows(): List[DocRow.DocRow[Res]] = List#{
        DocRow.docFileRow("game", GameDoc.file(), (d, r) -> { game = d | r }),
        DocRow.docRow("shader", shaderPath(), load, (d, r) -> { shader = d | r })
    }

    def shaderPath(): String = "a"
}
`

func TestAddToResInsertsThreeLines(t *testing.T) {
	d := mustDoc(t, "tuning", "speed:float=1")
	got, missing, err := AddToRes(resSample, d)
	if err != nil || len(missing) > 0 {
		t.Fatalf("%v %v", err, missing)
	}
	for _, want := range []string{
		"        shader = ShaderDoc.Spec,\n        tuning = TuningDoc.Doc\n    }",
		"          shader = ShaderDoc.demoSurface(), tuning = TuningDoc.defaults() }",
		"{ shader = d | r }),\n        DocRow.docFileRow(\"tuning\", TuningDoc.file(), (d, r) -> { tuning = d | r })\n    }",
	} {
		if !strings.Contains(got, want) {
			t.Errorf("無い: %q\n%s", want, got)
		}
	}
}

func TestAddToResStopsWhenAPlaceIsMissing(t *testing.T) {
	d := mustDoc(t, "tuning", "speed:float=1")
	cases := map[string]string{
		"型の欄":      strings.Replace(resSample, "pub type alias Res = {", "pub type alias Other = {", 1),
		"defaults": strings.Replace(resSample, "pub def defaults()", "pub def start()", 1),
		"docRows":  strings.Replace(resSample, "pub def docRows()", "pub def rows()", 1),
	}
	for want, src := range cases {
		out, missing, err := AddToRes(src, d)
		if err != nil || out != "" || len(missing) != 1 || missing[0] != want {
			t.Errorf("%s: out=%q missing=%v err=%v", want, out, missing, err)
		}
	}
}

func TestAddToResRefusesAnExistingField(t *testing.T) {
	_, _, err := AddToRes(resSample, mustDoc(t, "game", "speed:float=1"))
	if err == nil || !strings.Contains(err.Error(), "既に") {
		t.Fatalf("err=%v", err)
	}
}

func TestMissingMessageNamesTheThreeLinesAndTheNextStep(t *testing.T) {
	msg := MissingMessage(mustDoc(t, "tuning", "speed:float=1"), []string{"docRows"})
	for _, want := range []string{"tuning = TuningDoc.Doc", "tuning = TuningDoc.defaults()", `DocRow.docFileRow("tuning", TuningDoc.file()`, "次の 1 手", "src/doc/TuningDoc.flix"} {
		if !strings.Contains(msg, want) {
			t.Errorf("案内に %q が無い:\n%s", want, msg)
		}
	}
}
