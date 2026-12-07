package precommit

import (
	"encoding/json"
	"os"
	"path/filepath"
	"strconv"
	"strings"
	"testing"
)

// fakeFgeOutput は決まった本文を出して決まった終了コードで終わる bin/fge の代わりを置く。
func fakeFgeOutput(t *testing.T, body string, code int) string {
	t.Helper()
	dir := t.TempDir()
	writeFile(t, dir, "body.txt", body)
	p := filepath.Join(dir, "fge")
	script := "#!/bin/sh\ncat " + filepath.Join(dir, "body.txt") + "\nexit " + strconv.Itoa(code) + "\n"
	if err := os.WriteFile(p, []byte(script), 0o755); err != nil {
		t.Fatal(err)
	}
	return p
}

const flixlintStop = "flixlint facts: stage=resolved files=27\n" +
	"src/World.flix:139: pub-no-caller: unusedThing: has no caller outside its module\n" +
	"    pub を外すか消す\n" +
	"    fix it, or add allowIn\n" +
	"src/Game.flix:10: test-calc: 期待値が本体の写し\n" +
	"    Doc の既定値で書く\n" +
	"src/Game.flix:20: pub-no-caller: other: has no caller outside its module\n" +
	"    pub を外すか消す\n"

func TestPassingChecksOutputGoesToLogNotScreen(t *testing.T) {
	root := fakeRepo(t)
	lints := okLints(t)
	lints["ui-overflow"] = func(out, errOut *strings.Builder, args []string) int {
		out.WriteString("[lint-ui-overflow] OK\n")
		return 0
	}
	parent, child, _, code := gateRun(t, root, []string{"--files", "a.ui.json"}, lints, nil)
	if code != 0 || child != "" {
		t.Fatalf("通る検査の本文が画面に出ている: code=%d child=%q", code, child)
	}
	if !strings.Contains(parent, "止めなかった検査 1 本・1 行の出力は build/precommit.log") {
		t.Errorf("回した件数の 1 行が無い: %q", parent)
	}
	if !strings.Contains(precommitLog(t, root), "[lint-ui-overflow] OK") {
		t.Errorf("通った検査の本文が log に無い")
	}
}

func TestStoppedBodyIsInTailBlockAndPassedBodyIsNot(t *testing.T) {
	root := fakeRepo(t)
	lints := okLints(t)
	lints["view"] = func(out, errOut *strings.Builder, args []string) int {
		out.WriteString("[lint-view] OK 雑音\n")
		return 0
	}
	lints["ui-overflow"] = func(out, errOut *strings.Builder, args []string) int {
		out.WriteString("はみ出す 1\nはみ出す 2\n")
		return 1
	}
	parent, child, _, code := gateRun(t, root, []string{"--files", "a.ui.json", "a.flix"}, lints, nil)
	if code != 1 {
		t.Fatalf("止まるはずが code=%d", code)
	}
	if !strings.Contains(child, "はみ出す 1\nはみ出す 2\n") || strings.Contains(child, "雑音") {
		t.Errorf("塊に止めた本文だけが入っていない: %q", child)
	}
	if !strings.Contains(precommitLog(t, root), "雑音") || !strings.HasSuffix(parent, "再コミット\n") {
		t.Errorf("通った本文は log へ・最後は止めた知らせ: log=%q parent=%q", precommitLog(t, root), parent)
	}
}

func TestJargonWarningsGoToLogWhenJargonStops(t *testing.T) {
	root := fakeRepo(t)
	lints := okLints(t)
	lints["jargon"] = func(out, errOut *strings.Builder, args []string) int {
		out.WriteString("  a.md:3: 「X」→ Y (y)\n      excerpt\n  注意 a.md:5: 「Z」→ W (w)\n      excerpt2\n" +
			"[lint-jargon] 独自語 1 件。直す\n[lint-jargon] 注意 1 件 (止めません): Z\n")
		return 1
	}
	_, child, _, code := gateRun(t, root, []string{"--files", "a.md"}, lints, nil)
	if code != 1 || !strings.Contains(child, "独自語 1 件") || strings.Contains(child, "注意") {
		t.Errorf("止めない注意が塊に混ざっている: code=%d child=%q", code, child)
	}
	if log := precommitLog(t, root); !strings.Contains(log, "注意 a.md:5") || !strings.Contains(log, "excerpt2") {
		t.Errorf("止めない注意が log に無い: %q", log)
	}
}

func TestFlixlintStopKeepsAllLinesAndCountsByRule(t *testing.T) {
	root := fakeRepo(t)
	writeFile(t, root, "project.json", `{"precommit": ["lint-flixlint"]}`)
	fge := fakeFgeOutput(t, flixlintStop, 1)
	var parent, child, childErr strings.Builder
	code, err := Run(&parent, Options{Root: root, Args: []string{"--files", "a.txt"}, Stdout: &child, Stderr: &childErr, Lints: okLints(t), Fge: fge})
	if err != nil || code != 1 {
		t.Fatalf("止まるはずが code=%d err=%v", code, err)
	}
	for _, want := range []string{"規則ごと: pub-no-caller 2 件 / test-calc 1 件", "fix it, or add allowIn", "src/Game.flix:20: pub-no-caller"} {
		if !strings.Contains(child.String(), want) {
			t.Errorf("塊に %q が無い: %q", want, child.String())
		}
	}
	if strings.Contains(child.String(), "flixlint facts") || !strings.Contains(precommitLog(t, root), "flixlint facts") {
		t.Errorf("flixlint facts の雑音は log へ回る: child=%q", child.String())
	}
}

func TestJSONStopsAreCheckShapedItems(t *testing.T) {
	root := fakeRepo(t)
	writeFile(t, root, "project.json", `{"precommit": ["lint-flixlint"]}`)
	fge := fakeFgeOutput(t, flixlintStop, 1)
	var parent, child, childErr strings.Builder
	code, err := Run(&parent, Options{Root: root, Args: []string{"--files", "a.txt"}, Stdout: &child, Stderr: &childErr, Lints: okLints(t), Fge: fge, JSON: true})
	if err != nil || code != 1 {
		t.Fatalf("code=%d err=%v", code, err)
	}
	var items []struct {
		Where struct {
			File string
			Line int
		}
		Fix struct{ Hint string }
		Msg string
	}
	if err := json.Unmarshal([]byte(child.String()), &items); err != nil || len(items) != 3 {
		t.Fatalf("JSON が 3 件の配列でない: %v %q", err, child.String())
	}
	if items[0].Where.File != "src/World.flix" || items[0].Where.Line != 139 || items[0].Fix.Hint != "pub を外すか消す" || !strings.HasPrefix(items[0].Msg, "pub-no-caller:") {
		t.Errorf("1 件目の形が違う: %+v", items[0])
	}
	if parent.Len() != 0 || !strings.Contains(childErr.String(), "止めました") {
		t.Errorf("人向けの文は stderr へ: parent=%q err=%q", parent.String(), childErr.String())
	}
}

func TestExitCodeIsUnchangedByWhereOutputGoes(t *testing.T) {
	root := fakeRepo(t)
	lints := okLints(t)
	lints["ui-overflow"] = func(out, errOut *strings.Builder, args []string) int { return 1 }
	if _, _, _, code := gateRun(t, root, []string{"--files", "a.ui.json"}, lints, nil); code != 1 {
		t.Errorf("本文が空でも終了コード 1 は止める: code=%d", code)
	}
}
