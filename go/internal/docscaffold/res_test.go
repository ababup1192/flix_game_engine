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
	oneLine := "mod Res {\n    pub type alias Res = { game = GameDoc.Doc, shader = ShaderDoc.Spec }\n}\n"
	for _, src := range []string{resSample, oneLine} {
		_, _, err := AddToRes(src, mustDoc(t, "shader", "speed:float=1"))
		if err == nil || !strings.Contains(err.Error(), "既に") {
			t.Errorf("err=%v\n%s", err, src)
		}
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

// defaults を同じ mod の関数に任せる形（3D のスターター）。
const delegatingSample = `mod Res {
    pub type alias Res = {
        look = LookDoc.Doc,
        level = Level.Built
    }

    pub def defaults(hero: List[Hero.Part]): Res = withLevel(hero, Level.build())

    pub def withLevel(hero: List[Hero.Part], level: Level.Built): Res =
        { look = LookDoc.defaults(),
          level = level }

    pub def docRows(): List[DocRow.DocRow[Res]] = List#{
        DocRow.docFileRow("look", LookDoc.file(), withLook)
    }

    def withLook(look: LookDoc.Doc, res: Res): Res = { look = look | res }
}
`

func TestAddToResFollowsTheFunctionDefaultsCalls(t *testing.T) {
	got, missing, err := AddToRes(delegatingSample, mustDoc(t, "tuning", "speed:float=1"))
	if err != nil || len(missing) > 0 {
		t.Fatalf("%v %v", err, missing)
	}
	for _, want := range []string{
		"= withLevel(hero, Level.build())\n",
		"          level = level, tuning = TuningDoc.defaults() }\n",
		"{ look = look | res }",
	} {
		if !strings.Contains(got, want) {
			t.Errorf("無い: %q\n%s", want, got)
		}
	}
}

func TestAddToResReadsOneLineRecords(t *testing.T) {
	src := `mod Res {
    pub type alias Res = { look = LookDoc.Doc, box = { x = Float64 } }

    pub def defaults(b: { house = House.Built }): Res = { look = LookDoc.defaults(), box = { x = "}" |> size } }

    pub def docRows(): List[DocRow.DocRow[Res]] = List#{
        DocRow.docFileRow("look", LookDoc.file(), (d, r) -> { look = d | r })
    }
}
`
	got, missing, err := AddToRes(src, mustDoc(t, "tuning", "speed:float=1"))
	if err != nil || len(missing) > 0 {
		t.Fatalf("%v %v", err, missing)
	}
	for _, want := range []string{
		"Res = { look = LookDoc.Doc, box = { x = Float64 }, tuning = TuningDoc.Doc }\n",
		"Res = { look = LookDoc.defaults(), box = { x = \"}\" |> size }, tuning = TuningDoc.defaults() }\n",
	} {
		if !strings.Contains(got, want) {
			t.Errorf("無い: %q\n%s", want, got)
		}
	}
}

func TestAddToResStopsAtDefaultsItCannotRead(t *testing.T) {
	const call = "= withLevel(hero, Level.build())"
	const record = "        { look = LookDoc.defaults(),\n          level = level }"
	for name, src := range map[string]string{
		"呼び先が一部だけを替える": strings.Replace(delegatingSample, record, "        { look = LookDoc.defaults(),\n          level = level | base() }", 1),
		"別の mod の関数":   strings.Replace(delegatingSample, call, "= Level.res(hero)", 1),
		"自分を呼ぶ":        strings.Replace(delegatingSample, call, "= defaults(hero)", 1),
		"呼び出しの後に続きがある": strings.Replace(delegatingSample, call, "= withLevel(hero, Level.build()) |> tuned", 1),
		"1 行の一部だけを替える": strings.Replace(delegatingSample, call, "= { look = LookDoc.defaults() | base() }", 1),
	} {
		if src == delegatingSample {
			t.Fatalf("%s: 例を作れていない", name)
		}
		out, missing, err := AddToRes(src, mustDoc(t, "tuning", "speed:float=1"))
		if err != nil || out != "" || len(missing) != 1 || missing[0] != "defaults" {
			t.Errorf("%s: out=%q missing=%v err=%v", name, out, missing, err)
		}
	}
}

func TestAddToResAddsOnlyTheLinesNotWrittenYet(t *testing.T) {
	d := mustDoc(t, "tuning", "speed:float=1")
	whole, _, _ := AddToRes(delegatingSample, d)
	if again, missing, err := AddToRes(whole, d); err != nil || len(missing) > 0 || again != whole {
		t.Errorf("3 行ある Res を変えた: %v %v\n%s", missing, err, again)
	}
	typeOnly := strings.Replace(delegatingSample, "        look = LookDoc.Doc,\n", "        look = LookDoc.Doc,\n        tuning = TuningDoc.Doc,\n", 1)
	got, missing, err := AddToRes(typeOnly, d)
	if err != nil || len(missing) > 0 {
		t.Fatalf("%v %v", err, missing)
	}
	for _, line := range []string{"tuning = TuningDoc.Doc,", "tuning = TuningDoc.defaults() }", `docFileRow("tuning"`} {
		if strings.Count(got, line) != 1 {
			t.Errorf("%q が 1 つでない\n%s", line, got)
		}
	}
	comment := strings.Replace(delegatingSample, "mod Res {\n", "mod Res {\n    // tuning = TuningDoc.Doc と TuningDoc.file() は後で足す\n", 1)
	if got, _, _ := AddToRes(comment, d); strings.Count(got, "tuning = TuningDoc.Doc") != 2 {
		t.Errorf("コメントの字を、書いた行と見た\n%s", got)
	}
}
