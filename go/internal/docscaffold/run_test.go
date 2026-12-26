package docscaffold

import (
	"os"
	"os/exec"
	"path/filepath"
	"strings"
	"testing"
)

func gameDir(t *testing.T, res string) string {
	t.Helper()
	root := t.TempDir()
	if err := os.MkdirAll(filepath.Join(root, "src", "doc"), 0o755); err != nil {
		t.Fatal(err)
	}
	if res != "" {
		if err := os.WriteFile(filepath.Join(root, "src", "Res.flix"), []byte(res), 0o644); err != nil {
			t.Fatal(err)
		}
	}
	return root
}

func run(root string, args ...string) (int, string, string) {
	var out, errOut strings.Builder
	code := Run(&out, &errOut, root, args)
	return code, out.String(), errOut.String()
}

func TestRunWritesTheDocFileAndRes(t *testing.T) {
	root := gameDir(t, resSample)
	code, out, errOut := run(root, "tuning", "speed:float=3.0[0,10]")
	if code != 0 {
		t.Fatalf("code=%d %s", code, errOut)
	}
	b, err := os.ReadFile(filepath.Join(root, "src", "doc", "TuningDoc.flix"))
	if err != nil || !strings.Contains(string(b), "mod TuningDoc") {
		t.Fatalf("%v %s", err, b)
	}
	res, _ := os.ReadFile(filepath.Join(root, "src", "Res.flix"))
	if !strings.Contains(string(res), "TuningDoc.file()") || !strings.Contains(out, "doc-schema") {
		t.Errorf("res=%s out=%s", res, out)
	}
}

func TestRunNeverOverwritesAnExistingDocFile(t *testing.T) {
	root := gameDir(t, resSample)
	path := filepath.Join(root, "src", "doc", "TuningDoc.flix")
	if err := os.WriteFile(path, []byte("手書き"), 0o644); err != nil {
		t.Fatal(err)
	}
	code, _, errOut := run(root, "tuning", "speed:float=3")
	b, _ := os.ReadFile(path)
	res, _ := os.ReadFile(filepath.Join(root, "src", "Res.flix"))
	if code == 0 || string(b) != "手書き" || string(res) != resSample || !strings.Contains(errOut, "上書きしません") {
		t.Errorf("code=%d doc=%s err=%s", code, b, errOut)
	}
}

func TestRunWritesNothingWhenResHasNoPlace(t *testing.T) {
	for name, res := range map[string]string{
		"Res が無い":     "",
		"docRows が無い": strings.Replace(resSample, "pub def docRows()", "pub def rows()", 1),
	} {
		root := gameDir(t, res)
		code, out, _ := run(root, "tuning", "speed:float=3")
		_, statErr := os.Stat(filepath.Join(root, "src", "doc", "TuningDoc.flix"))
		if code != 1 || statErr == nil || !strings.Contains(out, "次の 1 手") {
			t.Errorf("%s: code=%d statErr=%v out=%s", name, code, statErr, out)
		}
		if res != "" {
			if b, _ := os.ReadFile(filepath.Join(root, "src", "Res.flix")); string(b) != res {
				t.Errorf("%s: Res を書き換えた", name)
			}
		}
	}
}

func TestRunFinishesAfterTheThreeLinesAreAddedByHand(t *testing.T) {
	unreadable := strings.Replace(resSample, "          shader = ShaderDoc.demoSurface() }", "          shader = ShaderDoc.demoSurface()\n        }", 1)
	root := gameDir(t, unreadable)
	if code, _, _ := run(root, "tuning", "speed:float=3"); code != 1 {
		t.Fatalf("読めない形なのに code=%d", code)
	}
	byHand := strings.NewReplacer(
		"        shader = ShaderDoc.Spec\n", "        shader = ShaderDoc.Spec,\n        tuning = TuningDoc.Doc\n",
		"ShaderDoc.demoSurface()\n", "ShaderDoc.demoSurface(),\n          tuning = TuningDoc.defaults()\n",
		"{ shader = d | r })\n", "{ shader = d | r }),\n        DocRow.docFileRow(\"tuning\", TuningDoc.file(), (d, r) -> { tuning = d | r })\n",
	).Replace(unreadable)
	path := filepath.Join(root, "src", "Res.flix")
	if err := os.WriteFile(path, []byte(byHand), 0o644); err != nil {
		t.Fatal(err)
	}
	code, out, errOut := run(root, "tuning", "speed:float=3")
	res, _ := os.ReadFile(path)
	_, statErr := os.Stat(filepath.Join(root, "src", "doc", "TuningDoc.flix"))
	if code != 0 || statErr != nil || string(res) != byHand || !strings.Contains(out, "変えていません") {
		t.Errorf("code=%d statErr=%v out=%s err=%s\n%s", code, statErr, out, errOut, res)
	}
}

func TestRunRefusesAModDeclaredInAnotherFile(t *testing.T) {
	root := gameDir(t, resSample)
	if err := os.WriteFile(filepath.Join(root, "src", "Tuning.flix"), []byte("mod TuningDoc {\n}\n"), 0o644); err != nil {
		t.Fatal(err)
	}
	code, _, errOut := run(root, "tuning", "speed:float=3")
	if _, err := os.Stat(filepath.Join(root, "src", "doc", "TuningDoc.flix")); code != 1 || err == nil || !strings.Contains(errOut, "src/Tuning.flix") {
		t.Errorf("code=%d err=%s", code, errOut)
	}
}

func TestRunStopsOnABadFieldBeforeWriting(t *testing.T) {
	root := gameDir(t, resSample)
	code, _, errOut := run(root, "tuning", "speed:float=99[0,10]")
	if code != 2 || !strings.Contains(errOut, "範囲") {
		t.Errorf("code=%d err=%s", code, errOut)
	}
	if _, err := os.Stat(filepath.Join(root, "src", "doc", "TuningDoc.flix")); err == nil {
		t.Error("書いてしまった")
	}
}

func TestRunRejectsBadNames(t *testing.T) {
	for _, name := range []string{"GameDoc", "my-doc", "type", "1a"} {
		if code, _, _ := run(gameDir(t, resSample), name, "a:int"); code != 2 {
			t.Errorf("%s: code=%d", name, code)
		}
	}
}

func TestInferPrefixTakesTheMostCommon(t *testing.T) {
	root := gameDir(t, "")
	for f, p := range map[string]string{"AaDoc": "mygame.aa", "BbDoc": "mygame.bb", "CcDoc": "player.cc"} {
		body := `{ doc = "assets/` + p + `.json", schema = "x" }`
		if err := os.WriteFile(filepath.Join(root, "src", "doc", f+".flix"), []byte(body), 0o644); err != nil {
			t.Fatal(err)
		}
	}
	if got := inferPrefix(root); got != "mygame" {
		t.Errorf("got %s", got)
	}
	if got := inferPrefix(gameDir(t, "")); got != "mygame" {
		t.Errorf("既定 %s", got)
	}
}

// 生成した .flix が型検査を通るか（雛形の写しへ doc new して ../../bin/fge check。java を起こすので DOC_SCAFFOLD_CHECK=1 の時だけ）。
//
// WhyNot: 写しを一時フォルダへ置かない。雛形の engine は木の bin/fge が templates/<名前>/ の位置から見つけるので、同じ深さに置く。
func TestGeneratedFlixTypeChecks(t *testing.T) {
	if os.Getenv("DOC_SCAFFOLD_CHECK") != "1" {
		t.Skip("DOC_SCAFFOLD_CHECK=1 で流す（java を使う）")
	}
	repo, _ := filepath.Abs("../../..")
	game := filepath.Join(repo, "templates", "_doc-scaffold-check")
	os.RemoveAll(game)
	t.Cleanup(func() { os.RemoveAll(game) })
	if out, err := exec.Command("cp", "-R", filepath.Join(repo, "templates", "game-starter"), game).CombinedOutput(); err != nil {
		t.Fatalf("%v %s", err, out)
	}
	code, out, errOut := run(game, "tuning",
		`title:text=My Game@題`, `names:textList=a;b`, `speed:float=3.0[0,10]@速さ`, `lives:int=3[1,9]`, `debug:bool`,
		`tint:hex=#88c070`, `gain:rgb=1.05,0.99,0.9[0,4]`, `at:vec2=1.5,-2[-9,9]`)
	if code != 0 {
		t.Fatalf("doc new: %d %s %s", code, out, errOut)
	}
	cmd := exec.Command(filepath.Join(repo, "bin", "fge"), "check")
	cmd.Dir = game
	if b, err := cmd.CombinedOutput(); err != nil {
		t.Fatalf("check が落ちた: %v\n%s", err, b)
	}
}
