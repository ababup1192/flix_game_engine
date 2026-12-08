package precommit

import (
	"encoding/json"
	"os"
	"os/exec"
	"path/filepath"
	"strings"
	"testing"
)

func earlyGit(t *testing.T, root string, args ...string) {
	t.Helper()
	if out, err := exec.Command("git", append([]string{"-C", root}, args...)...).CombinedOutput(); err != nil {
		t.Fatalf("git %v: %v %s", args, err, out)
	}
}

func earlyWrite(t *testing.T, root, rel, body string) {
	t.Helper()
	p := filepath.Join(root, filepath.FromSlash(rel))
	if err := os.MkdirAll(filepath.Dir(p), 0o755); err != nil {
		t.Fatal(err)
	}
	if err := os.WriteFile(p, []byte(body), 0o644); err != nil {
		t.Fatal(err)
	}
}

// earlyRepo は HEAD に 1 コミットある根（作業ツリーの差を HEAD と比べるため）。
func earlyRepo(t *testing.T) string {
	t.Helper()
	root := fakeRepo(t)
	earlyWrite(t, root, "src/A.flix", "mod A {}\n")
	earlyGit(t, root, "init", "-q")
	earlyGit(t, root, "add", ".")
	earlyGit(t, root, "-c", "user.name=t", "-c", "user.email=t@t", "commit", "-qm", "base")
	return root
}

type earlyCall struct{ args []string }

func recordingLints(t *testing.T, calls map[string]*earlyCall, failing map[string]string) map[string]Lint {
	t.Helper()
	m := map[string]Lint{}
	rules, err := LoadRules(repoRoot(t))
	if err != nil {
		t.Fatal(err)
	}
	for _, c := range rules.Checks {
		sub := c.Sub
		m[sub] = func(out, errOut *strings.Builder, args []string) int {
			calls[sub] = &earlyCall{args: args}
			if body, ok := failing[sub]; ok {
				errOut.WriteString(body)
				return 1
			}
			return 0
		}
	}
	return m
}

func earlyRun(t *testing.T, root string, args []string, lints map[string]Lint, asJSON bool) (string, int) {
	t.Helper()
	var parent, child, childErr strings.Builder
	code, err := Run(&parent, Options{Root: root, Args: args, Stdout: &child, Stderr: &childErr, Lints: lints, JSON: asJSON, Early: true})
	if err != nil {
		t.Fatalf("Run: %v", err)
	}
	return child.String(), code
}

func TestEarlyRunsOnlyEarlyChecksOnChangedFlixNotStaged(t *testing.T) {
	root := earlyRepo(t)
	earlyWrite(t, root, "src/A.flix", "mod A { def x(): Int32 = 1 }\n") // add していない
	calls := map[string]*earlyCall{}
	earlyRun(t, root, nil, recordingLints(t, calls, nil), false)
	if c := calls["value-discard"]; c == nil || strings.Join(c.args, " ") != "src/A.flix" {
		t.Fatalf("変えた .flix を渡す: %+v", c)
	}
	if c := calls["quadratic"]; c == nil || strings.Join(c.args, " ") != "--diff-base HEAD src/A.flix" {
		t.Fatalf("pass none は --diff-base HEAD と絞り込みのパス: %+v", c)
	}
	for _, off := range []string{"view", "tailcall-loop", "hoist"} {
		if calls[off] != nil {
			t.Errorf("early の欄が無い検査 %s は流さない", off)
		}
	}
}

func TestEarlySeesUntrackedFlix(t *testing.T) {
	root := earlyRepo(t)
	earlyWrite(t, root, "src/New.flix", "mod New {}\n")
	calls := map[string]*earlyCall{}
	earlyRun(t, root, nil, recordingLints(t, calls, nil), false)
	if c := calls["value-discard"]; c == nil || !strings.Contains(strings.Join(c.args, " "), "src/New.flix") {
		t.Fatalf("追跡外の .flix も渡す: %+v", c)
	}
}

func TestEarlyFilesFlagLimitsToGivenFiles(t *testing.T) {
	root := earlyRepo(t)
	earlyWrite(t, root, "src/A.flix", "mod A { }\n")
	earlyWrite(t, root, "src/Other.flix", "mod Other {}\n")
	calls := map[string]*earlyCall{}
	earlyRun(t, root, []string{"--files", "src/A.flix"}, recordingLints(t, calls, nil), false)
	if c := calls["value-discard"]; c == nil || strings.Join(c.args, " ") != "src/A.flix" {
		t.Fatalf("他の担当の変更を自分の件にしない: %+v", c)
	}
}

func TestEarlyJSONShrinksStopsToRuleCountSitesHint(t *testing.T) {
	root := earlyRepo(t)
	earlyWrite(t, root, "src/A.flix", "mod A { }\n")
	failing := map[string]string{
		"forbid":        "!! src/A.flix:12 [list-sort-quadratic] List.sort\n!! src/A.flix:30 [list-sort-quadratic] List.sort\n   代わりに: Sort.sortStableBy(鍵の関数, 列)\n[lint-forbid] 2 件。\n",
		"value-discard": "!! src/A.flix:88 値を let _ = で捨てています: let _ = b\n値を使うか、返す\n",
	}
	out, code := earlyRun(t, root, nil, recordingLints(t, map[string]*earlyCall{}, failing), true)
	if code != 1 {
		t.Fatalf("止めたら 1: %d", code)
	}
	var rep EarlyReport
	if err := json.Unmarshal([]byte(out), &rep); err != nil {
		t.Fatalf("%v: %q", err, out)
	}
	got := map[string]EarlyStop{}
	for _, s := range rep.Stops {
		got[s.ID] = s
	}
	if s := got["list-sort-quadratic"]; s.Count != 2 || s.Sites[0] != "src/A.flix:12" || s.Hint != "Sort.sortStableBy(鍵の関数, 列)" {
		t.Errorf("forbid は規則の id ごと: %+v", s)
	}
	if s := got["value-discard"]; s.Count != 1 || s.Sites[0] != "src/A.flix:88" || s.Hint != "値を使うか、返す" {
		t.Errorf("%+v", s)
	}
}

func TestEarlyNeverStartsMakeOrProjectSteps(t *testing.T) {
	root := earlyRepo(t)
	marker := filepath.Join(root, "ran-make")
	earlyWrite(t, root, "Makefile", "precommit-local:\n\ttouch "+marker+"\n")
	earlyWrite(t, root, "project.json", `{"precommit":["flix-nothing"]}`)
	earlyWrite(t, root, "src/A.flix", "mod A { }\n")
	earlyRun(t, root, nil, recordingLints(t, map[string]*earlyCall{}, nil), false)
	if _, err := os.Stat(marker); err == nil {
		t.Fatal("early は make も project.json の steps も起こさない")
	}
	if _, err := os.Stat(filepath.Join(root, LogPath)); err == nil {
		t.Fatal("build/precommit.log を上書きしない")
	}
}

func TestEarlyChecksFallBackToDefaultIDsWithoutEarlyField(t *testing.T) {
	rules, err := LoadRules(repoRoot(t))
	if err != nil {
		t.Fatal(err)
	}
	for i := range rules.Checks {
		rules.Checks[i].Early = nil
	}
	var ids []string
	for _, c := range rules.EarlyChecks() {
		ids = append(ids, c.ID)
	}
	if strings.Join(ids, ",") != "flix-reserved,value-discard,forbid,quadratic,view-perf,state-shape,doc-refs" {
		t.Fatalf("%v", ids)
	}
}

func TestEarlyFieldWinsOverDefaultIDs(t *testing.T) {
	yes, no := true, false
	r := &Rules{Checks: []Check{{ID: "value-discard", Early: &no}, {ID: "view", Early: &yes}}}
	got := r.EarlyChecks()
	if len(got) != 1 || got[0].ID != "view" {
		t.Fatalf("%+v", got)
	}
}

func TestEarlyFieldMustBeBool(t *testing.T) {
	root := fakeRepo(t)
	path := filepath.Join(root, RulesPath)
	data, _ := os.ReadFile(path)
	broken := strings.Replace(string(data), `"early": true`, `"early": "yes"`, 1)
	if broken == string(data) {
		t.Fatal("precommit.json に early の欄が無い")
	}
	os.WriteFile(path, []byte(broken), 0o644)
	if _, err := LoadRules(root); err == nil {
		t.Fatal("early が真偽値でないのに読めた")
	}
}

func TestShippedEarlyChecksAreTheFastGoOnes(t *testing.T) {
	rules, err := LoadRules(repoRoot(t))
	if err != nil {
		t.Fatal(err)
	}
	var ids []string
	for _, c := range rules.EarlyChecks() {
		ids = append(ids, c.ID)
	}
	if strings.Join(ids, ",") != "flix-reserved,value-discard,forbid,quadratic,view-perf,state-shape,doc-refs" {
		t.Fatalf("%v", ids)
	}
}

func TestEarlyWorksInRepoWithoutHead(t *testing.T) {
	root := fakeRepo(t)
	earlyGit(t, root, "init", "-q")
	earlyWrite(t, root, "src/A.flix", "mod A {}\n")
	calls := map[string]*earlyCall{}
	_, code := earlyRun(t, root, nil, recordingLints(t, calls, nil), false)
	if code != 0 || calls["value-discard"] == nil || !strings.Contains(strings.Join(calls["value-discard"].args, " "), "src/A.flix") {
		t.Fatalf("HEAD が無くても追跡外を見る: code=%d %+v", code, calls["value-discard"])
	}
	earlyGit(t, root, "add", ".")
	calls = map[string]*earlyCall{}
	earlyRun(t, root, nil, recordingLints(t, calls, nil), false)
	if calls["value-discard"] == nil {
		t.Fatal("HEAD が無くステージ済みでも見る")
	}
}

func TestEarlyFollowsRenameAndSkipsDeleted(t *testing.T) {
	root := earlyRepo(t)
	earlyWrite(t, root, "src/Gone.flix", "mod Gone {}\n")
	earlyGit(t, root, "add", ".")
	earlyGit(t, root, "-c", "user.name=t", "-c", "user.email=t@t", "commit", "-qm", "two")
	earlyGit(t, root, "mv", "src/A.flix", "src/R.flix")
	os.Remove(filepath.Join(root, "src/Gone.flix"))
	calls := map[string]*earlyCall{}
	earlyRun(t, root, nil, recordingLints(t, calls, nil), false)
	got := strings.Join(calls["value-discard"].args, " ")
	if got != "src/R.flix" {
		t.Fatalf("rename は新しい名前・消した物は渡さない: %q", got)
	}
}

func TestEarlyReadsDocRefsOutputAsOneSite(t *testing.T) {
	body := "[doc-refs] 文書 0 本・.flix のコメント 1 本・名前 0・パス 1 を確かめた（宣言 4・字の索引（src の宣言））\n" +
		"  見つからない 1 件（名前 0・ファイル 1・行 0）\n" +
		"  fail: 触った .flix の.flix のコメントで見つからない物が HEAD より 1 件増えた\n" +
		"  fix: 今の名前・パスへ直す（行の番号でなく名前で指すと古びない）\n" +
		"  src/A.flix:1  src/Zzz.flix  ファイルが無い\n" +
		"next: bin/fge doc-refs src/A.flix\n"
	got := earlyStopsOf(section{id: "doc-refs", code: 1, body: body})
	if len(got) != 1 || got[0].Count != 1 || got[0].Sites[0] != "src/A.flix:1" || !strings.HasPrefix(got[0].Hint, "今の名前・パスへ直す") {
		t.Fatalf("%+v", got)
	}
}

func TestEarlyReportsSkippedViewPerfAsNote(t *testing.T) {
	root := earlyRepo(t)
	earlyWrite(t, root, "src/A.flix", "mod A { }\n")
	lints := recordingLints(t, map[string]*earlyCall{}, nil)
	lints["view-perf"] = func(out, errOut *strings.Builder, args []string) int {
		out.WriteString("[lint-view-perf] . は索引を作れないので飛ばしました (索引が古い)\n")
		return 0
	}
	out, code := earlyRun(t, root, nil, lints, true)
	var rep EarlyReport
	if json.Unmarshal([]byte(out), &rep) != nil || code != 0 || len(rep.Notes) != 1 || !strings.Contains(rep.Notes[0], "飛ばしました") {
		t.Fatalf("code=%d %q", code, out)
	}
}

func TestEarlyReportJSONMatchesHooksTestdata(t *testing.T) {
	golden, err := os.ReadFile(filepath.Join("..", "hooks", "testdata", "early-report.json"))
	if err != nil {
		t.Fatal(err)
	}
	got, _ := json.Marshal(EarlyReport{
		Stops:   []EarlyStop{{ID: "quadratic", Count: 2, Sites: []string{"src/A.flix:4"}, Hint: "h"}},
		Seconds: 0.5, Notes: []string{"n"},
	})
	if string(got) != strings.TrimSpace(string(golden)) {
		t.Fatalf("hooks が読む形とずれた（internal/hooks/testdata/early-report.json も直す）:\n%s\n%s", got, golden)
	}
}
