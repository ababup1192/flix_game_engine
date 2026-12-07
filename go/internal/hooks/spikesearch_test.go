package hooks

import (
	"encoding/json"
	"os"
	"path/filepath"
	"strings"
	"testing"
)

type spikeCommand struct {
	Spike     string `json:"spike"`
	Kind      string `json:"kind"`
	Cmd       string `json:"cmd"`
	Nudge     bool   `json:"nudge"`
	FirstDeny bool   `json:"firstDeny"`
	Context   bool   `json:"context"`
	Fix       string `json:"fix"`
	Note      string `json:"note"`
}

func loadSpikeCommands(t *testing.T) []spikeCommand {
	t.Helper()
	data, err := os.ReadFile(filepath.Join("testdata", "spike_search_commands.json"))
	if err != nil {
		t.Fatal(err)
	}
	var doc struct {
		Commands []spikeCommand `json:"commands"`
	}
	if err := json.Unmarshal(data, &doc); err != nil {
		t.Fatal(err)
	}
	return doc.Commands
}

func TestSpikeCommandsGetTheNudgeOnlyForRealNameSearches(t *testing.T) {
	game, _ := firstFixture(t)
	for _, c := range loadSpikeCommands(t) {
		p := Payload{"cwd": game, "tool_input": map[string]any{"command": c.Cmd}}
		if got := NameSearchOnFlix(p, ".flix"); got != c.Nudge {
			t.Errorf("%s %s（%s・直し %s）: 知らせは %v のはず（%v）\n%s", c.Spike, c.Kind, c.Note, c.Fix, c.Nudge, got, firstLine(c.Cmd))
		}
	}
}

func TestSpikeCommandsAreStoppedOnlyWhenNothingIsWritten(t *testing.T) {
	for _, c := range loadSpikeCommands(t) {
		game, transcript := firstFixture(t)
		decision, text := runFirstRaw(t, game, transcript, c.Cmd)
		if (decision == "deny") != c.FirstDeny {
			t.Errorf("%s %s（%s）: 止めるのは %v のはず（%q）\n%s", c.Spike, c.Kind, c.Note, c.FirstDeny, decision, firstLine(c.Cmd))
		}
		if gotCtx := decision == "" && strings.Contains(text, searchFirstMark); gotCtx != c.Context {
			t.Errorf("%s %s（%s）: 索引の答えを添えて通すのは %v のはず\n%s", c.Spike, c.Kind, c.Note, c.Context, firstLine(c.Cmd))
		}
	}
}

func TestMixesWritesSeesWritesButNotReadsAndLogFilters(t *testing.T) {
	writes := []string{"python3 - <<'EOF'\nprint(1)\nEOF", "sed -i '' 's/a/b/' src/World.flix", "echo x > out.txt",
		"bin/fge check 2>&1 | tee log.txt", "cp a b", "python3.12 gen.py", "cat > src/A.flix <<'EOF'\nmod A {}\nEOF"}
	for _, c := range writes {
		if !mixesWrites(c, []string{"tee", "cp", "python*"}) {
			t.Errorf("書き込みと見るはず: %s", c)
		}
	}
	reads := []string{"bin/fge check 2>&1 | grep -v View.flix", "grep -rn 'x' src 2>/dev/null", "grep -n '=>' src/World.flix",
		"bash <<'EOF'\ngrep -rn enterFight src\nEOF", "sed -n 1,40p src/World.flix", "ls >&2"}
	for _, c := range reads {
		if mixesWrites(c, []string{"tee", "cp", "python*"}) {
			t.Errorf("書き込みと見ないはず: %s", c)
		}
	}
}

func runFirstRaw(t *testing.T, game, transcript, cmd string) (decision, text string) {
	t.Helper()
	in, _ := json.Marshal(map[string]any{"session_id": "s1", "transcript_path": transcript, "cwd": game,
		"tool_name": "Bash", "tool_input": map[string]any{"command": cmd}})
	var out strings.Builder
	RunSearchFirst(&out, nudgeRoot(t), "", "", strings.NewReader(string(in)))
	var js struct {
		H struct {
			Decision string `json:"permissionDecision"`
			Reason   string `json:"permissionDecisionReason"`
			Context  string `json:"additionalContext"`
		} `json:"hookSpecificOutput"`
	}
	json.Unmarshal([]byte(out.String()), &js)
	return js.H.Decision, js.H.Reason + js.H.Context
}

func firstLine(s string) string {
	if i := strings.Index(s, "\n"); i >= 0 {
		return s[:i] + " …"
	}
	return s
}
