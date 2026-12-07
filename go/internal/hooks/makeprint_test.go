package hooks

import (
	"encoding/json"
	"os"
	"path/filepath"
	"strings"
	"testing"
)

const makePrintRule = `{"message": "止めました。{engine}", "engineNote": "場所は {engine}（{file}）。"}`

func makePrintRoot(t *testing.T) string {
	t.Helper()
	return makePrintRootWith(t, makePrintRule)
}

func makePrintRootWith(t *testing.T, rule string) string {
	t.Helper()
	root := nudgeRoot(t)
	path := filepath.Join(root, RulesPath)
	data, _ := os.ReadFile(path)
	var js map[string]json.RawMessage
	if err := json.Unmarshal(data, &js); err != nil {
		t.Fatal(err)
	}
	js["makePrint"] = json.RawMessage(rule)
	out, _ := json.Marshal(js)
	os.WriteFile(path, out, 0o644)
	return root
}

func runMakePrint(t *testing.T, root, game, cmd string) (bool, string) {
	t.Helper()
	_, transcript := firstFixture(t)
	return runStarter(t, root, game, transcript, cmd)
}

func makeGame(t *testing.T, files map[string]string) string {
	t.Helper()
	game, _ := firstFixture(t)
	for n, c := range files {
		os.WriteFile(filepath.Join(game, n), []byte(c), 0o644)
	}
	return game
}

func TestMakePrintDeniesPlainDashP(t *testing.T) {
	game := makeGame(t, nil)
	if deny, _ := runMakePrint(t, makePrintRoot(t), game, "make -s -p 2>/dev/null | grep -E '^ENGINE :?='"); !deny {
		t.Error("make -p は止めるはず")
	}
}

func TestMakePrintDeniesLongFlag(t *testing.T) {
	if deny, _ := runMakePrint(t, makePrintRoot(t), makeGame(t, nil), "make --print-data-base"); !deny {
		t.Error("--print-data-base は止めるはず")
	}
}

func TestMakePrintDeniesBundledShortFlags(t *testing.T) {
	if deny, _ := runMakePrint(t, makePrintRoot(t), makeGame(t, nil), "make -sp"); !deny {
		t.Error("-sp は止めるはず")
	}
}

func TestMakePrintReasonNamesEngineFromLocalMk(t *testing.T) {
	game := makeGame(t, map[string]string{"local.mk": "ENGINE := /opt/engine\n", "Makefile": "ENGINE ?= ../x\n"})
	_, reason := runMakePrint(t, makePrintRoot(t), game, "make -p")
	if !strings.Contains(reason, "/opt/engine（local.mk）") {
		t.Errorf("local.mk の ENGINE が理由に入るはず: %s", reason)
	}
}

func TestMakePrintReasonFallsBackToMakefile(t *testing.T) {
	game := makeGame(t, map[string]string{"Makefile": "ENGINE ?= /opt/mk\n"})
	_, reason := runMakePrint(t, makePrintRoot(t), game, "make -p")
	if !strings.Contains(reason, "/opt/mk（Makefile）") {
		t.Errorf("Makefile の ENGINE が理由に入るはず: %s", reason)
	}
}

func TestMakePrintReasonOmitsLocationWithoutEngineLine(t *testing.T) {
	_, reason := runMakePrint(t, makePrintRoot(t), makeGame(t, nil), "make -p")
	if reason != "止めました。" {
		t.Errorf("場所の文は省くはず: %q", reason)
	}
}

func TestMakePrintReasonOmitsMakefileExpression(t *testing.T) {
	game := makeGame(t, map[string]string{"Makefile": "ENGINE ?= $(if $(a),b,c)\n"})
	_, reason := runMakePrint(t, makePrintRoot(t), game, "make -p")
	if strings.Contains(reason, "$(") {
		t.Errorf("式は場所として見せないはず: %s", reason)
	}
}

func TestMakePrintFindsEngineAfterCd(t *testing.T) {
	game := makeGame(t, map[string]string{"local.mk": "ENGINE = /opt/cd\n"})
	_, reason := runMakePrint(t, makePrintRoot(t), t.TempDir(), "cd "+game+" && make -p")
	if !strings.Contains(reason, "/opt/cd") {
		t.Errorf("cd の先の local.mk を読むはず: %s", reason)
	}
}

func TestMakePrintLetsDryRunThrough(t *testing.T) {
	if deny, _ := runMakePrint(t, makePrintRoot(t), makeGame(t, nil), "make -n -p"); deny {
		t.Error("-n 付きは通すはず")
	}
}

func TestMakePrintLetsBundledDryRunThrough(t *testing.T) {
	if deny, _ := runMakePrint(t, makePrintRoot(t), makeGame(t, nil), "make -np"); deny {
		t.Error("-np は通すはず")
	}
}

func TestMakePrintLetsQuestionThrough(t *testing.T) {
	if deny, _ := runMakePrint(t, makePrintRoot(t), makeGame(t, nil), "make --question -p"); deny {
		t.Error("--question 付きは通すはず")
	}
}

func TestMakePrintLetsDevNullMakefileThrough(t *testing.T) {
	if deny, _ := runMakePrint(t, makePrintRoot(t), makeGame(t, nil), "make -p -f /dev/null"); deny {
		t.Error("-f /dev/null は通すはず")
	}
}

func TestMakePrintLetsMkdirDashPThrough(t *testing.T) {
	if deny, _ := runMakePrint(t, makePrintRoot(t), makeGame(t, nil), "mkdir -p build/x"); deny {
		t.Error("make 以外の -p は通すはず")
	}
}

func TestMakePrintLetsPlainMakeThrough(t *testing.T) {
	if deny, _ := runMakePrint(t, makePrintRoot(t), makeGame(t, nil), "make test"); deny {
		t.Error("-p の無い make は通すはず")
	}
}

func TestMakePrintLetsJobsOptionThrough(t *testing.T) {
	if deny, _ := runMakePrint(t, makePrintRoot(t), makeGame(t, nil), "make -j 4 test"); deny {
		t.Error("-j 4 は -p ではない")
	}
}

func TestMakePrintDoesNothingWithoutRule(t *testing.T) {
	if deny, _ := runMakePrint(t, makePrintRootWith(t, "null"), makeGame(t, nil), "make -p"); deny {
		t.Error("設定が無ければ何もしないはず")
	}
}
