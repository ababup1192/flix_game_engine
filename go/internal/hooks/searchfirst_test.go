package hooks

import (
	"encoding/json"
	"os"
	"path/filepath"
	"strings"
	"testing"
	"time"
)

func TestNameOfPatternPicksTheNameToLookUp(t *testing.T) {
	cases := map[string]string{
		`enterFight`:                 "enterFight",
		`WorldFight.enterFight`:      "WorldFight.enterFight",
		`\bEntry\b`:                  "Entry",
		`Entry.Entry`:                "Entry.Entry",
		`pub def step`:               "step",
		`^\s*\(pub \)\?def armFight`: "armFight",
		`World\.step\|stepSystems`:   "World.step",
	}
	for pat, want := range cases {
		if got := nameOfPattern(pat); got != want {
			t.Errorf("%q: %q を引くはず（%q）", pat, want, got)
		}
	}
}

func TestAgentTranscriptPointsAtTheSubagentsOwnRecord(t *testing.T) {
	p := Payload{"transcript_path": "/x/proj/s1.jsonl", "agent_id": "a9"}
	if got := agentTranscript(p); got != "/x/proj/s1/subagents/agent-a9.jsonl" {
		t.Errorf("サブエージェントは親の記録の隣の subagents/agent-<id>.jsonl を読むはず: %s", got)
	}
}

// firstFixture は flix.toml と、当たりを 1 行返す偽の bin/fge を持つゲームと、空の記録を作る。
func firstFixture(t *testing.T) (game, transcript string) {
	t.Helper()
	game = t.TempDir()
	if err := os.MkdirAll(filepath.Join(game, "bin"), 0o755); err != nil {
		t.Fatal(err)
	}
	os.WriteFile(filepath.Join(game, "flix.toml"), nil, 0o644)
	os.WriteFile(filepath.Join(game, "bin", "fge"), []byte("#!/bin/sh\necho \"usages $3\"\necho \"  src/World.flix:12:3  World.go  呼び出し\"\n"), 0o755)
	transcript = filepath.Join(t.TempDir(), "s1.jsonl")
	os.WriteFile(transcript, []byte(`{"type":"user"}`+"\n"), 0o644)
	return game, transcript
}

func firstOnce(t *testing.T, game, transcript string) (deny bool, reason string) {
	t.Helper()
	root := nudgeRoot(t)
	in, _ := json.Marshal(map[string]any{"session_id": "s1", "transcript_path": transcript, "cwd": game,
		"tool_name": "Bash", "tool_input": map[string]any{"command": "grep -rn enterFight " + game}})
	var out strings.Builder
	RunSearchFirst(&out, root, "", "", strings.NewReader(string(in)))
	if out.Len() == 0 {
		return false, ""
	}
	var js struct {
		H struct {
			Decision string `json:"permissionDecision"`
			Reason   string `json:"permissionDecisionReason"`
		} `json:"hookSpecificOutput"`
	}
	json.Unmarshal([]byte(out.String()), &js)
	return js.H.Decision == "deny", js.H.Reason
}

func TestSearchFirstStopsTheFirstNameGrepWithTheIndexAnswer(t *testing.T) {
	game, transcript := firstFixture(t)
	deny, reason := firstOnce(t, game, transcript)
	if !deny || !strings.Contains(reason, searchFirstMark) || !strings.Contains(reason, "src/World.flix:12") {
		t.Errorf("最初の 1 回は grep を止めて、索引の答えを理由で返すはず: %v %s", deny, reason)
	}
}

func TestSearchFirstLetsTheGrepThroughOnceTheRecordHasTheMark(t *testing.T) {
	game, transcript := firstFixture(t)
	os.WriteFile(transcript, []byte(`{"type":"user","content":"`+searchFirstMark+` …"}`+"\n"), 0o644)
	if deny, _ := firstOnce(t, game, transcript); deny {
		t.Errorf("記録に印があれば（もう 1 回止めた）grep を通すはず")
	}
}

func TestSearchFirstLetsTheGrepThroughWhenTheRecordCannotBeRead(t *testing.T) {
	game, _ := firstFixture(t)
	if deny, _ := firstOnce(t, game, filepath.Join(game, "無い記録.jsonl")); deny {
		t.Errorf("記録が読めなければ、1 回目かを見分けられないので grep を通すはず")
	}
}

func TestNameSearchOfCatchesTheFormsThatSlippedThrough(t *testing.T) {
	game, _ := firstFixture(t)
	hit := []string{
		`grep -n "getBean\|allocBytes" engine/src/AllocMeter.flix`,
		`grep -n "step" engine/src/World.flix`,
		`grep -n '\bstepSystems\b' src/World.flix`,
		`rg -n "Platform|getBean" engine/src/Game.flix`,
	}
	for _, c := range hit {
		p := Payload{"cwd": game, "tool_input": map[string]any{"command": c}}
		if _, _, ok := nameSearchOf(p, ".flix"); !ok {
			t.Errorf("名前の検索として拾うはず: %s", c)
		}
	}
	pass := []string{
		`grep -n "Game Over" src/World.flix`,
		`grep -n "import java.lang.Math" src/World.flix`,
		`grep -rn "java.nio.file" src/`,
		`grep -rn "step" src/`,
		`grep -n "match" src/World.flix`,
		`grep -n "TODO" src/World.flix`,
		`grep -n "fail" .test-logs/check.log`,
		`grep -n "step" docs/clock.md`,
		`grep -n "TODO\|Panic" src/World.flix`,
		`grep -n "select" src/World.flix`,
	}
	for _, c := range pass {
		p := Payload{"cwd": game, "tool_input": map[string]any{"command": c}}
		if _, _, ok := nameSearchOf(p, ".flix"); ok {
			t.Errorf("文字列・import・ログ・文書の検索は拾わないはず: %s", c)
		}
	}
}

// outlineFixture は outline --json を返す偽の bin/fge を持つゲーム。
func outlineFixture(t *testing.T, script string) (game, transcript string) {
	t.Helper()
	game, transcript = firstFixture(t)
	os.MkdirAll(filepath.Join(game, "src"), 0o755)
	os.WriteFile(filepath.Join(game, "src", "World.flix"), nil, 0o644)
	os.WriteFile(filepath.Join(game, "bin", "fge"), []byte(script), 0o755)
	return game, transcript
}

const outlineScript = "#!/bin/sh\n" + `echo '{"op":"outline","found":[{"file":"src/World.flix","line":3,"kind":"def","sym":"World.init"},{"file":"src/World.flix","line":120,"kind":"def","sym":"World.step"},{"file":"src/World.flix","line":150,"kind":"enum","sym":"World.Phase"},{"file":"src/World.flix","line":151,"kind":"case","sym":"World.Phase.A"},{"file":"src/World.flix","line":200,"kind":"def","sym":"World.draw"}]}'` + "\n"

func runFirst(t *testing.T, game, transcript, cmd string) (deny bool, reason string) {
	t.Helper()
	in, _ := json.Marshal(map[string]any{"session_id": "s1", "transcript_path": transcript, "cwd": game,
		"tool_name": "Bash", "tool_input": map[string]any{"command": cmd}})
	var out strings.Builder
	RunSearchFirst(&out, nudgeRoot(t), "", "", strings.NewReader(string(in)))
	var js struct {
		H struct {
			Decision string `json:"permissionDecision"`
			Reason   string `json:"permissionDecisionReason"`
		} `json:"hookSpecificOutput"`
	}
	json.Unmarshal([]byte(out.String()), &js)
	return js.H.Decision == "deny", js.H.Reason
}

func TestSearchFirstAnswersASedLineReadWithTheDeclarationsInRange(t *testing.T) {
	game, transcript := outlineFixture(t, outlineScript)
	deny, reason := runFirst(t, game, transcript, "sed -n 125,180p src/World.flix")
	if !deny || !strings.Contains(reason, "show World.step") || !strings.Contains(reason, "show World.Phase") ||
		strings.Contains(reason, "World.init") || strings.Contains(reason, "World.draw") || strings.Contains(reason, "Phase.A") {
		t.Errorf("範囲にかかる宣言（頭を含む物と中で始まる物）と show を返して止めるはず: %v %s", deny, reason)
	}
}

func TestSearchFirstLetsASedLineReadThroughTheSecondTime(t *testing.T) {
	game, transcript := outlineFixture(t, outlineScript)
	os.WriteFile(transcript, []byte(`{"content":"`+lineReadMark+`"}`+"\n"), 0o644)
	if deny, _ := runFirst(t, game, transcript, "sed -n 125,180p src/World.flix"); deny {
		t.Error("2 回目は通すはず")
	}
}

func TestSearchFirstLeavesSedOnOtherFilesAlone(t *testing.T) {
	game, transcript := outlineFixture(t, outlineScript)
	for _, c := range []string{"sed -n 1,40p docs/clock.md", "sed -i 's/a/b/' src/World.flix", "sed -n '/def/p' src/World.flix"} {
		if deny, _ := runFirst(t, game, transcript, c); deny {
			t.Errorf("止めないはず: %s", c)
		}
	}
}

func TestSearchFirstStopsWithTheCommandWhenTheIndexIsLate(t *testing.T) {
	game, transcript := outlineFixture(t, "#!/bin/sh\n(sleep 5; echo late) &\nsleep 5\n")
	old := searchFirstLimit
	searchFirstLimit = 200 * time.Millisecond
	defer func() { searchFirstLimit = old }()
	start := time.Now()
	deny, reason := runFirst(t, game, transcript, "grep -rn enterFight "+game)
	if took := time.Since(start); took > 3*time.Second {
		t.Errorf("子が管を持っていても待ち続けないはず: %s", took)
	}
	if !deny || !strings.Contains(reason, "bin/fge refactor usages enterFight") {
		t.Errorf("索引が間に合わない時は、打つコマンドを返して止めるはず: %v %s", deny, reason)
	}
}

func TestSearchFirstLetsALowerWordThroughWhenTheIndexIsLate(t *testing.T) {
	game, transcript := outlineFixture(t, "#!/bin/sh\nsleep 5\n")
	old := searchFirstLimit
	searchFirstLimit = 200 * time.Millisecond
	defer func() { searchFirstLimit = old }()
	for _, c := range []string{`grep -n "failed" src/World.flix`, `grep -n "Player.png" src/World.flix`} {
		if deny, _ := runFirst(t, game, transcript, c); deny {
			t.Errorf("答えを見ずに名前と決められない字は通すはず: %s", c)
		}
	}
}

func TestSearchFirstLateStopDoesNotUseUpTheFirstStop(t *testing.T) {
	game, transcript := firstFixture(t)
	os.WriteFile(transcript, []byte(`{"content":"`+lateMark+`"}`+"\n"), 0o644)
	if deny, reason := firstOnce(t, game, transcript); !deny || !strings.Contains(reason, searchFirstMark) {
		t.Errorf("索引待ちで止めた後でも、答えのある最初の grep は止めるはず: %v %s", deny, reason)
	}
}

func TestFieldLabelOfReadsTheLabelFromRecordFieldForms(t *testing.T) {
	cases := map[string]string{
		`press =`:            "press",
		`gauge = `:           "gauge",
		`#gauge`:             "gauge",
		`w#gauge`:            "gauge",
		`\#press`:            "press",
		`{ press =`:          "press",
		`\{ press =`:         "press",
		`, press =`:          "press",
		`^\s*press\s*=`:      "press",
		`w#gauge = `:         "gauge",
		`press = true`:       "press",
		`TODO\|#hp`:          "hp",
		`\bpress\b =`:        "press",
		`press\s\+=\s*Some(`: "press",
	}
	for pat, want := range cases {
		if got := fieldLabelOf(pat); got != want {
			t.Errorf("%q: 欄 %q を引くはず（%q）", pat, want, got)
		}
	}
}

func TestFieldLabelOfLeavesComparisonsArrowsAndStringsAlone(t *testing.T) {
	for _, pat := range []string{`press ==`, `press == true`, `x => y`, `case Some(x) =>`, `press != 0`, `press <= 3`,
		`press >= 3`, `let press =`, `def press =`, `Game Over`, `press`, `#{`, `#[`, `"=" `, `a -> b`, `Press =`} {
		if got := fieldLabelOf(pat); got != "" {
			t.Errorf("%q は欄の形と見ないはず（%q）", pat, got)
		}
	}
}

func TestNameSearchOfCatchesRecordFieldGreps(t *testing.T) {
	game, _ := firstFixture(t)
	for _, c := range []string{`grep -rn "press =" src/`, `grep -rn "#gauge" src/`, `rg -n "gauge = " src`,
		`grep -n "{ press =" src/World.flix`} {
		p := Payload{"cwd": game, "tool_input": map[string]any{"command": c}}
		if _, _, ok := nameSearchOf(p, ".flix"); !ok {
			t.Errorf("欄の検索として拾うはず: %s", c)
		}
	}
	for _, c := range []string{`grep -rn "press ==" src/`, `grep -rn "=> press" src/`, `grep -n "press =" docs/clock.md`} {
		p := Payload{"cwd": game, "tool_input": map[string]any{"command": c}}
		if _, _, ok := nameSearchOf(p, ".flix"); ok {
			t.Errorf("比べる式・腕の矢印・文書の検索は拾わないはず: %s", c)
		}
	}
}

// labelScript は usages の引数をそのまま返し、欄の当たりを 1 行出す偽の bin/fge。
const labelScript = "#!/bin/sh\necho \"usages $*\"\necho \"  src/World.flix:40:9  World.step  書き\"\n"

func TestSearchFirstAnswersAFieldGrepWithUsagesLabel(t *testing.T) {
	game, transcript := outlineFixture(t, labelScript)
	deny, reason := runFirst(t, game, transcript, `grep -rn "press =" src/`)
	if !deny || !strings.Contains(reason, "refactor usages --label press") || !strings.Contains(reason, "src/World.flix:40") ||
		!strings.Contains(reason, "--receiver") {
		t.Errorf("欄の grep は usages --label の答えと --receiver の案内で止めるはず: %v %s", deny, reason)
	}
}

func TestSearchFirstStopsAFieldGrepOnTheCandidateTypes(t *testing.T) {
	game, transcript := outlineFixture(t, "#!/bin/sh\necho 'refactor usages: 欄 scene は 2 個の型にあります。--receiver <型> か <型>#scene で 1 つに:'\necho '  A.B#scene（2 か所）'\n")
	if deny, reason := runFirst(t, game, transcript, `grep -rn "w#scene" src/`); !deny || !strings.Contains(reason, "A.B#scene") {
		t.Errorf("欄が別の型にもある時は、候補の型を返して止めるはず: %v %s", deny, reason)
	}
}

func TestSearchFirstStopsAFieldGrepWithTheCommandWhenTheIndexIsLate(t *testing.T) {
	game, transcript := outlineFixture(t, "#!/bin/sh\nsleep 5\n")
	old := searchFirstLimit
	searchFirstLimit = 200 * time.Millisecond
	defer func() { searchFirstLimit = old }()
	if deny, reason := runFirst(t, game, transcript, `grep -rn "#gauge" src/`); !deny || !strings.Contains(reason, "bin/fge refactor usages --label gauge") {
		t.Errorf("索引が間に合わない時は、欄の usages --label を返して止めるはず: %v %s", deny, reason)
	}
}

func TestSearchFirstIgnoresWordsInsideAHeredocScript(t *testing.T) {
	game, transcript := firstFixture(t)
	cmd := "python3 - <<'EOF'\nimport re\ngrep -n heroBox src/World.flix\nEOF"
	if deny, reason := runFirst(t, game, transcript, cmd); deny {
		t.Errorf("heredoc の本文の語を grep と取り違えて止めないはず: %s", reason)
	}
}

func TestSearchFirstStillAnswersAGrepBeforeTheHeredoc(t *testing.T) {
	game, transcript := firstFixture(t)
	cmd := "grep -rn enterFight " + game + " && python3 - <<'EOF'\nprint(1)\nEOF"
	if decision, text := runFirstRaw(t, game, transcript, cmd); decision != "" || !strings.Contains(text, searchFirstMark) {
		t.Errorf("heredoc の前のシェルの grep にも索引の答えを返し、script の書き込みが混ざるので止めずに添えるはず: %q %s", decision, text)
	}
}

func TestSearchFirstStillReadsAHeredocThatShellRuns(t *testing.T) {
	game, transcript := firstFixture(t)
	for _, c := range []string{"bash <<'EOF'\ngrep -rn enterFight " + game + "\nEOF", "sh -s <<EOF\ngrep -rn enterFight " + game + "\nEOF", "cat <<'EOF' | bash\ngrep -rn enterFight " + game + "\nEOF", "cat <<'EOF' | sh -s\ngrep -rn enterFight " + game + "\nEOF"} {
		if deny, _ := runFirst(t, game, transcript, c); !deny {
			t.Errorf("シェルへ渡す heredoc は本文も見て止めるはず: %s", c)
		}
	}
}

func TestSearchFirstIgnoresAHeredocWrittenToAShFileName(t *testing.T) {
	game, transcript := firstFixture(t)
	cmd := "python3 - <<'EOF' > out.sh\ngrep -n heroBox src/World.flix\nEOF"
	if deny, reason := runFirst(t, game, transcript, cmd); deny {
		t.Errorf("名前が .sh で終わるファイルへ書く script はシェルへ渡す形ではないはず: %s", reason)
	}
}
