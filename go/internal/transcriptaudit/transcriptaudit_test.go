package transcriptaudit

import (
	"encoding/json"
	"path/filepath"
	"strings"
	"testing"
	"time"
)

func analyzeFixture(t *testing.T) Report {
	t.Helper()
	rep, err := Analyze(filepath.Join("testdata", "s1.jsonl"), []time.Duration{10 * time.Minute, 22 * time.Minute})
	if err != nil {
		t.Fatal(err)
	}
	return rep
}

func TestTokensCountEachResponseOnce(t *testing.T) {
	rep := analyzeFixture(t)
	if rep.Responses != 10 {
		t.Errorf("親の応答は 10（同じ id の行は 1 回）: got %d", rep.Responses)
	}
	if rep.SubResponses != 2 {
		t.Errorf("サブエージェントの応答は 2: got %d", rep.SubResponses)
	}
	if got, want := rep.SubTokens.All(), 1+100+1+200; got != want {
		t.Errorf("サブの入力: got %d want %d", got, want)
	}
}

func TestInputCutoffsAndContextAfterFiveCalls(t *testing.T) {
	rep := analyzeFixture(t)
	if got, want := rep.Cutoffs[0].Input, 1010+2010+3010+4010+5010; got != want {
		t.Errorf("@10 分: got %d want %d", got, want)
	}
	if got := rep.ContextAfter5; got != 6010 {
		t.Errorf("5 回の呼び出しの後の最初の応答の文脈: got %d want 6010", got)
	}
}

func TestLargeResultNamesTheFile(t *testing.T) {
	rep := analyzeFixture(t)
	if len(rep.LargeResults) != 1 {
		t.Fatalf("大きな結果は 1 つ: %+v", rep.LargeResults)
	}
	if l := rep.LargeResults[0]; l.Tool != "Read" || l.Target != "src/Big.flix" {
		t.Errorf("大きな結果の中身: %+v", l)
	}
}

func TestFlixWholeReadsAcrossParentAndSubagent(t *testing.T) {
	rep := analyzeFixture(t)
	if len(rep.FlixReads) != 3 {
		t.Fatalf("丸読みは Read・cat・サブの cat の 3 回: %+v", rep.FlixReads)
	}
	if rep.FlixHugeReads != 1 {
		t.Errorf("300 行超は Big.flix の 1 回: got %d", rep.FlixHugeReads)
	}
}

func TestRefactorShareDenominator(t *testing.T) {
	rep := analyzeFixture(t)
	if rep.RefactorCalls != 1 || rep.RefactorIn10Minutes != 1 {
		t.Errorf("refactor: %d・10 分以内 %d", rep.RefactorCalls, rep.RefactorIn10Minutes)
	}
	if rep.GrepSearches != 1 || rep.BashFlixReads != 2 {
		t.Errorf("grep %d・Bash の .flix 読み %d", rep.GrepSearches, rep.BashFlixReads)
	}
	if rep.RefactorShare != 0.25 {
		t.Errorf("比は 1 / (1+1+2): got %v", rep.RefactorShare)
	}
}

func TestDocLookupsAndWholeReads(t *testing.T) {
	rep := analyzeFixture(t)
	if rep.DocLookups["guide"] != 1 || rep.DocWholeReads != 1 {
		t.Errorf("guide %d・文書の丸読み %d", rep.DocLookups["guide"], rep.DocWholeReads)
	}
}

func TestHookMarksAndDocHoles(t *testing.T) {
	rep := analyzeFixture(t)
	if rep.HookMarks["索引の答え"] != 1 {
		t.Errorf("マーカー: %v", rep.HookMarks)
	}
	if len(rep.UndefinedNames) != 1 || rep.UndefinedNames[0] != "Foo.bar" {
		t.Errorf("色の指定が付いていても名前を読む: %v", rep.UndefinedNames)
	}
	if rep.FellBackLines != 1 {
		t.Errorf("既定値で読んだ行: %d", rep.FellBackLines)
	}
}

func TestTimeSplit(t *testing.T) {
	rep := analyzeFixture(t)
	if rep.Minutes.SubagentWait != 19.8 {
		t.Errorf("Agent を呼んで返るまでの 10 分と、終わりの知らせ（task-notification）の直前の約 9.8 分はサブエージェント待ち: %+v", rep.Minutes)
	}
	if rep.Minutes.Human != 9 {
		t.Errorf("人の発言は /clear の出力の次（31 分）から 40 分までの 9 分だけ（注入された text は人の待ちにしない）: %+v", rep.Minutes)
	}
	if len(rep.LongTools) != 1 || rep.LongTools[0].Tool != "Bash" || rep.LongTools[0].Minutes != 7 {
		t.Errorf("5 分を超えた道具は Bash 7 分だけ（Agent は並べない）: %+v", rep.LongTools)
	}
	if rep.Minutes.Unknown != 0 {
		t.Errorf("不明は 0: %+v", rep.Minutes)
	}
}

func TestCountsHumanTextsAndErrors(t *testing.T) {
	rep := analyzeFixture(t)
	if rep.HumanTexts != 2 {
		t.Errorf("人の発言（道具の結果を除く）: %d", rep.HumanTexts)
	}
	if rep.ToolErrors != 1 {
		t.Errorf("道具の誤り: %d", rep.ToolErrors)
	}
}

func TestFindSessionsByMarker(t *testing.T) {
	root := t.TempDir()
	// FindSessions は <projects>/<project>/*.jsonl の形を読む。
	proj := filepath.Join(root, "p")
	copyFile(t, filepath.Join("testdata", "s1.jsonl"), filepath.Join(proj, "s1.jsonl"))
	copyFile(t, filepath.Join("testdata", "other.jsonl"), filepath.Join(proj, "other.jsonl"))
	hits := FindSessions(root, "ENGINE_COMPARE=test")
	if len(hits) != 1 || filepath.Base(hits[0]) != "s1.jsonl" {
		t.Errorf("最初の依頼に字を含む記録だけ: %v", hits)
	}
}

func TestRunJSONAndText(t *testing.T) {
	var out, errOut strings.Builder
	code, err := Run(&out, &errOut, []string{filepath.Join("testdata", "s1.jsonl"), "--json"})
	if err != nil || code != 0 {
		t.Fatalf("code %d err %v", code, err)
	}
	var reps []Report
	if err := json.Unmarshal([]byte(out.String()), &reps); err != nil || len(reps) != 1 {
		t.Fatalf("JSON が読めない: %v\n%s", err, out.String())
	}
	out.Reset()
	if code, err := Run(&out, &errOut, []string{filepath.Join("testdata", "s1.jsonl")}); err != nil || code != 0 {
		t.Fatalf("code %d err %v", code, err)
	}
	if !strings.Contains(out.String(), "refactor の比 25%") {
		t.Errorf("本文に比が出る:\n%s", out.String())
	}
}

func TestRunWithoutInputFails(t *testing.T) {
	var out, errOut strings.Builder
	if code, err := Run(&out, &errOut, nil); err == nil || code == 0 {
		t.Errorf("入力が無ければ誤り: code %d err %v", code, err)
	}
}
