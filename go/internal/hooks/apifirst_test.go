package hooks

// 何を守るか: ゲームの担当が engine の .flix を直に読もうとした最初の 1 回は api の節を返して止め、
// 同じ Mod の 2 回目は通し、歯止めや条件を外れたら今までの止め（read guard・lineRead・search-first）へ返すこと。

import (
	"encoding/json"
	"fmt"
	"os"
	"path/filepath"
	"strings"
	"testing"
)

const apiDigestFixture = "## TextDraw — `engine_world/src/TextDraw.flix`\n" +
	"- 幅。\n  `pub def width(text: String): Float64`\n" +
	"- `wrapWidth` で折り返した寸法。\n  `pub def wrappedSize(text: String, wrapWidth: Float64): Vec2.Vec2`\n" +
	"\n## Draw — `engine_world/src/Draw.flix`\n- 描く。\n  `pub def drawIt(): Int32`\n" +
	"\n## App — `engine_world/src/App.flix`\n- 動かす。\n  `pub def run(): Int32`\n" +
	"\n## App.RemoteDebug — `engine_world/src/App/RemoteDebug.flix`\n- 遠隔。\n  `pub def attach(): Int32`\n"

// apiEngine は節つきの digest と、300 行を超える .flix を持つ偽の engine。
func apiEngine(t *testing.T, extraDigest string) string {
	t.Helper()
	engine := t.TempDir()
	writeFile(t, filepath.Join(engine, "docs", "api-digest", "w.md"), apiDigestFixture+extraDigest)
	big := strings.Repeat("// 行\n", 400)
	for _, f := range []string{"TextDraw", "Draw", "App", "App/RemoteDebug", "Plain"} {
		writeFile(t, filepath.Join(engine, "engine_world", "src", f+".flix"), big)
	}
	return engine
}

func transcriptWith(t *testing.T, marks ...string) string {
	t.Helper()
	body := `{"type":"user"}` + "\n"
	for _, m := range marks {
		// 同じ理由は tool_result と表示用で 2 回入る。
		body += `{"x":"` + apiMarkPrefix + m + `] ..."}` + "\n" + `{"y":"` + apiMarkPrefix + m + `] ..."}` + "\n"
	}
	path := filepath.Join(t.TempDir(), "s1.jsonl")
	writeFile(t, path, body)
	return path
}

type ownerRun struct {
	deny      string
	guardCode int
}

// runBoth は同じ呼びを search-first と read guard に流す（別プロセスで並ぶ 2 つが同じ判定をするか見る）。
func runBoth(t *testing.T, tool string, input map[string]any, cwd, projectDir, transcript string) ownerRun {
	t.Helper()
	root := nudgeRoot(t)
	payload := map[string]any{"session_id": "s1", "transcript_path": transcript, "cwd": cwd, "tool_name": tool, "tool_input": input}
	data, _ := json.Marshal(payload)
	var out strings.Builder
	RunSearchFirst(&out, root, projectDir, "", strings.NewReader(string(data)))
	var res ownerRun
	if out.Len() > 0 {
		var js struct {
			H struct {
				Decision string `json:"permissionDecision"`
				Reason   string `json:"permissionDecisionReason"`
			} `json:"hookSpecificOutput"`
		}
		if err := json.Unmarshal([]byte(out.String()), &js); err != nil || js.H.Decision != "deny" {
			t.Fatalf("deny 以外の出力: %q", out.String())
		}
		res.deny = js.H.Reason
	}
	var e strings.Builder
	res.guardCode = RunReadGuard(&e, root, projectDir, "", strings.NewReader(string(data)))
	return res
}

func bash(cmd string) map[string]any { return map[string]any{"command": cmd} }

func TestApiFirstStopsFirstReadWithTheSection(t *testing.T) {
	engine, game := apiEngine(t, ""), t.TempDir()
	file := filepath.Join(engine, "engine_world", "src", "TextDraw.flix")
	forms := map[string]struct {
		tool  string
		input map[string]any
	}{
		"Read":     {"Read", map[string]any{"file_path": file}},
		"grep":     {"Bash", bash(`grep -n "pub def" ` + file)},
		"sed":      {"Bash", bash("sed -n 17,60p " + file)},
		"cat":      {"Bash", bash("cat " + file)},
		"head":     {"Bash", bash("head -n 40 " + file)},
		"Grep":     {"Grep", map[string]any{"pattern": "pub def", "path": file}},
		"relative": {"Bash", bash("cd " + filepath.Dir(file) + " && cat TextDraw.flix")},
	}
	for name, f := range forms {
		got := runBoth(t, f.tool, f.input, game, game, transcriptWith(t))
		if !strings.Contains(got.deny, "wrappedSize") || !strings.Contains(got.deny, "[fge api: TextDraw]") {
			t.Errorf("%s: 節を理由に入れて止める: %q", name, got.deny)
		}
		if got.guardCode != 0 {
			t.Errorf("%s: 止める回は read guard が重ねて止めない（code=%d）", name, got.guardCode)
		}
	}
}

func TestApiFirstLetsMarkedModThroughButGuardsBroadBashReads(t *testing.T) {
	engine, game := apiEngine(t, ""), t.TempDir()
	file := filepath.Join(engine, "engine_world", "src", "TextDraw.flix")
	tr := transcriptWith(t, "TextDraw")
	cases := []struct {
		name  string
		tool  string
		input map[string]any
		guard int
	}{
		{"Read offset/limit", "Read", map[string]any{"file_path": file, "offset": 10, "limit": 5000}, 0},
		{"Read 範囲なし", "Read", map[string]any{"file_path": file}, 0},
		{"sed 150 行以下", "Bash", bash("sed -n 17,60p " + file), 0},
		{"sed 150 行超", "Bash", bash("sed -n 1,200p " + file), 2},
		{"cat", "Bash", bash("cat " + file), 2},
		{"head -n 大", "Bash", bash("head -n 400 " + file), 2},
	}
	for _, c := range cases {
		got := runBoth(t, c.tool, c.input, game, game, tr)
		if got.deny != "" || got.guardCode != c.guard {
			t.Errorf("%s: deny=%q guard=%d（want guard=%d）", c.name, got.deny, got.guardCode, c.guard)
		}
	}
}

func TestApiFirstOtherModStillStopsAndAppMarkDoesNotCoverChild(t *testing.T) {
	engine, game := apiEngine(t, ""), t.TempDir()
	tr := transcriptWith(t, "App")
	if got := runBoth(t, "Read", map[string]any{"file_path": filepath.Join(engine, "engine_world", "src", "App", "RemoteDebug.flix")}, game, game, tr); !strings.Contains(got.deny, "attach") {
		t.Errorf("[fge api: App] では App.RemoteDebug は止まる: %q", got.deny)
	}
	if got := runBoth(t, "Read", map[string]any{"file_path": filepath.Join(engine, "engine_world", "src", "TextDraw.flix")}, game, game, tr); got.deny == "" {
		t.Errorf("別の Mod は止まる")
	}
}

func TestApiFirstFallsBackToUsualStopsAtLimitAndWhenTranscriptUnreadable(t *testing.T) {
	engine, game := apiEngine(t, ""), t.TempDir()
	file := filepath.Join(engine, "engine_world", "src", "TextDraw.flix")
	six := transcriptWith(t, "A1", "A2", "A3", "A4", "A5", "A6")
	got := runBoth(t, "Bash", bash("cat "+file), game, game, six)
	if got.deny != "" || got.guardCode != 2 {
		t.Errorf("6 個で歯止め: 7 個目は read guard が止める deny=%q code=%d", got.deny, got.guardCode)
	}
	got = runBoth(t, "Bash", bash("cat "+file), game, game, filepath.Join(t.TempDir(), "none.jsonl"))
	if got.deny != "" || got.guardCode != 2 {
		t.Errorf("記録が読めない時は今まで通り: deny=%q code=%d", got.deny, got.guardCode)
	}
	same := transcriptWith(t, "A1", "A1", "A1")
	if got := runBoth(t, "Bash", bash("cat "+file), game, game, same); got.deny == "" {
		t.Errorf("同じ印が何度入っても 1 つと数える")
	}
}

func TestApiFirstDoesNothingForEngineSessionOrUnknownProject(t *testing.T) {
	engine, game := apiEngine(t, ""), t.TempDir()
	file := filepath.Join(engine, "engine_world", "src", "TextDraw.flix")
	if got := runBoth(t, "Bash", bash("cat "+file), engine, engine, transcriptWith(t)); got.deny != "" || got.guardCode != 2 {
		t.Errorf("engine のセッションは api-first なし（read guard は今まで通り）: %+v", got)
	}
	if got := runBoth(t, "Bash", bash("cat "+file), engine, game, transcriptWith(t)); got.deny == "" {
		t.Errorf("cwd が engine でもゲームの担当なら止まる")
	}
	if got := runBoth(t, "Bash", bash("cat "+file), game, "", transcriptWith(t)); got.deny != "" {
		t.Errorf("環境変数が空なら何もしない")
	}
}

func TestApiFirstMatchesWholeRelativePathOnly(t *testing.T) {
	engine, game := apiEngine(t, ""), t.TempDir()
	got := runBoth(t, "Read", map[string]any{"file_path": filepath.Join(engine, "engine_world", "src", "Draw.flix")}, game, game, transcriptWith(t))
	if !strings.Contains(got.deny, "[fge api: Draw]") || strings.Contains(got.deny, "wrappedSize") {
		t.Errorf("Draw.flix は Draw の節だけ: %q", got.deny)
	}
	for name, f := range map[string]string{
		"節の無い .flix": filepath.Join(engine, "engine_world", "src", "Plain.flix"),
		"変数":         "$ENGINE/engine_world/src/TextDraw.flix",
		"glob":       filepath.Join(engine, "engine_world", "src", "*.flix"),
		"文書":         filepath.Join(engine, "docs", "api-digest", "w.md"),
	} {
		if got := runBoth(t, "Bash", bash("cat "+f), game, game, transcriptWith(t)); got.deny != "" {
			t.Errorf("%s は持ち主なし: %q", name, got.deny)
		}
	}
}

func TestApiFirstStopsTwoModsInOneReason(t *testing.T) {
	engine, game := apiEngine(t, ""), t.TempDir()
	src := filepath.Join(engine, "engine_world", "src")
	got := runBoth(t, "Bash", bash("cat "+filepath.Join(src, "TextDraw.flix")+" "+filepath.Join(src, "Draw.flix")), game, game, transcriptWith(t))
	if !strings.Contains(got.deny, "[fge api: TextDraw]") || !strings.Contains(got.deny, "[fge api: Draw]") {
		t.Errorf("2 つの Mod が 1 回の理由に入る: %q", got.deny)
	}
}

func TestApiFirstReasonStaysWithinMaxChars(t *testing.T) {
	var b strings.Builder
	b.WriteString("\n## Scene3d — `engine_world/src/Plain.flix`\n")
	for i := 0; i < 300; i++ {
		fmt.Fprintf(&b, "- 説明 %d。\n  `pub def f%d(a: Int32, b: Int32, c: String): Int32`\n", i, i)
	}
	engine, game := apiEngine(t, b.String()), t.TempDir()
	got := runBoth(t, "Read", map[string]any{"file_path": filepath.Join(engine, "engine_world", "src", "Plain.flix")}, game, game, transcriptWith(t))
	if n := len([]rune(got.deny)); n == 0 || n > 3200 {
		t.Errorf("理由は 3,000 字ほど以内: %d 字", n)
	}
}

// 配る settings は hook-search-first に Read を渡す（Read の file_path を api-first が見るため）。
// engine 自身の .claude/settings.json は対象外（projectDir が docs/api-digest を持つので何もせず、足すと Read のたびに hook が 1 本増えるだけ）。
func TestShippedSettingsRouteReadToSearchFirst(t *testing.T) {
	for _, rel := range []string{"agents-pack/settings.json", "agents-pack/workspace/settings.json"} {
		data, err := os.ReadFile(filepath.Join(repoRoot(), rel))
		if err != nil {
			t.Fatal(err)
		}
		var js struct {
			Hooks struct {
				PreToolUse []struct {
					Matcher string `json:"matcher"`
					Hooks   []struct {
						Command string `json:"command"`
					} `json:"hooks"`
				} `json:"PreToolUse"`
			} `json:"hooks"`
		}
		if err := json.Unmarshal(data, &js); err != nil {
			t.Fatal(err)
		}
		ok := false
		for _, g := range js.Hooks.PreToolUse {
			for _, h := range g.Hooks {
				if strings.Contains(h.Command, "hook-search-first") && strings.Contains(g.Matcher, "Read") {
					ok = true
				}
			}
		}
		if !ok {
			t.Errorf("%s: hook-search-first の matcher に Read がない", rel)
		}
	}
}
