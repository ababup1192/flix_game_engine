package gates

import (
	"io"
	"os"
	"os/exec"
	"path/filepath"
	"strings"
	"sync"
	"testing"
	"time"
)

// batch の中の Find は、門が何本あってもファイルを 1 回しか読まない。
func TestBatchReadsLedgerFileOnce(t *testing.T) {
	st := &fakeState{tree: "t1", clean: true}
	ran := 0
	var mu sync.Mutex
	r := &Runner{Out: io.Discard, Err: io.Discard, Jobs: 3}
	r.ExecTo = func(line []string, o, e io.Writer) (int, bool) {
		mu.Lock()
		ran++
		mu.Unlock()
		return 0, false
	}
	r.Ledger = &Ledger{Path: filepath.Join(t.TempDir(), "p.tsv"), State: st.get}
	gs := []Gate{{ID: "a", Make: "a", Writes: []string{"x"}}, {ID: "b", Make: "b", Writes: []string{"y"}}, {ID: "c", Make: "c", Writes: []string{"z"}}}
	r.Run(gs, "", nil, false)
	r.Ledger.fileReads = 0
	r.Run(gs, "", nil, false)
	if r.Ledger.fileReads != 1 {
		t.Errorf("batch の中で読んだ回数 = %d（1 回のはず）", r.Ledger.fileReads)
	}
	if ran != 3 {
		t.Errorf("2 回目は全部「済み」のはず: ran=%d", ran)
	}
}

// Snapshot の間に Add した行は、次の Find と Latest に見える。Release の後はファイルを読む。
func TestSnapshotSeesRowsAddedByItself(t *testing.T) {
	l := &Ledger{Path: filepath.Join(t.TempDir(), "p.tsv")}
	l.Snapshot()
	if _, ok := l.Find("t1", "a", ""); ok {
		t.Fatal("空のledgerに行がある")
	}
	if err := l.Add(Entry{Tree: "t1", Gate: "a", Args: "", At: time.Now(), Secs: 3}); err != nil {
		t.Fatal(err)
	}
	if e, ok := l.Find("t1", "a", ""); !ok || e.Secs != 3 {
		t.Errorf("自分で書いた行が Find に見えない: %v %v", e, ok)
	}
	if _, ok := l.Latest("a", ""); !ok {
		t.Error("自分で書いた行が Latest に見えない")
	}
	l.Release()
	if _, ok := l.Find("t1", "a", ""); !ok {
		t.Error("Release の後にファイルから読めない")
	}
}

// fakeState は木のハッシュと汚れを差し替えられる State。
type fakeState struct {
	tree  string
	clean bool
}

func (f *fakeState) get() (string, bool, error) { return f.tree, f.clean, nil }

func ledgerRunner(t *testing.T, fe *fakeExec, st *fakeState) (*Runner, *strings.Builder) {
	t.Helper()
	var out strings.Builder
	r := &Runner{Out: &out, Err: &out, Exec: fe.run}
	r.Ledger = &Ledger{Path: filepath.Join(t.TempDir(), "passed.tsv"), State: st.get}
	return r, &out
}

// 緑の門はledgerへ書かれ、同じ木の次の回は流さず「済み」になる。
func TestGreenGateIsSkippedOnTheSameTree(t *testing.T) {
	fe := &fakeExec{}
	st := &fakeState{tree: "t1", clean: true}
	r, _ := ledgerRunner(t, fe, st)
	gs := []Gate{{ID: "a", Make: "a"}}
	r.Run(gs, "", nil, false)
	r2 := &Runner{Out: io.Discard, Err: io.Discard, Exec: fe.run, Ledger: r.Ledger}
	code := r2.Run(gs, "", nil, false)
	if code != 0 || len(fe.ran) != 1 || len(r2.UsedIDs()) != 1 {
		t.Errorf("code=%d ran=%v used=%v", code, fe.ran, r2.UsedIDs())
	}
}

// 汚れた木ではledgerを読まず、書きもしない。
func TestDirtyTreeNeitherReadsNorWritesTheLedger(t *testing.T) {
	fe := &fakeExec{}
	st := &fakeState{tree: "t1", clean: false}
	r, _ := ledgerRunner(t, fe, st)
	gs := []Gate{{ID: "a", Make: "a"}}
	r.Run(gs, "", nil, false)
	st.clean = true
	r.Run(gs, "", nil, false)
	if len(fe.ran) != 2 {
		t.Errorf("汚れた木の緑がledgerに入った: ran=%v", fe.ran)
	}
}

// 木が違えば流し直す。引数が違っても流し直す。
func TestOtherTreeOrArgsRunAgain(t *testing.T) {
	fe := &fakeExec{}
	st := &fakeState{tree: "t1", clean: true}
	r, _ := ledgerRunner(t, fe, st)
	gs := []Gate{{ID: "a", Make: "a"}}
	r.Run(gs, "", []string{"K=1"}, false)
	r.Run(gs, "", []string{"K=2"}, false)
	st.tree = "t2"
	r.Run(gs, "", []string{"K=1"}, false)
	if len(fe.ran) != 3 {
		t.Errorf("ran=%v", fe.ran)
	}
}

// 赤・noReuse・流している間に木が変わった回はledgerへ書かない。
func TestRedNoReuseAndMovingTreeAreNotRecorded(t *testing.T) {
	fe := &fakeExec{codes: map[string]int{"red": 1}}
	st := &fakeState{tree: "t1", clean: true}
	r, _ := ledgerRunner(t, fe, st)
	r.NoReuse = map[string]string{"side": "副作用が目的"}
	gs := []Gate{{ID: "red", Make: "red"}, {ID: "side", Make: "side"}}
	r.Run(gs, "", nil, false)
	r.Run(gs, "", nil, false)
	if len(fe.ran) != 4 {
		t.Errorf("ran=%v", fe.ran)
	}
	moving := &moveExec{st: st}
	r.Exec = moving.run
	r.Run([]Gate{{ID: "m", Make: "m"}}, "", nil, false)
	r.Exec = fe.run
	fe.ran = nil
	r.Run([]Gate{{ID: "m", Make: "m"}}, "", nil, false)
	if len(fe.ran) != 1 {
		t.Errorf("木が動いた回がledgerに入った: %v", fe.ran)
	}
}

type moveExec struct{ st *fakeState }

func (m *moveExec) run(line []string) (int, bool) {
	m.st.clean = false
	return 0, false
}

// FRESH はledgerを読まずに流し、緑なら書き直す。
func TestFreshRunsAgain(t *testing.T) {
	fe := &fakeExec{}
	st := &fakeState{tree: "t1", clean: true}
	r, _ := ledgerRunner(t, fe, st)
	gs := []Gate{{ID: "a", Make: "a"}}
	r.Run(gs, "", nil, false)
	r.Fresh = true
	r.Run(gs, "", nil, false)
	if len(fe.ran) != 2 {
		t.Errorf("ran=%v", fe.ran)
	}
}

// 結果を変える環境変数が違えば別の鍵。
func TestArgsKeyIncludesResultEnv(t *testing.T) {
	a := ArgsKey([]string{"make", "x", "K=1"}, []string{"PATH=/bin", "FGE_HASH_COLLIDE=1"})
	b := ArgsKey([]string{"make", "x", "K=1"}, []string{"PATH=/bin"})
	if a == b || a != "K=1 FGE_HASH_COLLIDE=1" {
		t.Errorf("a=%q b=%q", a, b)
	}
}

func git(t *testing.T, dir string, args ...string) {
	t.Helper()
	cmd := exec.Command("git", args...)
	cmd.Dir = dir
	cmd.Env = append(os.Environ(), "GIT_AUTHOR_NAME=t", "GIT_AUTHOR_EMAIL=t@t", "GIT_COMMITTER_NAME=t", "GIT_COMMITTER_EMAIL=t@t")
	if out, err := cmd.CombinedOutput(); err != nil {
		t.Fatalf("git %v: %v %s", args, err, out)
	}
}

// 追跡した物の変更・追跡していない新しいファイルは汚れ、.gitignore の物は汚れでない。
func TestGitStateCountsUntrackedButNotIgnored(t *testing.T) {
	dir := t.TempDir()
	git(t, dir, "init", "-q")
	os.WriteFile(filepath.Join(dir, ".gitignore"), []byte("build/\n"), 0o644)
	os.WriteFile(filepath.Join(dir, "a.txt"), []byte("1"), 0o644)
	git(t, dir, "add", ".")
	git(t, dir, "commit", "-q", "-m", "x")
	_, clean, err := GitState(dir, nil)
	if err != nil || !clean {
		t.Fatalf("clean=%v err=%v", clean, err)
	}
	os.MkdirAll(filepath.Join(dir, "build"), 0o755)
	os.WriteFile(filepath.Join(dir, "build", "o"), []byte("x"), 0o644)
	if _, clean, _ := GitState(dir, nil); !clean {
		t.Error("無視した物で汚れた")
	}
	os.WriteFile(filepath.Join(dir, "new.txt"), []byte("x"), 0o644)
	if _, clean, _ := GitState(dir, nil); clean {
		t.Error("追跡していない新しいファイルが汚れに入らない")
	}
	os.Remove(filepath.Join(dir, "new.txt"))
	os.WriteFile(filepath.Join(dir, "a.txt"), []byte("2"), 0o644)
	if _, clean, _ := GitState(dir, nil); clean {
		t.Error("追跡した物の変更が汚れに入らない")
	}
}

// 書く場所を宣言して重ならない門は同時に流れ、重なる門・Solo・宣言の無い門は並ばない。
func TestBatchesOnlyDisjointDeclaredGates(t *testing.T) {
	r := &Runner{Out: io.Discard, Err: io.Discard, Jobs: 4, ExecTo: func([]string, io.Writer, io.Writer) (int, bool) { return 0, false }}
	gs := []Gate{
		{ID: "a", Make: "a", Writes: []string{"build/a"}},
		{ID: "b", Make: "b", Writes: []string{"build/b"}},
		{ID: "c", Make: "c", Writes: []string{"build/a"}},
		{ID: "d", Make: "d"},
		{ID: "e", Make: "e", Writes: []string{"build/e"}, Solo: true},
	}
	var sizes []int
	for i := 0; i < len(gs); {
		b := r.nextBatch(gs, i)
		sizes = append(sizes, len(b))
		i += len(b)
	}
	if len(sizes) != 4 || sizes[0] != 2 || sizes[1] != 1 || sizes[2] != 1 || sizes[3] != 1 {
		t.Errorf("sizes=%v", sizes)
	}
}

// 並べた門が両方走り、緑がledgerに入り、出力は混ざらない。
func TestParallelBatchRunsAllAndRecords(t *testing.T) {
	var mu sync.Mutex
	var ran []string
	st := &fakeState{tree: "t1", clean: true}
	var out strings.Builder
	r := &Runner{Out: &out, Err: &out, Jobs: 2}
	r.ExecTo = func(line []string, o, e io.Writer) (int, bool) {
		mu.Lock()
		ran = append(ran, line[1])
		mu.Unlock()
		io.WriteString(o, "out-"+line[1]+"\n")
		return 0, false
	}
	r.Ledger = &Ledger{Path: filepath.Join(t.TempDir(), "p.tsv"), State: st.get}
	gs := []Gate{{ID: "a", Make: "a", Writes: []string{"x"}}, {ID: "b", Make: "b", Writes: []string{"y"}}}
	if code := r.Run(gs, "", nil, false); code != 0 || len(ran) != 2 {
		t.Fatalf("code=%d ran=%v out=%s", code, ran, out.String())
	}
	if _, ok := r.Ledger.Find("t1", "b", ""); !ok {
		t.Error("並べた門の緑がledgerに入らない")
	}
}

// 置き場（ignoreUntracked）の下の追跡していないファイルは汚れでなく、置き場の外の物と追跡した物の変更は汚れ。
func TestGitStateSkipsUntrackedInIgnoredPlaces(t *testing.T) {
	dir := t.TempDir()
	git(t, dir, "init", "-q")
	os.WriteFile(filepath.Join(dir, "a.txt"), []byte("1"), 0o644)
	git(t, dir, "add", ".")
	git(t, dir, "commit", "-q", "-m", "x")
	ignore := func(p string) bool { return strings.HasPrefix(p, "plans/") }
	os.MkdirAll(filepath.Join(dir, "plans", "deep"), 0o755)
	os.WriteFile(filepath.Join(dir, "plans", "deep", "p.md"), []byte("x"), 0o644)
	if _, clean, _ := GitState(dir, ignore); !clean {
		t.Error("置き場の下の追跡していないファイルで汚れた")
	}
	os.MkdirAll(filepath.Join(dir, "docs"), 0o755)
	os.WriteFile(filepath.Join(dir, "docs", "d.md"), []byte("x"), 0o644)
	if _, clean, _ := GitState(dir, ignore); clean {
		t.Error("置き場の外の追跡していないファイルが汚れに入らない")
	}
	os.RemoveAll(filepath.Join(dir, "docs"))
	os.WriteFile(filepath.Join(dir, "a.txt"), []byte("2"), 0o644)
	if _, clean, _ := GitState(dir, ignore); clean {
		t.Error("追跡した物の変更が汚れに入らない")
	}
}

// 前の木の緑（Covered）は流さず済みにして今の木へ引き継ぎ、Narrow は狭い門を流して元の引数で今の木へ書く。
func TestBaseTreeGreensAreCoveredOrNarrowed(t *testing.T) {
	fe := &fakeExec{}
	st := &fakeState{tree: "t2", clean: true}
	r, _ := ledgerRunner(t, fe, st)
	r.BaseTree, r.CoveredFor = "t1", "t2"
	r.Covered = map[string]Entry{"a": {Tree: "t1", Gate: "a", Args: "", Secs: 30}}
	r.Narrow = map[string]Gate{"b": {ID: "b", Make: "b-narrow"}}
	gs := []Gate{{ID: "a", Make: "a"}, {ID: "b", Make: "b"}}
	if code := r.Run(gs, "", nil, false); code != 0 {
		t.Fatalf("code=%d", code)
	}
	if strings.Join(fe.ran, " ") != "b-narrow" {
		t.Errorf("流した門 %v（b-narrow だけのはず）", fe.ran)
	}
	_, okA := r.Ledger.Find("t2", "a", "")
	_, okB := r.Ledger.Find("t2", "b", "")
	if !okA || !okB {
		t.Errorf("今の木へ書かれていない: a=%v b=%v", okA, okB)
	}
}

// FRESH の時は前の木の緑を使わず、元の門を流す。
func TestFreshIgnoresBaseTreeGreens(t *testing.T) {
	fe := &fakeExec{}
	st := &fakeState{tree: "t2", clean: true}
	r, _ := ledgerRunner(t, fe, st)
	r.Fresh = true
	r.Covered = map[string]Entry{"a": {Tree: "t1", Gate: "a"}}
	r.Narrow = map[string]Gate{"b": {ID: "b", Make: "b-narrow"}}
	r.Run([]Gate{{ID: "a", Make: "a"}, {ID: "b", Make: "b"}}, "", nil, false)
	if strings.Join(fe.ran, " ") != "a b" {
		t.Errorf("流した門 %v（a b のはず）", fe.ran)
	}
}

// 最近の木は新しい順に重ならず並ぶ。
func TestRecentTreesNewestFirstDistinct(t *testing.T) {
	l := &Ledger{Path: filepath.Join(t.TempDir(), "p.tsv")}
	for _, tr := range []string{"t1", "t2", "t1", "t3"} {
		l.Add(Entry{Tree: tr, Gate: "g"})
	}
	if got := strings.Join(l.RecentTrees(2), " "); got != "t3 t1" {
		t.Errorf("got %q", got)
	}
}

// 前の木の緑を作った後に木が変わっていたら、Covered も Narrow も使わず元の門を流す。
func TestBaseTreeGreensAreDroppedWhenTheTreeMoved(t *testing.T) {
	fe := &fakeExec{}
	st := &fakeState{tree: "t3", clean: true}
	r, _ := ledgerRunner(t, fe, st)
	r.BaseTree, r.CoveredFor = "t1", "t2"
	r.Covered = map[string]Entry{"a": {Tree: "t1", Gate: "a"}}
	r.Narrow = map[string]Gate{"b": {ID: "b", Make: "b-narrow"}}
	r.Run([]Gate{{ID: "a", Make: "a"}, {ID: "b", Make: "b"}}, "", nil, false)
	if strings.Join(fe.ran, " ") != "a b" {
		t.Errorf("流した門 %v（a b のはず）", fe.ran)
	}
}

// -z の出力の読み方: 先頭の空白つきの変更・rename・畳まれたフォルダ。
func TestCleanStatusReadsZeroSeparatedEntries(t *testing.T) {
	ignore := func(p string) bool { return strings.HasPrefix(p, "plans/") }
	cases := []struct {
		st    string
		clean bool
	}{
		{"", true},
		{"?? plans/deferred/\x00", true},
		{" M a.txt\x00", false},
		{"R  new.txt\x00old.txt\x00", false},
		{"?? plans/x.md\x00?? src/new.flix\x00", false},
	}
	for _, c := range cases {
		if got := cleanStatus(c.st, ignore); got != c.clean {
			t.Errorf("%q → %v（%v のはず）", c.st, got, c.clean)
		}
	}
}
