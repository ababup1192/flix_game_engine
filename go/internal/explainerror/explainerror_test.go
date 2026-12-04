package explainerror

import (
	"path/filepath"
	"strings"
	"testing"
)

func repoRoot() string { return filepath.Join("..", "..", "..") }

func load(t *testing.T) *Rules {
	t.Helper()
	r, err := LoadRules(repoRoot())
	if err != nil {
		t.Fatal(err)
	}
	return r
}

const twoErrors = `-- Type Error [E5252] ---- src/Foo.flix

>> Unable to unify.

12 |     let x = foo(1i64);

-- Resolution Error [E3138] ---- test/TestBar.flix

>> Undefined name.

40 |   Bar.baz(1)

Compilation failed with 2 error(s).
`

// 成功は 1 行に畳む。
func TestOkIsOneLine(t *testing.T) {
	got := Summarize(load(t), twoErrors, Options{Status: 0, HasStatus: true})
	if got != "[check] OK (警告 2 件)" {
		t.Errorf("got %q", got)
	}
}

// 全文の置き場を渡したら、成功の 1 行にも案内が付く。
func TestOkNotesLogPath(t *testing.T) {
	got := Summarize(load(t), twoErrors, Options{Status: 0, HasStatus: true, LogPath: "check.log"})
	if got != "[check] OK (警告 2 件 — 全文は check.log)" {
		t.Errorf("got %q", got)
	}
}

// 失敗は 1 件目を全文、残りを file:line の一覧に畳む。
func TestFailureShowsFirstBlockAndRest(t *testing.T) {
	got := Summarize(load(t), twoErrors, Options{Status: 1, HasStatus: true, LogPath: "check.log"})
	for _, want := range []string{
		"-- Type Error [E5252] ---- src/Foo.flix",
		"残り 1 件:",
		"  test/TestBar.flix:40 — Resolution Error [E3138]",
		"Compilation failed with 2 error(s).",
		"全文: check.log",
	} {
		if !strings.Contains(got, want) {
			t.Errorf("%q が出ていない:\n%s", want, got)
		}
	}
}

// 処方箋は今表示している 1 件目に対して引く。
func TestPrescriptionComesFromFirstBlock(t *testing.T) {
	got := Summarize(load(t), twoErrors, Options{Status: 1, HasStatus: true})
	if !strings.HasSuffix(got, "処方箋: レコードは Eq/Order を持てない。比較したい値は名前付き 1 フィールド enum で包む (詳細は /compile-fix)") {
		t.Errorf("got %q", got)
	}
}

// 1 件目に当たりが無いときだけ、残りの見出し行へ下がる。
func TestPrescriptionFallsBackToLaterHeads(t *testing.T) {
	text := "-- Weird Error [E0001] ---- src/Odd.flix\n\n7 |  odd\n\n" +
		"-- Type Error [E6217] ---- src/B.flix\n\n9 |  bar\n"
	got := Summarize(load(t), text, Options{Status: 1, HasStatus: true})
	if !strings.Contains(got, "checked_ecast は不要") {
		t.Errorf("got %q", got)
	}
}

// エラーブロックが読めない失敗出力は要約せず素通しする。
func TestUnknownFormatPassesThrough(t *testing.T) {
	text := "resolving dependencies...\nerror: could not download\n"
	got := Summarize(load(t), text, Options{Status: 1, HasStatus: true, LogPath: "check.log"})
	if got != "resolving dependencies...\nerror: could not download" {
		t.Errorf("got %q", got)
	}
}

// --status が無いときは、エラーブロックの有無で失敗を決める。
func TestStatuslessUsesBlocks(t *testing.T) {
	if got := Summarize(load(t), "全部緑\n", Options{}); got != "[check] OK" {
		t.Errorf("got %q", got)
	}
	if got := Summarize(load(t), twoErrors, Options{}); !strings.Contains(got, "残り 1 件:") {
		t.Errorf("got %q", got)
	}
}

// 色付けの制御文字は落としてから照合する。
func TestAnsiIsStripped(t *testing.T) {
	text := "\x1b[31m-- Type Error [E6217] ---- \x1b[0msrc/A.flix\n\n  7 | foo\n"
	got := Summarize(load(t), text, Options{Status: 1, HasStatus: true})
	if strings.Contains(got, "\x1b") {
		t.Errorf("制御文字が残っている: %q", got)
	}
	if !strings.HasPrefix(got, "-- Type Error [E6217] ---- src/A.flix") {
		t.Errorf("got %q", got)
	}
}

// 最初のエラーブロックだけ抜く (フックが使う口)。
func TestFirstErrorBlockStopsAtNextHead(t *testing.T) {
	got := FirstErrorBlock(load(t), twoErrors, 15, 10)
	if strings.Contains(got, "E3138") {
		t.Errorf("2 件目まで拾っている:\n%s", got)
	}
	if !strings.HasPrefix(got, "-- Type Error [E5252]") {
		t.Errorf("got %q", got)
	}
}

// 見出しが 1 つも無ければ末尾だけ返す。
func TestFirstErrorBlockFallsBackToTail(t *testing.T) {
	got := FirstErrorBlock(load(t), "a\nb\nc\nd\n", 15, 2)
	if got != "c\nd" {
		t.Errorf("got %q", got)
	}
}

func TestParseArgs(t *testing.T) {
	o := ParseArgs([]string{"--status", "3", "--log", "x.log"})
	if !o.HasStatus || o.Status != 3 || o.LogPath != "x.log" {
		t.Errorf("got %+v", o)
	}
}

// 数でない --status は「渡っていない」に倒す (パイプの途中で落ちない)。
func TestParseArgsIgnoresBadStatus(t *testing.T) {
	if o := ParseArgs([]string{"--status", "x"}); o.HasStatus {
		t.Errorf("got %+v", o)
	}
}

func TestLoadRulesAbortsWhenMissing(t *testing.T) {
	if _, err := LoadRules(t.TempDir()); err == nil {
		t.Error("規約ファイルが無いのに緑で通った")
	}
}

// Flix は予約語を record の欄に置いても「Expected <name> before 'run'」としか言わないので、予約語と言い直す。
func TestPrescriptionNamesTheReservedWord(t *testing.T) {
	for _, w := range []string{"run", "spawn", "select", "project", "eff"} {
		text := "-- Parse Error [E6629] ---- src/T.flix\n\n>> Expected <name> before '" + w + "'.\n\n2 |   { " + w + " = Int32 }\n"
		got := Prescribe(load(t), text)
		if !strings.Contains(got, "'"+w+"' は Flix の予約語") {
			t.Errorf("%s: got %q", w, got)
		}
	}
	if got := Prescribe(load(t), ">> Expected <name> before 'banana'."); strings.Contains(got, "予約語") {
		t.Errorf("予約語でない語に言い直しを付けない: %q", got)
	}
}

const spawnAsName = `-- Parse Error [E6405] ---- src/Foo.flix

>> Expected at least one <Ident>.

3 | def spawn(x: Int32): Int32 = x

-- Parse Error [E6629] ---- src/Foo.flix

>> Expected <name> but found 'spawn'.

3 | def spawn(x: Int32): Int32 = x

Hint: 'spawn' is a keyword.

Compilation failed with 2 error(s).
`

// 1 件目に当たりが無く 2 件目の本文に予約語の Hint があるときは、2 件目を先頭に出して処方箋を付ける。
func TestLeadIsFirstBlockWithReservedHit(t *testing.T) {
	got := Summarize(load(t), spawnAsName, Options{Status: 1, HasStatus: true})
	for _, want := range []string{
		"-- Parse Error [E6629] ---- src/Foo.flix\n",
		"Hint: 'spawn' is a keyword.",
		"残り 1 件:",
		"  src/Foo.flix:3 — Parse Error [E6405]",
		"'spawn' は Flix の予約語",
	} {
		if !strings.Contains(got, want) {
			t.Errorf("%q が出ていない:\n%s", want, got)
		}
	}
	if !strings.HasPrefix(got, "-- Parse Error [E6629]") {
		t.Errorf("先頭が E6629 でない:\n%s", got)
	}
	if strings.Contains(got, "  src/Foo.flix:3 — Parse Error [E6629]") {
		t.Errorf("先頭に出した物が残りに入っている:\n%s", got)
	}
}

// 予約語の当たりは、ほかの処方箋の当たりより先に見る。
func TestReservedHitWinsOverOtherPrescription(t *testing.T) {
	text := "-- Type Error [E5252] ---- src/A.flix\n\n7 | x\n\n" +
		"-- Parse Error [E6629] ---- src/B.flix\n\nHint: 'spawn' is a keyword.\n"
	got := Summarize(load(t), text, Options{Status: 1, HasStatus: true})
	if !strings.HasPrefix(got, "-- Parse Error [E6629]") {
		t.Errorf("got %q", got)
	}
}

// どの本文にも当たりが無ければ 1 件目のまま。
func TestLeadStaysFirstWhenNoHit(t *testing.T) {
	text := "-- Weird Error [E0001] ---- src/A.flix\n\n7 | a\n\n-- Weird Error [E0002] ---- src/B.flix\n\n9 | b\n"
	got := Summarize(load(t), text, Options{Status: 1, HasStatus: true})
	if !strings.HasPrefix(got, "-- Weird Error [E0001]") {
		t.Errorf("got %q", got)
	}
}
