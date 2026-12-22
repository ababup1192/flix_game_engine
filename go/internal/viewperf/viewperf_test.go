package viewperf

// 何を守るか: Resources.view に渡した式から届く def の中の作ると遅い呼び出しを拾うこと
// (名前で渡した def・孫の def・ラムダの中)。読み込みの def・値で受け取るだけの def・
// 軽い関数は鳴らさないこと。コミット時は足した行だけを見ること・warn は止めないこと・除外・
// 索引を作れない時は止めないこと・規約の名前が engine の API に実在すること。
//
// 索引 (testdata/spans-resolved.tsv) は testdata/pkg を bin/fge refactor で引いた本物。
// 見本の .flix を変えたら作り直す (cd testdata/pkg && bin/fge refactor search Game.app --root .)。

import (
	"os"
	"os/exec"
	"path/filepath"
	"regexp"
	"strconv"
	"strings"
	"testing"
	"time"
)

func repoRoot(t *testing.T) string {
	t.Helper()
	abs, err := filepath.Abs(filepath.Join("..", "..", ".."))
	if err != nil {
		t.Fatal(err)
	}
	return abs
}

func fixtureHits(t *testing.T) []Hit {
	t.Helper()
	rules, err := LoadRules(repoRoot(t))
	if err != nil {
		t.Fatal(err)
	}
	uses, args, err := readSpans(filepath.Join("testdata", "spans-resolved.tsv"), rules.Entries)
	if err != nil {
		t.Fatal(err)
	}
	return rules.Scan(uses, args, ".")
}

func summary(hits []Hit) string {
	var out []string
	for _, h := range hits {
		out = append(out, h.Fn+"@"+h.Def+":"+itoa(h.Line)+"<"+h.Entry+">")
	}
	return strings.Join(out, " ")
}

func itoa(n int) string { return strconv.Itoa(n) }

func TestPerFrameBuildInViewIsFound(t *testing.T) {
	got := summary(fixtureHits(t))
	for _, want := range []string{
		"Scene3d.staticGroup@Game.frame:3<Game.frame>",
		"Scene3d.material@Game.frame:3<Game.frame>",
		"Mesh3d.fromArrays@Game.smooth:8<Game.frame>",
		"Mesh3d.fromArrays@Game.lambdaApp:19<>",
	} {
		if !strings.Contains(got, want) {
			t.Errorf("%s が出ていない:\n%s", want, got)
		}
	}
}

func TestSameCallsOutsideViewAreQuiet(t *testing.T) {
	got := summary(fixtureHits(t))
	for _, bad := range []string{"@Game.load", "Mesh3d.contentHash", "Scene3d.withParams", "@Game.hud", "@Game.tail"} {
		if strings.Contains(got, bad) {
			t.Errorf("鳴らしてはいけない所で鳴った (%s):\n%s", bad, got)
		}
	}
}

// 材質は呼ぶだけで毎コマ作り直しとは言い切れないので、止めずに知らせる。
func TestMaterialIsWarnOthersStop(t *testing.T) {
	for _, h := range fixtureHits(t) {
		want := "stop"
		if h.Fn == "Scene3d.material" {
			want = "warn"
		}
		if h.Rule.Severity != want {
			t.Errorf("%s の重さが %s (欲しいのは %s)", h.Fn, h.Rule.Severity, want)
		}
	}
}

// mount した engine の名前 ($pkg$…) も同じ規則に当たる。
func TestMountedEngineNameIsNormalized(t *testing.T) {
	if got := normalize("$pkg$github$ababup1192$flix_game_engine.Scene3d.staticGroup"); got != "Scene3d.staticGroup" {
		t.Fatalf("%q", got)
	}
	if got := normalize("Game.frame"); got != "Game.frame" {
		t.Fatalf("%q", got)
	}
}

func put(t *testing.T, root, rel, body string) {
	t.Helper()
	p := filepath.Join(root, filepath.FromSlash(rel))
	if err := os.MkdirAll(filepath.Dir(p), 0o755); err != nil {
		t.Fatal(err)
	}
	if err := os.WriteFile(p, []byte(body), 0o644); err != nil {
		t.Fatal(err)
	}
}

func readFile(t *testing.T, path string) string {
	t.Helper()
	b, err := os.ReadFile(path)
	if err != nil {
		t.Fatal(err)
	}
	return string(b)
}

// writeGame は見本をゲームの形 (根に flix.toml・src・規約・索引) に置く。索引は最後に書く (ソースより新しくする)。
func writeGame(t *testing.T) string {
	t.Helper()
	root := t.TempDir()
	put(t, root, "bin/lint-rules/view-perf.json", readFile(t, filepath.Join(repoRoot(t), RulesPath)))
	put(t, root, "flix.toml", readFile(t, "testdata/pkg/flix.toml"))
	put(t, root, "src/Engine.flix", readFile(t, "testdata/pkg/src/Engine.flix"))
	put(t, root, "src/Game.flix", readFile(t, "testdata/pkg/src/Game.flix"))
	put(t, root, SpansPath, readFile(t, "testdata/spans-resolved.tsv"))
	return root
}

func runGit(t *testing.T, root string, args ...string) {
	t.Helper()
	cmd := exec.Command("git", append([]string{"-C", root}, args...)...)
	if out, err := cmd.CombinedOutput(); err != nil {
		t.Fatalf("git %v: %v %s", args, err, out)
	}
}

func TestAllReportsStopAndExitsOne(t *testing.T) {
	root := writeGame(t)
	var out, errOut strings.Builder
	code, err := Run(&out, &errOut, root, []string{"--all"})
	if err != nil || code != 1 {
		t.Fatalf("code=%d err=%v\n%s", code, err, errOut.String())
	}
	for _, want := range []string{"src/Game.flix:8 (Game.smooth)", "src/Game.flix:3 (Game.frame) Scene3d.staticGroup", "読み込みで 1 回 Scene3d.staticGroup を作って Resources に置き"} {
		if !strings.Contains(errOut.String(), want) {
			t.Errorf("%q が無い:\n%s", want, errOut.String())
		}
	}
	if !strings.Contains(out.String(), "知らせ 1 件") || strings.Contains(errOut.String(), "Scene3d.material") {
		t.Errorf("材質は out に知らせるだけ:\nout=%s\nerr=%s", out.String(), errOut.String())
	}
}

func TestStagedLooksOnlyAtAddedLines(t *testing.T) {
	root := writeGame(t)
	runGit(t, root, "init", "-q")
	runGit(t, root, "add", ".")
	runGit(t, root, "-c", "user.name=t", "-c", "user.email=t@t", "commit", "-qm", "base")
	// 8 行目 (Game.smooth) だけを書き換えてステージする。3 行目 (Game.frame) の当たりは前からあるぶん。
	body := strings.Replace(readFile(t, filepath.Join(root, "src/Game.flix")), "def smooth(t: Int32): Int32 = Mesh3d.fromArrays(t)", "def smooth(t: Int32): Int32 = Mesh3d.fromArrays(t + 1)", 1)
	put(t, root, "src/Game.flix", body)
	// 索引は書き換えたソースより新しい扱いにする
	put(t, root, SpansPath, readFile(t, "testdata/spans-resolved.tsv"))
	runGit(t, root, "add", ".")
	var out, errOut strings.Builder
	code, err := Run(&out, &errOut, root, nil)
	if err != nil || code != 1 || !strings.Contains(errOut.String(), "src/Game.flix:8 (Game.smooth)") || strings.Contains(errOut.String(), "(Game.frame)") {
		t.Fatalf("code=%d err=%v\n%s", code, err, errOut.String())
	}
}

func TestStagedNothingRelevantIsQuietAndFast(t *testing.T) {
	root := writeGame(t)
	runGit(t, root, "init", "-q")
	runGit(t, root, "add", ".")
	runGit(t, root, "-c", "user.name=t", "-c", "user.email=t@t", "commit", "-qm", "base")
	put(t, root, "README.md", "x\n")
	runGit(t, root, "add", ".")
	Refresh = func(string) error { t.Fatal("差分に .flix が無いのに索引を作りに行った"); return nil }
	defer func() { Refresh = nil }()
	var out, errOut strings.Builder
	if code, err := Run(&out, &errOut, root, nil); err != nil || code != 0 {
		t.Fatalf("code=%d err=%v %s", code, err, errOut.String())
	}
}

// 足した行に規約の関数の名前が無ければ、索引を作り直さずに飛ばす (java を起こさない)。
func TestIndexIsRefreshedOnlyWhenAddedLinesMentionARuleName(t *testing.T) {
	for _, tc := range []struct {
		name, from, to string
		want           bool
	}{
		{"名前なし", "def hud(t: Int32): Int32 = tail(t)", "def hud(t: Int32): Int32 = tail(t + 1)", false},
		{"名前あり", "def smooth(t: Int32): Int32 = Mesh3d.fromArrays(t)", "def smooth(t: Int32): Int32 = Mesh3d.fromArrays(t + 1)", true},
	} {
		root := writeGame(t)
		runGit(t, root, "init", "-q")
		runGit(t, root, "add", ".")
		runGit(t, root, "-c", "user.name=t", "-c", "user.email=t@t", "commit", "-qm", "base")
		put(t, root, "src/Game.flix", strings.Replace(readFile(t, filepath.Join(root, "src/Game.flix")), tc.from, tc.to, 1))
		runGit(t, root, "add", ".")
		// 索引をソースより古くして、作り直しが要る状態にする
		old := time.Now().Add(-time.Hour)
		if err := os.Chtimes(filepath.Join(root, SpansPath), old, old); err != nil {
			t.Fatal(err)
		}
		called := false
		Refresh = func(string) error { called = true; return os.ErrInvalid }
		var out, errOut strings.Builder
		_, err := Run(&out, &errOut, root, nil)
		Refresh = nil
		if err != nil || called != tc.want {
			t.Errorf("%s: Refresh が呼ばれたか=%v (欲しいのは %v) err=%v", tc.name, called, tc.want, err)
		}
	}
}

func TestWarnExitsZero(t *testing.T) {
	root := writeGame(t)
	var out, errOut strings.Builder
	if code, _ := Run(&out, &errOut, root, []string{"--warn", "--all"}); code != 0 || !strings.Contains(errOut.String(), "Game.smooth") {
		t.Fatalf("code=%d\n%s", code, errOut.String())
	}
}

func TestExemptSilencesOneDef(t *testing.T) {
	root := writeGame(t)
	put(t, root, LocalPath, `{"exempt":{"src/Game.flix::Game.smooth":"形は 3 頂点で毎コマ同じ","src/Game.flix::Game.frame":"小さい","src/Game.flix::Game.lambdaApp":"小さい"}}`)
	var out, errOut strings.Builder
	if code, err := Run(&out, &errOut, root, []string{"--all"}); err != nil || code != 0 {
		t.Fatalf("code=%d err=%v\n%s", code, err, errOut.String())
	}
}

// 索引を作れない時 (型が通らない途中の差分) は、型の門に任せて止めない。
func TestMissingIndexIsSkippedNotFailed(t *testing.T) {
	root := writeGame(t)
	if err := os.Remove(filepath.Join(root, SpansPath)); err != nil {
		t.Fatal(err)
	}
	Refresh = func(string) error { return os.ErrInvalid }
	defer func() { Refresh = nil }()
	var out, errOut strings.Builder
	code, err := Run(&out, &errOut, root, []string{"--all"})
	if err != nil || code != 0 || !strings.Contains(out.String(), "索引を作れないので飛ばしました") {
		t.Fatalf("code=%d err=%v\n%s", code, err, out.String())
	}
}

// 規約の名前 (文字列) が engine の API から消えたり変わったら、黙って何も見つけなくなる前にここで落とす。
func TestRuleNamesExistInApiDigest(t *testing.T) {
	root := repoRoot(t)
	rules, err := LoadRules(root)
	if err != nil {
		t.Fatal(err)
	}
	digests, _ := filepath.Glob(filepath.Join(root, "docs", "api-digest", "*.md"))
	if len(digests) == 0 {
		t.Skip("docs/api-digest が無い")
	}
	known := map[string]bool{}
	section := regexp.MustCompile(`^## ([A-Za-z0-9_.]+) — `)
	def := regexp.MustCompile("`pub def ([A-Za-z0-9_]+)[(\\[]")
	for _, d := range digests {
		mod := ""
		for _, line := range strings.Split(readFile(t, d), "\n") {
			if m := section.FindStringSubmatch(line); m != nil {
				mod = m[1]
			} else if m := def.FindStringSubmatch(line); m != nil && mod != "" {
				known[mod+"."+m[1]] = true
			}
		}
	}
	for _, r := range rules.Rules {
		for _, n := range r.Names {
			if !known[n] {
				t.Errorf("規則 %s の %s が api-digest にありません (engine で名前が変わった・消えた)", r.ID, n)
			}
		}
	}
	for _, e := range rules.Entries {
		if !known[e] {
			t.Errorf("入口 %s が api-digest にありません", e)
		}
	}
	// 代わりの物として文に書いた名前も実在すること
	for _, r := range rules.Rules {
		for _, m := range regexp.MustCompile(`\b((?:Scene3d|Resources|MultiMesh3d)\.[a-z][A-Za-z0-9]*)`).FindAllString(r.Instead, -1) {
			if !known[m] {
				t.Errorf("規則 %s の instead に書いた %s が api-digest にありません", r.ID, m)
			}
		}
	}
}

func TestDiffBaseSeesUnstagedAddedLines(t *testing.T) {
	root := writeGame(t)
	runGit(t, root, "init", "-q")
	runGit(t, root, "add", ".")
	runGit(t, root, "-c", "user.name=t", "-c", "user.email=t@t", "commit", "-qm", "base")
	body := strings.Replace(readFile(t, filepath.Join(root, "src/Game.flix")), "def smooth(t: Int32): Int32 = Mesh3d.fromArrays(t)", "def smooth(t: Int32): Int32 = Mesh3d.fromArrays(t + 1)", 1)
	put(t, root, "src/Game.flix", body)
	put(t, root, SpansPath, readFile(t, "testdata/spans-resolved.tsv"))
	var out, errOut strings.Builder
	code, err := Run(&out, &errOut, root, []string{"--diff-base", "HEAD"})
	if err != nil || code != 1 || !strings.Contains(errOut.String(), "src/Game.flix:8 (Game.smooth)") || strings.Contains(errOut.String(), "(Game.frame)") {
		t.Fatalf("add していない差も見る: code=%d err=%v\n%s", code, err, errOut.String())
	}
	var out2, err2 strings.Builder
	if code, _ := Run(&out2, &err2, root, []string{"--diff-base", "HEAD", "src/Other.flix"}); code != 0 {
		t.Fatalf("名指しの外の差は見ない: code=%d\n%s", code, err2.String())
	}
}

func TestNoRefreshSkipsStaleIndexWithoutStartingJVM(t *testing.T) {
	root := writeGame(t)
	runGit(t, root, "init", "-q")
	runGit(t, root, "add", ".")
	runGit(t, root, "-c", "user.name=t", "-c", "user.email=t@t", "commit", "-qm", "base")
	body := strings.Replace(readFile(t, filepath.Join(root, "src/Game.flix")), "def smooth(t: Int32): Int32 = Mesh3d.fromArrays(t)", "def smooth(t: Int32): Int32 = Mesh3d.fromArrays(t + 1)", 1)
	put(t, root, SpansPath, readFile(t, "testdata/spans-resolved.tsv"))
	old := time.Now().Add(-time.Hour)
	os.Chtimes(filepath.Join(root, SpansPath), old, old)
	put(t, root, "src/Game.flix", body) // 索引より新しい
	Refresh = func(string) error { t.Fatal("early は索引を作り直さない"); return nil }
	defer func() { Refresh = nil }()
	var out, errOut strings.Builder
	code, err := Run(&out, &errOut, root, []string{"--diff-base", "HEAD", "--no-refresh"})
	if err != nil || code != 0 || !strings.Contains(out.String(), "飛ばしました") {
		t.Fatalf("code=%d err=%v\n%s", code, err, out.String())
	}
}

func TestPlacementWarnsOnlyInsideViewCallback(t *testing.T) {
	rules, err := LoadRules(repoRoot(t))
	if err != nil {
		t.Fatal(err)
	}
	path := filepath.Join(t.TempDir(), "spans.tsv")
	const data = "# flixlint-spans v1 stage=resolved\n" +
		"arg\tsrc/Game.flix\t3\t4\t3\t80\tApp.withView\tGame.app\tof=def-use at=3:1 i=0 n=2\n" +
		"arg\tsrc/Game.flix\t4\t4\t4\t80\tApp.withView\tGame.app\tof=def-use at=3:1 i=1 n=2\n" +
		"def-use\tsrc/Game.flix\t3\t6\t3\t23\tScene3d.placeMany\tGame.app\t\n" +
		"def-use\tsrc/Game.flix\t4\t6\t4\t23\tScene3d.placeMany\tGame.app\t\n"
	if err := os.WriteFile(path, []byte(data), 0600); err != nil {
		t.Fatal(err)
	}
	uses, args, err := readSpans(path, rules.Entries)
	if err != nil {
		t.Fatal(err)
	}
	hits := rules.Scan(uses, args, ".")
	if len(hits) != 1 || hits[0].Line != 3 || hits[0].Rule.Severity != "warn" {
		t.Fatalf("配置の再構築だけ知らせる: %v", hits)
	}
}

func TestResolvedIndexCheckedEvenWhenSourceTimeIsPreserved(t *testing.T) {
	root := writeGame(t)
	orig := Refresh
	defer func() { Refresh = orig }()
	// 索引は時刻だけなら新しい。照合が失敗した時に前の答えを使わない。
	Refresh = func(string) error { return os.ErrInvalid }
	if path, why := ensureSpans(root, false); path != "" || why == "" {
		t.Fatalf("前の索引を返した: %q %q", path, why)
	}
}

func TestNoRefreshIgnoresBackupsButRejectsStaleSource(t *testing.T) {
	t.Chdir(writeGame(t))
	newer := time.Now().Add(time.Hour)
	touch := func(file string) {
		t.Helper()
		if err := os.Chtimes(file, newer, newer); err != nil {
			t.Fatal(err)
		}
	}
	put(t, ".", "debug/pre120/View.flix", "")
	touch("debug/pre120/View.flix")
	if path, why := ensureSpans(".", true); path == "" {
		t.Fatalf("バックアップを検査に含めた: %s", why)
	}
	touch("src/Game.flix")
	for _, noRefresh := range []bool{true, false} {
		if path, why := ensureSpans(".", noRefresh); path != "" || why == "" {
			t.Fatalf("古い索引を返した: noRefresh=%v %q %q", noRefresh, path, why)
		}
	}
}
