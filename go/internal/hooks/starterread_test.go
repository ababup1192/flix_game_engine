package hooks

import (
	"encoding/json"
	"io/fs"
	"os"
	"os/exec"
	"path/filepath"
	"strings"
	"testing"
)

const starterReadRule = `{"minFiles": 2, "minLines": 150, "maxNames": 14, "maxChars": 3000,
 "message": "新しいゲームの雛形（まだ git で未変更の src/・test/ の {n} 本・{lines} 行）を丸ごと読もうとしています。書き直す前提なら全文は要りません。宣言の一覧:\n{list}\n次の 1 手: 直す所の本文だけ bin/fge refactor show <Mod.名前>・使う所は usages <Mod.名前>。全文が本当に要るなら、同じ cat をもう一度流せば通ります。"}`

// starterRoot は出荷の hooks.json の starterRead をテストの規約に差し替えた（withRule が偽なら抜いた）規約の置き場。
func starterRoot(t *testing.T, withRule bool) string {
	t.Helper()
	root := nudgeRoot(t)
	path := filepath.Join(root, RulesPath)
	data, _ := os.ReadFile(path)
	var js map[string]json.RawMessage
	if err := json.Unmarshal(data, &js); err != nil {
		t.Fatal(err)
	}
	if withRule {
		js["starterRead"] = json.RawMessage(starterReadRule)
	} else {
		delete(js, "starterRead")
	}
	out, _ := json.Marshal(js)
	os.WriteFile(path, out, 0o644)
	return root
}

func gitIn(t *testing.T, dir string, args ...string) {
	t.Helper()
	c := exec.Command("git", append([]string{"-C", dir, "-c", "user.name=t", "-c", "user.email=t@example.com", "-c", "commit.gpgsign=false"}, args...)...)
	if out, err := c.CombinedOutput(); err != nil {
		t.Fatalf("git %v: %v\n%s", args, err, out)
	}
}

// starterGame は game-starter の src・test を写したゲームを、ベンチの台と同じ 2 commit（雛形の根 + SPEC.md・AGENTS.md）の形で作る。
func starterGame(t *testing.T) (game, transcript string) {
	t.Helper()
	if _, err := exec.LookPath("git"); err != nil {
		t.Skip("git が無い")
	}
	game, transcript = firstFixture(t)
	tmpl := filepath.Join("..", "..", "..", "templates", "game-starter")
	for _, sub := range []string{"src", "test"} {
		base := filepath.Join(tmpl, sub)
		filepath.WalkDir(base, func(p string, d fs.DirEntry, err error) error {
			if err != nil || d.IsDir() {
				return err
			}
			rel, _ := filepath.Rel(tmpl, p)
			data, _ := os.ReadFile(p)
			os.MkdirAll(filepath.Join(game, filepath.Dir(rel)), 0o755)
			return os.WriteFile(filepath.Join(game, rel), data, 0o644)
		})
	}
	gitIn(t, game, "init", "-q")
	gitIn(t, game, "add", "-A")
	gitIn(t, game, "commit", "-q", "-m", "雛形")
	os.WriteFile(filepath.Join(game, "SPEC.md"), []byte("# spec\n"), 0o644)
	os.WriteFile(filepath.Join(game, "AGENTS.md"), []byte("# agents\n"), 0o644)
	gitIn(t, game, "add", "-A")
	gitIn(t, game, "commit", "-q", "-m", "ベンチの台")
	return game, transcript
}

func runStarter(t *testing.T, root, game, transcript, cmd string) (deny bool, reason string) {
	t.Helper()
	in, _ := json.Marshal(map[string]any{"session_id": "s1", "transcript_path": transcript, "cwd": game,
		"tool_name": "Bash", "tool_input": map[string]any{"command": cmd}})
	var out strings.Builder
	RunSearchFirst(&out, root, "", "", strings.NewReader(string(in)))
	var js struct {
		H struct {
			Decision string `json:"permissionDecision"`
			Reason   string `json:"permissionDecisionReason"`
		} `json:"hookSpecificOutput"`
	}
	json.Unmarshal([]byte(out.String()), &js)
	return js.H.Decision == "deny", js.H.Reason
}

const (
	e1FirstCat  = "cat src/Game.flix src/Main.flix src/World.flix src/Controls.flix src/Res.flix"
	e1SecondCat = "cat src/View.flix src/StarterPreview.flix src/ZOrder.flix src/doc/GameDoc.flix"
	e2GlobCat   = "cat src/View.flix src/doc/*.flix src/dev/*.flix src/dev/render/*.flix"
)

func TestStarterReadStopsTheSpikeCatsOfTheUntouchedStarter(t *testing.T) {
	game, transcript := starterGame(t)
	root := starterRoot(t, true)
	for _, c := range []string{e1FirstCat, e1SecondCat, e2GlobCat, "cd " + game + " && " + e1FirstCat} {
		deny, reason := runStarter(t, root, game, transcript, c)
		if !deny || !strings.HasPrefix(reason, starterReadMark) {
			t.Errorf("未変更の雛形の束の cat は止めるはず: %s\n%s", c, reason)
		}
	}
}

func TestStarterReadListsNamesThatShowAccepts(t *testing.T) {
	game, transcript := starterGame(t)
	_, reason := runStarter(t, starterRoot(t, true), game, transcript, e1FirstCat)
	for _, want := range []string{"src/World.flix（", "World.step（", "Game.app", "Main.flix（", ": main"} {
		if !strings.Contains(reason, want) {
			t.Errorf("一覧に %s が入るはず:\n%s", want, reason)
		}
	}
}

func TestStarterReadStopsTheCatAgainOnceTheRecordHasTheMark(t *testing.T) {
	game, transcript := starterGame(t)
	os.WriteFile(transcript, []byte(`{"content":"`+starterReadMark+`"}`+"\n"), 0o644)
	if deny, _ := runStarter(t, starterRoot(t, true), game, transcript, e1SecondCat); !deny {
		t.Error("記録に印があっても丸ごと読みは止めるはず")
	}
}

func TestStarterReadSecondReasonIsShortWithoutTheList(t *testing.T) {
	game, transcript := starterGame(t)
	os.WriteFile(transcript, []byte(`{"content":"`+starterReadMark+`"}`+"\n"), 0o644)
	_, reason := runStarter(t, starterRoot(t, true), game, transcript, e1SecondCat)
	if !strings.Contains(reason, "丸ごと読みは止めています") || strings.Contains(reason, "src/World.flix（") {
		t.Errorf("2 回目は一覧なしの短い文言のはず: %s", reason)
	}
}

func TestStarterReadLetsASingleCatThroughEvenAfterTheMark(t *testing.T) {
	game, transcript := starterGame(t)
	os.WriteFile(transcript, []byte(`{"content":"`+starterReadMark+`"}`+"\n"), 0o644)
	if deny, _ := runStarter(t, starterRoot(t, true), game, transcript, "cat src/World.flix"); deny {
		t.Error("1 本だけの cat は 2 回目でも通すはず")
	}
}

func TestStarterReadLetsOtherReadsThrough(t *testing.T) {
	game, transcript := starterGame(t)
	root := starterRoot(t, true)
	for _, c := range []string{"cat src/World.flix", "sed -n 40,219p src/View.flix", "cat src/*.flix | grep step", "ls src",
		"cat SPEC.md AGENTS.md", "cat src/ZOrder.flix src/Main.flix"} {
		if deny, reason := runStarter(t, root, game, transcript, c); deny && strings.HasPrefix(reason, starterReadMark) {
			t.Errorf("雛形の丸読みとして止めないはず: %s", c)
		}
	}
}

func TestStarterReadStopsAForLoopThatCatsTheListedFiles(t *testing.T) {
	game, transcript := starterGame(t)
	cmd := `for f in src/Game.flix src/Main.flix src/World.flix src/Controls.flix src/Res.flix; do echo "== $f"; cat "$f"; done`
	if deny, r := runStarter(t, starterRoot(t, true), game, transcript, cmd); !deny || !strings.HasPrefix(r, starterReadMark) {
		t.Errorf("for の列挙の cat は止めるはず: %s", r)
	}
}

func TestStarterReadStopsAForLoopOverAGlobWithBareVariable(t *testing.T) {
	game, transcript := starterGame(t)
	if deny, r := runStarter(t, starterRoot(t, true), game, transcript, `for f in src/*.flix; do cat $f; done`); !deny || !strings.HasPrefix(r, starterReadMark) {
		t.Errorf("for の glob の cat $f は止めるはず: %s", r)
	}
}

func TestStarterReadStopsAForLoopThatReadsWithWideSed(t *testing.T) {
	game, transcript := starterGame(t)
	if deny, r := runStarter(t, starterRoot(t, true), game, transcript, `for f in src/*.flix; do sed -n 1,400p "$f"; done`); !deny || !strings.HasPrefix(r, starterReadMark) {
		t.Errorf("for の広い sed は止めるはず: %s", r)
	}
}

func TestStarterReadLetsAForLoopThatCountsLinesThrough(t *testing.T) {
	game, transcript := starterGame(t)
	if deny, r := runStarter(t, starterRoot(t, true), game, transcript, `for f in src/*.flix; do wc -l "$f"; done`); deny && strings.HasPrefix(r, starterReadMark) {
		t.Error("wc -l は丸読みでないので止めないはず")
	}
}

func TestStarterReadLetsAForLoopThatGrepsThrough(t *testing.T) {
	game, transcript := starterGame(t)
	if deny, r := runStarter(t, starterRoot(t, true), game, transcript, `for f in src/*.flix; do grep -n def "$f"; done`); deny && strings.HasPrefix(r, starterReadMark) {
		t.Error("grep は丸読みでないので止めないはず")
	}
}

func TestStarterReadStopsASecondForLoopAfterTheMark(t *testing.T) {
	game, transcript := starterGame(t)
	os.WriteFile(transcript, []byte(`{"content":"`+starterReadMark+`"}`+"\n"), 0o644)
	if deny, _ := runStarter(t, starterRoot(t, true), game, transcript, `for f in src/*.flix; do cat "$f"; done`); !deny {
		t.Error("1 度止めた後の for の打ち直しも止めるはず")
	}
}

func TestStarterReadLetsTheCatThroughAfterAnEditInTheWorkTree(t *testing.T) {
	game, transcript := starterGame(t)
	world := filepath.Join(game, "src", "World.flix")
	data, _ := os.ReadFile(world)
	os.WriteFile(world, append(data, '\n'), 0o644)
	if deny, _ := runStarter(t, starterRoot(t, true), game, transcript, e1FirstCat); deny {
		t.Error("作業ツリーで書き換えた雛形の束は通すはず")
	}
}

func TestStarterReadLetsTheCatThroughAfterACommitOnTopOfTheRoot(t *testing.T) {
	game, transcript := starterGame(t)
	world := filepath.Join(game, "src", "World.flix")
	data, _ := os.ReadFile(world)
	os.WriteFile(world, append(data, '\n'), 0o644)
	gitIn(t, game, "commit", "-q", "-am", "World を直す")
	if deny, _ := runStarter(t, starterRoot(t, true), game, transcript, e1FirstCat); deny {
		t.Error("根の commit の後で変えた雛形の束は通すはず")
	}
}

func TestStarterReadLetsTheCatThroughWithoutGit(t *testing.T) {
	game, transcript := starterGame(t)
	os.RemoveAll(filepath.Join(game, ".git"))
	if deny, _ := runStarter(t, starterRoot(t, true), game, transcript, e1FirstCat); deny {
		t.Error("git で根の commit を読めなければ通すはず")
	}
}

func TestStarterReadDoesNothingWithoutTheRule(t *testing.T) {
	game, transcript := starterGame(t)
	if deny, _ := runStarter(t, starterRoot(t, false), game, transcript, e1FirstCat); deny {
		t.Error("hooks.json に starterRead が無いゲームでは何もしないはず")
	}
}

func TestStarterReadStopsAForLoopWhoseVariableSitsInsideThePath(t *testing.T) {
	game, transcript := starterGame(t)
	cmd := `for f in Game Main World Controls Res; do echo "=== $f"; cat src/$f.flix; done 2>&1 | head -300`
	if deny, r := runStarter(t, starterRoot(t, true), game, transcript, cmd); !deny || !strings.HasPrefix(r, starterReadMark) {
		t.Errorf("変数がパスの途中にある for ループの丸読みも止めるはず: deny=%v %s", deny, r)
	}
}

func TestStarterReadIsOnInTheShippedRules(t *testing.T) {
	game, transcript := starterGame(t)
	if deny, r := runStarter(t, nudgeRoot(t), game, transcript, e1FirstCat); !deny || !strings.HasPrefix(r, starterReadMark) {
		t.Errorf("出荷の hooks.json では雛形の丸読みを止めるはず: %s", r)
	}
}
