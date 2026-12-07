package explainerror

import (
	"fmt"
	"os"
	"path/filepath"
	"strings"
	"testing"
)

// test の失敗の実ログ（testdata/test-*.log）。パスは /Users/me/game に直してある。
//   - test-fail-1.log: ベンチ f1 の実ログ（1 件落ちた。Doc の schema が spec と違う）
//   - test-fail-2.log: 雛形 2D の写しで 2 件落とした実ログ
//   - test-compile-error.log: 雛形 2D の写しの test に未使用の変数を足した実ログ（Redundancy Error）
func readTestLog(t *testing.T, name string) string {
	t.Helper()
	data, err := os.ReadFile(filepath.Join("testdata", name))
	if err != nil {
		t.Fatal(err)
	}
	return string(data)
}

func testOpts() Options {
	return Options{Status: 1, HasStatus: true, LogPath: ".test-logs/test.log", Verb: VerbTest, Cwd: "/Users/me/game"}
}

func testLines(s string) []string { return strings.Split(s, "\n") }

// 進行の行（FAIL 名前 (文)）と詳しいブロックを持つ合成ログ。fails は {名前, 文, ブロックの有無}。
type fakeFail struct {
	name, msg string
	block     bool
}

func fakeTestLog(passed int, fails []fakeFail, colored bool) string {
	esc := func(s string) string {
		if colored {
			return "\x1b[38;2;232;111;102m" + s + "\x1b[0m"
		}
		return s
	}
	var b strings.Builder
	b.WriteString("Resolving Flix dependencies...\nAssertion failed: expected `a`, but got `b`\nRunning 10 tests...\n\n")
	for _, f := range fails {
		fmt.Fprintf(&b, "   TEST  %s\r   %s  %s (%s)\n", f.name, esc("FAIL"), f.name, f.msg)
	}
	b.WriteString("\n--------------------\n\n")
	for _, f := range fails {
		if !f.block {
			continue
		}
		fmt.Fprintf(&b, "   FAIL  %s\n         /Users/me/game/test/%s.flix:7\n    %s\n    java.lang.AssertionError: %s\n    \tat X.y(X.flix:1)\n\n", f.name, strings.Split(f.name, ".")[0], f.msg, f.msg)
	}
	fmt.Fprintf(&b, "--------------------\n\nPassed: %s, Failed: %s. Skipped: 0. Elapsed: 1ms.\nTester Error\nmake: *** [test] Error 1\n", esc(fmt.Sprint(passed)), esc(fmt.Sprint(len(fails))))
	return b.String()
}

// 失敗 1 件の実ログ → 名前・file:行・期待と実際が出て、スタックと 2 度目の java.lang.AssertionError は出ない。
func TestSummarizeTestOneRealFailure(t *testing.T) {
	got := SummarizeTest(load(t), readTestLog(t, "test-fail-1.log"), testOpts())
	mustContain(t, got, "[test] NG 1 件（Passed 61・Failed 1）", "TestDocs.testShippedDocsMatchTheirSpec  test/TestDocs.flix:8",
		"期待 `Nil` / 実際 `assets/game.schema.json: schema が spec と違う（欄 firePower）— DocSpec.writeSchemas で書き直す :: Nil`")
	for _, no := range []string{"java.lang.AssertionError", "\tat ", "    at ", "Tester Error"} {
		if strings.Contains(got, no) {
			t.Errorf("%q は出さない:\n%s", no, got)
		}
	}
}

// 実ログの失敗 2 件 → 2 件とも名前・場所・期待と実際が出て、見出しの件数が 2。
func TestSummarizeTestTwoRealFailures(t *testing.T) {
	got := SummarizeTest(load(t), readTestLog(t, "test-fail-2.log"), testOpts())
	mustContain(t, got, "[test] NG 2 件（Passed 28・Failed 2）",
		"TestHero.testScratchOneFails  test/TestHero.flix:26", "期待 `9` / 実際 `6`",
		"TestHero.testScratchTwoFails  test/TestHero.flix:30", "期待 `left` / 実際 `right`")
	lines := testLines(got)
	if !strings.HasPrefix(lines[len(lines)-1], "→ 次の test の前に 2 件を全部直す") {
		t.Errorf("最後の行が「全部直す」でない:\n%s", got)
	}
}

// 実行前の標準エラーの Assertion failed・Tester Error・make: *** は件に数えない。
func TestSummarizeTestIgnoresNoise(t *testing.T) {
	got := SummarizeTest(load(t), readTestLog(t, "test-fail-2.log"), testOpts())
	if strings.Count(got, "TestHero.testScratch") != 2 || strings.Contains(got, "Tester Error") || strings.Contains(got, "make:") {
		t.Errorf("名前の無い行を数えている:\n%s", got)
	}
	noisy := fakeTestLog(5, []fakeFail{{"TestA.a", "Assertion failed: expected `1`, but got `2`", true}}, false)
	if got := SummarizeTest(load(t), noisy, testOpts()); !strings.Contains(got, "[test] NG 1 件") {
		t.Errorf("実行前の標準エラーを数えている:\n%s", got)
	}
}

// 記録 855 の形: Failed: 4 でブロックは 1 件。進行の行は \r で区切られ、文が崩れた件がある。作り物（抜粋から組み立てた）。
func TestSummarizeTestFourFailuresOneBlock(t *testing.T) {
	log := fakeTestLog(40, []fakeFail{
		{"TestA.first", "Assertion failed: expected `1`, but got `2`", true},
		{"TestB.second", "Assertion failed: expected `x`, but got `y`", false},
		{"TestC.third", "********************************************", false},
		{"TestD.fourth", "Assertion failed: expected `p`, but got `q`GoldAssertion failed: expected `r`", false},
	}, true)
	got := SummarizeTest(load(t), log, testOpts())
	mustContain(t, got, "[test] NG 4 件（Passed 40・Failed 4）", "TestA.first  test/TestA.flix:7", "TestB.second  場所は全文",
		"TestC.third  場所は全文", "TestD.fourth  場所は全文", "期待 `x` / 実際 `y`", "********")
	if strings.Contains(got, "読めたのは") {
		t.Errorf("4 件とも読めているのに食い違いの行が出た:\n%s", got)
	}
	if strings.Count(got, "test/TestA.flix:7") != 1 {
		t.Errorf("場所はブロックのある 1 件だけ:\n%s", got)
	}
}

// 絶対パスは根からの相対になる（/tmp と /private/tmp のずれを越えて）。根の外は絶対のまま。
func TestSummarizeTestRelativePaths(t *testing.T) {
	if real, err := filepath.EvalSymlinks("/tmp"); err != nil || real != "/private/tmp" {
		t.Skip("/tmp が /private/tmp への symlink でない")
	}
	for _, path := range []string{"/private/tmp/fgetest-nonexist/test/TestX.flix", "/tmp/fgetest-nonexist/test/TestX.flix"} {
		log := "Running 1 tests...\n   FAIL  TestX.t (Assertion failed: expected `1`, but got `2`)\n\n   FAIL  TestX.t\n         " + path + ":3\n    Assertion failed: expected `1`, but got `2`\n\nPassed: 0, Failed: 1.\n"
		o := testOpts()
		o.Cwd = "/private/tmp/fgetest-nonexist"
		if got := SummarizeTest(load(t), log, o); !strings.Contains(got, "TestX.t  test/TestX.flix:3") {
			t.Errorf("%s が相対にならない:\n%s", path, got)
		}
	}
	log := "Running 1 tests...\n   FAIL  TestX.t (m)\n\n   FAIL  TestX.t\n         /elsewhere/sample-test/TestX.flix:3\n    m\n\nPassed: 0, Failed: 1.\n"
	if got := SummarizeTest(load(t), log, testOpts()); !strings.Contains(got, "/elsewhere/sample-test/TestX.flix:3") {
		t.Errorf("根の外は絶対のまま出す:\n%s", got)
	}
}

// 3 件 → 名前が元の順に出る・見出しの件数が 3・最後の行が「次の test の前に 3 件」。
func TestSummarizeTestThreeFailuresInOrder(t *testing.T) {
	log := fakeTestLog(7, []fakeFail{
		{"TestZ.z", "Assertion failed: expected `1`, but got `2`", true},
		{"TestA.a", "Assertion failed: expected `3`, but got `4`", true},
		{"TestM.m", "Assertion failed: expected `5`, but got `6`", true},
	}, false)
	got := SummarizeTest(load(t), log, testOpts())
	z, a, m := strings.Index(got, "TestZ.z"), strings.Index(got, "TestA.a"), strings.Index(got, "TestM.m")
	if !(z >= 0 && z < a && a < m) {
		t.Errorf("名前が元の順でない:\n%s", got)
	}
	mustContain(t, got, "[test] NG 3 件")
	lines := testLines(got)
	if !strings.HasPrefix(lines[len(lines)-1], "→ 次の test の前に 3 件を全部直す") {
		t.Errorf("最後の行:\n%s", got)
	}
}

// 色つきと色なしで同じ結果。
func TestSummarizeTestSameWithAndWithoutColor(t *testing.T) {
	fails := []fakeFail{{"TestA.a", "Assertion failed: expected `1`, but got `2`", true}, {"TestB.b", "Assertion failed: expected `3`, but got `4`", false}}
	if c, p := SummarizeTest(load(t), fakeTestLog(3, fails, true), testOpts()), SummarizeTest(load(t), fakeTestLog(3, fails, false), testOpts()); c != p || c == "" {
		t.Errorf("色の有無で変わる:\n%s\n---\n%s", c, p)
	}
}

// 40 件落ちる形 → 2,500 字以下で、「ほか N 件」の行と最後の行が残る。
func TestSummarizeTestFortyFailuresFitBudget(t *testing.T) {
	var fails []fakeFail
	for i := 0; i < 40; i++ {
		fails = append(fails, fakeFail{fmt.Sprintf("TestBig%02d.test%s", i, strings.Repeat("Long", 25)), "Assertion failed: expected `" + strings.Repeat("e", 100) + "`, but got `" + strings.Repeat("g", 100) + "`", i%2 == 0})
	}
	got := SummarizeTest(load(t), fakeTestLog(0, fails, false), testOpts())
	if n := runes(got); n > MaxRunes {
		t.Errorf("%d 字で上限 %d を超える", n, MaxRunes)
	}
	lines := testLines(got)
	last := lines[len(lines)-1]
	if !strings.HasPrefix(last, "→ 次の test の前に 40 件を全部直す") {
		t.Errorf("最後の行が残っていない: %s", last)
	}
	mustContain(t, got, "ほか ", "件（名前は全文）", "[test] NG 40 件")
}

// 全件の名前が入り切らない → 本文を全部落とし、出る名前の数は本文 0 で入る最大の数になる。
func TestRenderTestKeepsMostNamesWhenClipped(t *testing.T) {
	var fails []testFailure
	for i := 0; i < 40; i++ {
		fails = append(fails, testFailure{name: fmt.Sprintf("TestBig%02d.test%s", i, strings.Repeat("Long", 25)), msg: "Assertion failed: expected `" + strings.Repeat("e", 100) + "`, but got `" + strings.Repeat("g", 100) + "`"})
	}
	most := 0
	for k := len(fails); k >= 0; k-- {
		if runes(renderTestWith(fails, 40, 0, 40, true, "", k, 0)) <= MaxRunes {
			most = k
			break
		}
	}
	got := renderTest(fails, 40, 0, 40, true, "")
	if want := fmt.Sprintf("ほか %d 件（名前は全文）", 40-most); !strings.Contains(got, want) || strings.Contains(got, "期待 ") {
		t.Errorf("名前 %d 件・本文 0 を期待:\n%s", most, got)
	}
}

// 進行の行の件数が Failed: N より少ない → 「進行の行から読めたのは k 件」が最後の行の前に出る。
func TestSummarizeTestFewerNamesThanFailed(t *testing.T) {
	log := "Running 9 tests...\n   FAIL  TestA.a (Assertion failed: expected `1`, but got `2`)\n\nPassed: 6, Failed: 3. Skipped: 0.\n"
	got := SummarizeTest(load(t), log, testOpts())
	mustContain(t, got, "[test] NG 3 件（Passed 6・Failed 3）", "進行の行から読めたのは 1 件。残りは全文を読む")
	lines := testLines(got)
	if !strings.HasPrefix(lines[len(lines)-1], "→ 次の test の前に 3 件") || !strings.Contains(lines[len(lines)-3], "読めたのは") {
		t.Errorf("行の並び:\n%s", got)
	}
}

// schema の違反の長い 1 行 → 前 120 字 + … + 後ろ 110 字で、後ろにある処方（DocSpec.writeSchemas）が残る。
func TestSummarizeTestLongValueKeepsTheFix(t *testing.T) {
	actual := strings.Repeat("あ", 400) + "— DocSpec.writeSchemas で書き直す"
	log := fakeTestLog(1, []fakeFail{{"TestDocs.t", "Assertion failed: expected `Nil`, but got `" + actual + "`", true}}, false)
	got := SummarizeTest(load(t), log, testOpts())
	mustContain(t, got, "DocSpec.writeSchemas で書き直す")
	body := ""
	for _, l := range testLines(got) {
		if strings.HasPrefix(l, "    期待") {
			body = l
		}
	}
	v := body[strings.Index(body, "実際 ")+len("実際 "):]
	if !strings.Contains(v, "…") || runes(v) > valueHead+1+valueTail+1 {
		t.Errorf("切り方が違う（%d 字）: %s", runes(v), v)
	}
}

// 期待と実際の形でない失敗（例外）→ 文の最初の 1 行。
func TestSummarizeTestExceptionShowsFirstLine(t *testing.T) {
	log := "Running 1 tests...\n   FAIL  TestX.t (java.lang.RuntimeException: boom)\n\n   FAIL  TestX.t\n         /Users/me/game/test/TestX.flix:4\n    java.lang.RuntimeException: boom\n    second line\n    \tat X(X.flix:1)\n\nPassed: 0, Failed: 1.\n"
	got := SummarizeTest(load(t), log, testOpts())
	mustContain(t, got, "    java.lang.RuntimeException: boom")
	if strings.Contains(got, "second line") {
		t.Errorf("最初の 1 行だけ:\n%s", got)
	}
}

// 全部緑・読めないログ → 空（launcher が末尾 5 行・末尾 40 行を使う）。
func TestSummarizeTestEmptyWhenNothingToSay(t *testing.T) {
	green := "Running 3 tests...\n   PASS  TestA.a 1ms\n\nPassed: 3, Failed: 0. Skipped: 0. Elapsed: 1ms.\n"
	for name, text := range map[string]string{"緑": green, "空": "", "読めない": "なにか別の出力\nerror: boom\n"} {
		if got := summarizeTestRun(load(t), text, testOpts()); got != "" {
			t.Errorf("%s は空のはず: %q", name, got)
		}
	}
}

// test のコンパイルエラー → check の要約を test の言い方で（頭 [test] NG・test/ の行・最後の行・--at の --log）。
func TestSummarizeTestCompileError(t *testing.T) {
	got := summarizeTestRun(load(t), readTestLog(t, "test-compile-error.log"), testOpts())
	mustContain(t, got, "[test] NG 1 件", "test/TestHero.flix", ".test-logs/test.log", "--at test/TestHero.flix:27 --log .test-logs/test.log")
	lines := testLines(strings.TrimSuffix(got, "\n"))
	if !strings.HasPrefix(lines[len(lines)-1], "→ 次の test の前に 1 件を全部直す") || !strings.Contains(lines[len(lines)-1], "打ち直さない") {
		t.Errorf("最後の行:\n%s", got)
	}
	if strings.Contains(got, "[check]") || strings.Contains(got, "次の check") {
		t.Errorf("check の言い方が残っている:\n%s", got)
	}
}

// 見分けの順: Running がある → test の形。無く -- Error がある → check の形。依存の解決の行と警告だけ → 空。
func TestSummarizeTestShapeOrder(t *testing.T) {
	r := load(t)
	ranAndHeading := "-- Type Error [E5252] ---- src/Foo.flix\n\n>> x\n\n1 | a\n\nRunning 1 tests...\n   FAIL  TestA.a (Assertion failed: expected `1`, but got `2`)\n\nPassed: 0, Failed: 1.\n"
	if got := summarizeTestRun(r, ranAndHeading, testOpts()); !strings.Contains(got, "TestA.a") {
		t.Errorf("Running があれば test の形:\n%s", got)
	}
	if got := summarizeTestRun(r, "Running Maven dependency resolver.\n-- Type Error [E5252] ---- src/Foo.flix\n\n>> x\n\n1 | a\n", testOpts()); !strings.Contains(got, "src/Foo.flix") {
		t.Errorf("Running N tests が無ければ check の形:\n%s", got)
	}
	if got := summarizeTestRun(r, "Resolving Flix dependencies...\nRunning Maven dependency resolver.\n-- Warning ----\n", testOpts()); got != "" {
		t.Errorf("依存の解決の行と警告だけは空: %q", got)
	}
}

// Run: --test で標準入力の test.log を読み、test の要約を出す。--test でなければ今までどおり check の要約。
func TestRunTestFlag(t *testing.T) {
	var sb strings.Builder
	in := strings.NewReader(readTestLog(t, "test-fail-2.log"))
	if code, err := Run(&sb, repoRoot(), []string{"--test", "--status", "1", "--log", ".test-logs/test.log"}, in, nil); err != nil || code != 0 {
		t.Fatalf("code=%d err=%v", code, err)
	}
	mustContain(t, sb.String(), "[test] NG 2 件", "TestHero.testScratchOneFails")
}
