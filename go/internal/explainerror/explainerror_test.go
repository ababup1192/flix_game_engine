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

// 失敗はファイルごとに 1 件 1 行へ畳み、全文の置き場と --at の口を添える。
func TestFailureListsFilesAndPointsToFullLog(t *testing.T) {
	got := Summarize(load(t), twoErrors, Options{Status: 1, HasStatus: true, LogPath: "check.log"})
	for _, want := range []string{
		"[check] NG 2 件 — 全文 check.log",
		"bin/fge explain-error --at src/Foo.flix:12",
		"src/Foo.flix（Type 1）",
		"  :12  Unable to unify.",
		"test/TestBar.flix（Resolution 1）",
		"  :40  Undefined name.",
	} {
		if !strings.Contains(got, want) {
			t.Errorf("%q が出ていない:\n%s", want, got)
		}
	}
}

// 処方箋は出した件に当たった物を 1 行ずつ。
func TestPrescriptionsComeFromShownBlocks(t *testing.T) {
	got := Summarize(load(t), twoErrors, Options{Status: 1, HasStatus: true})
	for _, want := range []string{
		"処方箋: [E5252] レコードは Eq/Order を持てない。比較したい値は名前付き 1 フィールド enum で包む",
		"処方箋: [E3138] 定義が見つからない",
	} {
		if !strings.Contains(got, want) {
			t.Errorf("%q が出ていない:\n%s", want, got)
		}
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

func TestStatuslessUsesBlocks(t *testing.T) {
	if got := Summarize(load(t), "全部緑\n", Options{}); got != "[check] OK" {
		t.Errorf("got %q", got)
	}
	if got := Summarize(load(t), twoErrors, Options{}); !strings.HasPrefix(got, "[check] NG 2 件") {
		t.Errorf("got %q", got)
	}
}

func TestAnsiIsStripped(t *testing.T) {
	text := "\x1b[31m-- Type Error [E6217] ---- \x1b[0msrc/A.flix\n\n  7 | foo\n"
	got := Summarize(load(t), text, Options{Status: 1, HasStatus: true})
	if strings.Contains(got, "\x1b") {
		t.Errorf("制御文字が残っている: %q", got)
	}
	if !strings.Contains(got, "src/A.flix（Type 1）") {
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

func TestRootUsesReservedHintFromLaterBlock(t *testing.T) {
	got := Summarize(load(t), spawnAsName, Options{Status: 1, HasStatus: true})
	for _, want := range []string{
		"根 1（src/Foo.flix:3）Parse Error  Expected at least one <Ident>.",
		"'spawn' は Flix の予約語",
		"連鎖の疑い（数だけ）",
	} {
		if !strings.Contains(got, want) {
			t.Errorf("%q が出ていない:\n%s", want, got)
		}
	}
}

func TestReservedRootComesFirst(t *testing.T) {
	text := "-- Type Error [E5252] ---- src/A.flix\n\n7 | x\n\n" +
		"-- Parse Error [E6629] ---- src/B.flix\n\n>> Expected <name> before 'spawn'.\n\n3 | x\n"
	got := Summarize(load(t), text, Options{Status: 1, HasStatus: true})
	if !strings.Contains(got, "根 1（src/B.flix:3）") {
		t.Errorf("got %q", got)
	}
}

func TestNoHitStillListsEverything(t *testing.T) {
	text := "-- Weird Error [E0001] ---- src/A.flix\n\n7 | a\n\n-- Weird Error [E0002] ---- src/B.flix\n\n9 | b\n"
	got := Summarize(load(t), text, Options{Status: 1, HasStatus: true})
	if !strings.Contains(got, "src/A.flix（Weird 1）") || !strings.Contains(got, "src/B.flix（Weird 1）") {
		t.Errorf("got %q", got)
	}
}

func TestFailureEndsWithFixEverythingBeforeTheNextCheck(t *testing.T) {
	got := Summarize(load(t), twoErrors, Options{Status: 1, HasStatus: true, LogPath: "check.log"})
	last := got[strings.LastIndex(got, "\n")+1:]
	if !strings.Contains(last, "次の check の前に 2 件を全部直す") || !strings.Contains(last, "全文 check.log") {
		t.Errorf("最後の行=%q", last)
	}
}

func TestModuloHintOnlyForPercent(t *testing.T) {
	r := load(t)
	if tip := Prescribe(r, ">> Unexpected character '%'."); !strings.Contains(tip, "Int32.modulo(i, n)") {
		t.Fatalf("missing modulo hint: %q", tip)
	}
	if tip := Prescribe(r, ">> Unexpected character '@'."); strings.Contains(tip, "modulo") {
		t.Fatalf("unexpected modulo hint: %q", tip)
	}
}
