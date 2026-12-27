package catalog

// 何を守るか: 新しく作ったゲームでは、入口・名前・説明の書き直し・値と場面の載せ忘れが止まること。
// 前の版で作ったゲームと、まだ手を入れていないゲームは止まらないこと。中身が同じなら、時刻が新しいだけで古いと言わないこと。

import (
	"os"
	"path/filepath"
	"strings"
	"testing"
	"time"
)

const withTask = `{ "tasks": { "catalog": { "entry": "Court.through" } }, "designWidth": 1000,`

// newGame は、必ず作る決まりのある版で作り、手を入れた後のゲーム。
func newGame(t *testing.T, edits ...[3]string) string {
	t.Helper()
	root := game(t, append([][3]string{{"project.json", `{ "designWidth": 1000,`, withTask}}, edits...)...)
	put(t, root, "flix.toml", "")
	put(t, root, ".plugin-baseline.json", `{"CatalogInitial": "作った時の指紋"}`)
	return root
}

// listed は、載せ忘れの残りを全部載せる編集。
var listed = [3]string{File, `"from": "computed"`, `"from": "doc", "path": "assets/a.game.json", "key": "foes.slime.hp"`}

func gateSays(t *testing.T, root string) string {
	t.Helper()
	if err := Gate(root); err != nil {
		return err.Error()
	}
	return ""
}

func TestCommitStopsWithoutACatalog(t *testing.T) {
	for name, c := range map[string]struct {
		edit [3]string
		want string
	}{
		"入口が無い":    {[3]string{"project.json", `"catalog":`, `"other":`}, "project.json tasks に catalog の入口が無い"},
		"入口の関数が無い": {[3]string{"project.json", "Court.through", "Court.throuh"}, "入口 Court.throuh が src に無い"},
		"名前が無い":    {[3]string{"src/Move.flix", "instance GameCatalog.Entry[Kind]", "instance Other[Kind]"}, "名前の enum（instance GameCatalog.Entry）が 1 つも無い"},
		"説明がスターター": {[3]string{"src/Move.flix", `"走る。"`, `"スターターの見本。走る。"`}, "src/Move.flix:"},
	} {
		if got := gateSays(t, newGame(t, c.edit)); !strings.Contains(got, c.want) {
			t.Errorf("%s: %q", name, got)
		}
	}
}

func TestCommitPassesWithACatalog(t *testing.T) {
	if got := gateSays(t, newGame(t, [3]string{"src/Move.flix", "// GameCatalog", "// スターターの見本 GameCatalog"})); got != "" {
		t.Fatal(got)
	}
}

func TestGamesMadeBeforeTheRuleAreNotStopped(t *testing.T) {
	root := newGame(t, [3]string{"project.json", `"catalog":`, `"other":`})
	put(t, root, ".plugin-baseline.json", `{"BgmInitial": "作った時の指紋"}`)
	if got := gateSays(t, root); got != "" {
		t.Error(got)
	}
	var out, errOut strings.Builder
	if code, err := CheckLint(&out, &errOut, root); code != 0 || err != nil || out.String()+errOut.String() != "" {
		t.Errorf("code=%d err=%v %s%s", code, err, out.String(), errOut.String())
	}
}

func TestForgottenValuesStopOnlyWhereTheCatalogIsRequired(t *testing.T) {
	for name, c := range map[string]struct {
		edits [][3]string
		want  string
	}{
		"表の行":      {nil, "どの項目にも出てこない値 1 個: foes.slime"},
		"数":        {[][3]string{listed, {"assets/game.schema.json", `"type": "text", "label": "案内"`, `"type": "int", "label": "案内"`}, {"assets/a.game.json", `"speed"`, `"hint": 3, "speed"`}}, "どの項目にも出てこない値 1 個: hint"},
		"場面":       {[][3]string{listed, {File, `["main"]`, `["main", "quit"]`}}, "使われていない場面: quit"},
		"名前の無い描画物": {[][3]string{listed, {File, `"misplaced": []`, `"misplaced": [], "outside": 4`}}, "名前つきの列に入っていない描画物がある: 戦闘画面 4"},
	} {
		if code, _, errOut := check(t, newGame(t, c.edits...)); code != 1 || !strings.Contains(errOut, c.want) {
			t.Errorf("%s: code=%d %s", name, code, errOut)
		}
		if code, _, errOut := check(t, game(t, c.edits...)); code != 0 {
			t.Errorf("%s: 前からのゲームが止まる: %s", name, errOut)
		}
	}
}

func TestTextsAndColoursNeedNotBeListed(t *testing.T) {
	if code, _, errOut := check(t, newGame(t, listed)); code != 0 {
		t.Fatal(errOut)
	}
}

func TestSameContentIsNotStale(t *testing.T) {
	root := game(t)
	in, err := currentInputs(root)
	if err != nil {
		t.Fatal(err)
	}
	if err := in.save(root); err != nil {
		t.Fatal(err)
	}
	p := filepath.Join(root, "src", "Court.flix")
	later := time.Now().Add(time.Hour)
	if err := os.Chtimes(p, later, later); err != nil {
		t.Fatal(err)
	}
	if code, _, errOut := check(t, root); code != 0 {
		t.Fatalf("中身が同じなのに止まる: %s", errOut)
	}
	put(t, root, "src/Court.flix", courtSrc+"// 直した\n")
	if err := os.Chtimes(p, later, later); err != nil {
		t.Fatal(err)
	}
	if code, _, errOut := check(t, root); code != 1 || !strings.Contains(errOut, "src/Court.flix より古い") {
		t.Fatalf("code=%d %s", code, errOut)
	}
}

func TestSoundsDoNotMakeTheBookStale(t *testing.T) {
	root := game(t)
	put(t, root, "assets/sfx/hit.wav", "RIFF")
	later := time.Now().Add(time.Hour)
	if err := os.Chtimes(filepath.Join(root, "assets", "sfx", "hit.wav"), later, later); err != nil {
		t.Fatal(err)
	}
	if code, _, errOut := check(t, root); code != 0 {
		t.Fatal(errOut)
	}
}

func TestRegisteredDocThatDoesNotExistYetIsNotAsked(t *testing.T) {
	root := newGame(t, listed, [3]string{"project.json", `] } }`, `, { "id": "stage", "pattern": "assets/*.stage.json", "schema": "assets/stage.schema.json" }] } }`})
	put(t, root, "assets/stage.schema.json", `{ "sections": { "size": { "type": "int" } } }`)
	past := time.Now().Add(-2 * time.Hour)
	if err := os.Chtimes(filepath.Join(root, "assets", "stage.schema.json"), past, past); err != nil {
		t.Fatal(err)
	}
	if code, _, errOut := check(t, root); code != 0 {
		t.Fatal(errOut)
	}
}

func TestFilesEditedWhileDrawingAreNotRemembered(t *testing.T) {
	root := game(t)
	in, err := currentInputs(root)
	if err != nil {
		t.Fatal(err)
	}
	put(t, root, "src/Court.flix", courtSrc+"// 直した\n")
	kept := in.stillSame(root)
	if kept["src/Court.flix"] != "" || kept["src/Move.flix"] == "" {
		t.Fatal(kept)
	}
}
