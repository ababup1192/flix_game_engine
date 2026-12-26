package precommit

import (
	"crypto/sha256"
	"encoding/hex"
	"fmt"
	"os"
	"os/exec"
	"path/filepath"
	"strings"
	"testing"
	"time"
)

// repoRoot はこのリポジトリのルート（テストの cwd は go/internal/precommit）。
// WhyNot: 相対のまま持ち回らないのは、Run が根へ chdir するため。
func repoRoot(t *testing.T) string {
	t.Helper()
	abs, err := filepath.Abs(filepath.Join("..", "..", ".."))
	if err != nil {
		t.Fatal(err)
	}
	return abs
}

// fakeRepo は規約データだけを持つ使い捨ての根を作る。bin/ に何も置かないのは、
// 検査の中身がこのバイナリ自身の中にあり、外の道具の実在に左右されないことを
// テストの形でも押さえるため。
func fakeRepo(t *testing.T) string {
	t.Helper()
	root := t.TempDir()
	rules := filepath.Join(root, "bin", "lint-rules")
	if err := os.MkdirAll(rules, 0o755); err != nil {
		t.Fatal(err)
	}
	data, err := os.ReadFile(filepath.Join(repoRoot(t), RulesPath))
	if err != nil {
		t.Fatal(err)
	}
	if err := os.WriteFile(filepath.Join(rules, "precommit.json"), data, 0o644); err != nil {
		t.Fatal(err)
	}
	return root
}

// gateRun は 1 回ゲートを走らせて「親の知らせ・子の stdout・子の stderr・終了コード」を返す。
func gateRun(t *testing.T, root string, args []string, lints map[string]Lint, images func(string) int) (string, string, string, int) {
	t.Helper()
	var parent, child, childErr strings.Builder
	code, err := Run(&parent, Options{
		Root: root, Args: args, Stdout: &child, Stderr: &childErr,
		Lints: lints, Images: images,
	})
	if err != nil {
		t.Fatalf("Run: %v", err)
	}
	return parent.String(), child.String(), childErr.String(), code
}

// okLints は「何も言わずに通る」検査の表。
func okLints(t *testing.T) map[string]Lint {
	t.Helper()
	rules, err := LoadRules(repoRoot(t))
	if err != nil {
		t.Fatal(err)
	}
	m := map[string]Lint{}
	for _, c := range rules.Checks {
		m[c.Sub] = func(out, errOut *strings.Builder, args []string) int { return 0 }
	}
	return m
}

func TestStagedNothingSaysNothing(t *testing.T) {
	root := fakeRepo(t)
	parent, _, _, code := gateRun(t, root, []string{"--files", "notes.txt"}, okLints(t), nil)
	if parent != "" || code != 0 {
		t.Errorf("何も鳴らないはずが parent=%q code=%d", parent, code)
	}
}

func TestChecksRunInRulesOrder(t *testing.T) {
	root := fakeRepo(t)
	var order []string
	lints := map[string]Lint{}
	rules, err := LoadRules(repoRoot(t))
	if err != nil {
		t.Fatal(err)
	}
	for _, c := range rules.Checks {
		sub := c.Sub
		lints[sub] = func(out, errOut *strings.Builder, args []string) int {
			order = append(order, sub)
			return 0
		}
	}
	staged := []string{"--files", "engine/src/A.flix", "a.ui.json", "b.sprite.json"}
	if _, _, _, code := gateRun(t, root, staged, lints, nil); code != 0 {
		t.Fatalf("通るはずが code=%d", code)
	}
	got := strings.Join(order, ",")
	if got != "flix-reserved,value-discard,view,palette,ui-overflow,fallback,f32,max-lines,z-table,forbid,quadratic,view-perf,tailcall-loop,hoist,record-wrap,catalog,verb-names,state-shape,layers,enum-catch-all,doc-refs,sprite,anim,jargon" {
		t.Errorf("並びが規約と違う: %s", got)
	}
}

func TestUIOverflowGetsStrictAndOnlyUIFiles(t *testing.T) {
	root := fakeRepo(t)
	var got []string
	lints := okLints(t)
	lints["ui-overflow"] = func(out, errOut *strings.Builder, args []string) int {
		got = args
		return 0
	}
	gateRun(t, root, []string{"--files", "a.ui.json", "b.flix"}, lints, nil)
	if strings.Join(got, " ") != "--strict a.ui.json" {
		t.Errorf("引数が違う: %q", got)
	}
}

func TestViewGetsEveryFlixFile(t *testing.T) {
	root := fakeRepo(t)
	var got []string
	lints := okLints(t)
	lints["view"] = func(out, errOut *strings.Builder, args []string) int {
		got = args
		return 0
	}
	gateRun(t, root, []string{"--files", "a.flix", "b.md", "c.flix"}, lints, nil)
	if strings.Join(got, " ") != "a.flix c.flix" {
		t.Errorf("引数が違う: %q", got)
	}
}

func TestFilesFlagSplitsCommaAndSpace(t *testing.T) {
	for _, files := range [][]string{
		{"--files", "a.flix,b.md,c.flix"},
		{"--files", "a.flix b.md c.flix"},
		{"--files", "a.flix,", "b.md", "c.flix"},
	} {
		root := fakeRepo(t)
		for _, f := range []string{"a.flix", "b.md", "c.flix"} {
			if err := os.WriteFile(filepath.Join(root, f), nil, 0o644); err != nil {
				t.Fatal(err)
			}
		}
		var got []string
		lints := okLints(t)
		lints["view"] = func(out, errOut *strings.Builder, args []string) int {
			got = args
			return 0
		}
		gateRun(t, root, files, lints, nil)
		if strings.Join(got, " ") != "a.flix c.flix" {
			t.Errorf("%q: 引数が違う: %q", files, got)
		}
	}
}

func TestF32OnlyForEngineSources(t *testing.T) {
	root := fakeRepo(t)
	called := 0
	lints := okLints(t)
	lints["f32"] = func(out, errOut *strings.Builder, args []string) int {
		called++
		return 0
	}
	gateRun(t, root, []string{"--files", "game/src/A.flix"}, lints, nil)
	if called != 0 {
		t.Errorf("engine の外の .flix で f32 が走った")
	}
	gateRun(t, root, []string{"--files", "engine_world/src/A.flix"}, lints, nil)
	if called != 1 {
		t.Errorf("engine_world/src の .flix で f32 が走らなかった")
	}
}

func TestFailingLintStopsWithFinalNotice(t *testing.T) {
	root := fakeRepo(t)
	// WhyNot: .flix でなく .ui.json を裁かせるのは、.flix が配線検査 (make) も
	// 引き当ててしまい、make の有無でテストが揺れるため。
	lints := okLints(t)
	lints["ui-overflow"] = func(out, errOut *strings.Builder, args []string) int {
		fmt.Fprintln(out, "はみ出します")
		fmt.Fprintln(errOut, "つまずきました")
		return 1
	}
	parent, child, _, code := gateRun(t, root, []string{"--files", "a.ui.json"}, lints, nil)
	if code != 1 {
		t.Fatalf("止まるはずが code=%d", code)
	}
	if !strings.Contains(child, "── ui-overflow（終了コード 1）\nつまずきました\nはみ出します\n") {
		t.Errorf("止めた検査の本文が末尾の塊に無い: %q", child)
	}
	want := "[pre-commit] 止めました。上の文を読んで直してから再コミット\n"
	if parent != want {
		t.Errorf("親の知らせが違う: %q", parent)
	}
}

// TestChecksRunWithEmptyBin は bin/ に規約データしか無くても検査が走って止まることを見る。
// WhyNot: 通る側でなく止まる側を見るのは、ゲートが黙って開いても終了コード 0 は
// 「問題なし」と見分けが付かないため。実際にこの形で全検査がスキップしていた。
func TestChecksRunWithEmptyBin(t *testing.T) {
	root := fakeRepo(t)
	lints := okLints(t)
	lints["ui-overflow"] = func(out, errOut *strings.Builder, args []string) int { return 1 }
	_, _, _, code := gateRun(t, root, []string{"--files", "a.ui.json"}, lints, nil)
	if code != 1 {
		t.Fatalf("止まるはずが code=%d", code)
	}
}

func TestImageOutsideAllowedPlaceStops(t *testing.T) {
	root := fakeRepo(t)
	parent, _, _, code := gateRun(t, root, []string{"--files", "gallery/town.png"}, okLints(t), nil)
	if code != 1 {
		t.Fatalf("止まるはずが code=%d", code)
	}
	want := "[pre-commit] 画像 1 件:\n" +
		"  gallery/town.png — 追跡してよい置き場ではありません。生成した絵は git に入れない決まりです。" +
		"人に見せる絵なら docs/gallery/ へ (上限あり)\n" +
		"[pre-commit] 止めました。上の文を読んで直してから再コミット\n"
	if parent != want {
		t.Errorf("文面が違う: %q", parent)
	}
}

func TestTopLevelAssetsIsAllowed(t *testing.T) {
	root := fakeRepo(t)
	// ゲームのリポでは assets/ が直下にある（素材の置き場）。*/assets/ だけを許すと直下の素材が止まる。
	for _, path := range []string{"assets/tiles.png", "game/assets/tiles.png"} {
		parent, _, _, code := gateRun(t, root, []string{"--files", path}, okLints(t), nil)
		if parent != "" || code != 0 {
			t.Errorf("%s は通るはず: %q code=%d", path, parent, code)
		}
	}
	// 名前の頭が assets で始まるだけの別の置き場は通さない。
	parent, _, _, _ := gateRun(t, root, []string{"--files", "assets_old/tiles.png"}, okLints(t), nil)
	if !strings.Contains(parent, "assets_old/tiles.png — 追跡してよい置き場ではありません") {
		t.Errorf("assets_old/ が通ってしまった: %q", parent)
	}
}

func TestGalleryImageOverLimitStops(t *testing.T) {
	root := fakeRepo(t)
	big := filepath.Join(root, "docs", "gallery")
	if err := os.MkdirAll(big, 0o755); err != nil {
		t.Fatal(err)
	}
	if err := os.WriteFile(filepath.Join(big, "big.png"), make([]byte, 400000), 0o644); err != nil {
		t.Fatal(err)
	}
	parent, _, _, code := gateRun(t, root, []string{"--files", "docs/gallery/big.png"}, okLints(t), nil)
	if code != 1 {
		t.Fatalf("止まるはずが code=%d", code)
	}
	want := "  docs/gallery/big.png が 391KB — 1 枚の上限 300KB (docs/gallery/README.md)\n"
	if !strings.Contains(parent, want) {
		t.Errorf("文面が違う: %q", parent)
	}
}

func TestLegacyImageViolationIsNoticeOnly(t *testing.T) {
	root := fakeRepo(t)
	parent, _, _, code := gateRun(t, root, []string{"--files", "docs/gallery/new.png"}, okLints(t),
		func(string) int { return 1 })
	if code != 0 {
		t.Fatalf("止めないはずが code=%d", code)
	}
	want := "[pre-commit] 注意: 過去から追跡されている絵に違反が残っています" +
		" (このコミットは止めません): bin/fge images で一覧\n"
	if parent != want {
		t.Errorf("文面が違う: %q", parent)
	}
}

func TestUppercaseExtensionIsStillAnImage(t *testing.T) {
	root := fakeRepo(t)
	parent, _, _, _ := gateRun(t, root, []string{"--files", "gallery/TOWN.PNG"}, okLints(t), nil)
	if !strings.Contains(parent, "gallery/TOWN.PNG — 追跡してよい置き場ではありません") {
		t.Errorf("大文字の拡張子を見落とした: %q", parent)
	}
}

func TestFilesFlagAloneReadsStage(t *testing.T) {
	// --files の後ろが空なら「対象なし」ではなく、ステージを読みに行く。
	root := fakeRepo(t)
	var parent strings.Builder
	_, err := Run(&parent, Options{Root: root, Args: []string{"--files"},
		Stdout: &strings.Builder{}, Stderr: &strings.Builder{}, Lints: okLints(t)})
	if err == nil {
		t.Errorf("git の無い偽リポなのでステージを読みに行って失敗するはず")
	}
}

func TestHuman(t *testing.T) {
	cases := []struct {
		n    int64
		want string
	}{
		{0, "0KB"},
		{400000, "391KB"},
		{300 * 1024, "300KB"},
		{1024 * 1024, "1.0MB"},
		{1536 * 1024, "1.5MB"},
	}
	for _, c := range cases {
		if got := human(c.n); got != c.want {
			t.Errorf("human(%d) = %s, want %s", c.n, got, c.want)
		}
	}
}

func TestMatcherBasenameIsNotSuffix(t *testing.T) {
	m := Matcher{Basenames: []string{"Makefile"}}
	for _, p := range []string{"Makefile", "game/Makefile"} {
		if !m.Match(p) {
			t.Errorf("%s は当たるはず", p)
		}
	}
	for _, p := range []string{"MyMakefile", "Makefile.am", "makefile"} {
		if m.Match(p) {
			t.Errorf("%s は当たらないはず", p)
		}
	}
}

func TestMatcherFieldsAreAndAnyOfIsOr(t *testing.T) {
	and := Matcher{Suffixes: []string{".flix"}, Prefixes: []string{"engine/src/"}}
	if and.Match("game/src/A.flix") || and.Match("engine/src/A.md") {
		t.Errorf("1 つの Matcher の中は AND のはず")
	}
	if !and.Match("engine/src/A.flix") {
		t.Errorf("両方に当たるパスが落ちた")
	}
	or := Matcher{AnyOf: []Matcher{{Suffixes: []string{".sprite.json"}}, {Substrings: []string{"palette"}}}}
	if !or.Match("a/b.sprite.json") || !or.Match("docs/palette.md") {
		t.Errorf("anyOf は OR のはず")
	}
	if or.Match("docs/notes.md") {
		t.Errorf("どちらにも当たらないパスが通った")
	}
}

func TestMatcherExceptPrefixesDropsPath(t *testing.T) {
	m := Matcher{Suffixes: []string{".flix"}, ExceptPrefixes: []string{"testdata/"}}
	if m.Match("testdata/lint/record-wrap/a/src/World.flix") {
		t.Errorf("exceptPrefixes に当たるパスは外れるはず")
	}
	if !m.Match("src/World.flix") {
		t.Errorf("exceptPrefixes に当たらないパスが落ちた")
	}
}

func TestMatcherExceptPrefixesDropsPathEvenWithAnyOf(t *testing.T) {
	m := Matcher{AnyOf: []Matcher{{Suffixes: []string{".flix"}}}, ExceptPrefixes: []string{"testdata/"}}
	if m.Match("testdata/lint/record-wrap/a/src/World.flix") {
		t.Errorf("anyOf に当たっても exceptPrefixes に当たるパスは外れるはず")
	}
}

// useEngineRepo は flix.toml を git にステージした偽のゲームと、use-engine の控えを作る。
func useEngineRepo(t *testing.T, staged string) string {
	t.Helper()
	root := fakeRepo(t)
	toml := func(v string) string {
		return `[dependencies]` + "\n" +
			`"github:ababup1192/flix_game_engine" = { version = "` + v + `", security = "unrestricted" }` + "\n"
	}
	if err := os.WriteFile(filepath.Join(root, "flix.toml"), []byte(toml(staged)), 0o644); err != nil {
		t.Fatal(err)
	}
	for _, args := range [][]string{{"init", "-q"}, {"add", "flix.toml"}} {
		if out, err := exec.Command("git", append([]string{"-C", root}, args...)...).CombinedOutput(); err != nil {
			t.Fatalf("git %v: %v %s", args, err, out)
		}
	}
	sd := filepath.Join(root, "lib", ".use-engine")
	if err := os.MkdirAll(sd, 0o755); err != nil {
		t.Fatal(err)
	}
	state := `{"origTomlVersion": "0.35.33", "setTomlVersion": "0.35.40"}`
	if err := os.WriteFile(filepath.Join(sd, "state.json"), []byte(state), 0o644); err != nil {
		t.Fatal(err)
	}
	return root
}

func TestUseEngineTomlStops(t *testing.T) {
	root := useEngineRepo(t, "0.35.40")
	parent, _, _, code := gateRun(t, root, []string{"--files", "flix.toml"}, okLints(t), nil)
	if code == 0 || !strings.Contains(parent, "use-engine --restore") {
		t.Errorf("use-engine の版のコミットが通った: parent=%q code=%d", parent, code)
	}
}

func TestUseEngineRestoredTomlPasses(t *testing.T) {
	// 控えがあっても、ステージした版が元の版なら通す（flix.toml の別の行の直し）。
	root := useEngineRepo(t, "0.35.33")
	parent, _, _, code := gateRun(t, root, []string{"--files", "flix.toml"}, okLints(t), nil)
	if code != 0 || strings.Contains(parent, "use-engine") {
		t.Errorf("元の版なのに止まった: parent=%q code=%d", parent, code)
	}
}

// TestLocalGateGetsStagedFiles はゲームの Makefile の precommit-local が、ステージした
// ファイルを STAGED_FILE（1 行 1 つ）で受け取り、失敗すればコミットを止めることを見る。
func TestLocalGateGetsStagedFiles(t *testing.T) {
	root := fakeRepo(t)
	mk := "precommit-local:\n\t@if grep -q '\\.sprite\\.json$$' \"$(STAGED_FILE)\"; then echo 色の門; exit 1; fi\n"
	if err := os.WriteFile(filepath.Join(root, "Makefile"), []byte(mk), 0o644); err != nil {
		t.Fatal(err)
	}
	_, child, _, code := gateRun(t, root, []string{"--files", "art/a.sprite.json"}, okLints(t), nil)
	if code != 1 || !strings.Contains(child, "色の門") {
		t.Errorf("固有の口で止まっていない: code=%d out=%q", code, child)
	}
	if _, _, _, code := gateRun(t, root, []string{"--files", "notes.txt"}, okLints(t), nil); code != 0 {
		t.Errorf("当たらないファイルで止めた: code=%d", code)
	}
}

// TestLocalGatePassesNamesVerbatim は $(...) や " を含むファイル名も、make に展開されずに
// そのまま口へ届くことを見る。
func TestLocalGatePassesNamesVerbatim(t *testing.T) {
	root := fakeRepo(t)
	mk := "precommit-local:\n\t@cat \"$(STAGED_FILE)\"\n"
	if err := os.WriteFile(filepath.Join(root, "Makefile"), []byte(mk), 0o644); err != nil {
		t.Fatal(err)
	}
	name := `a$(shell echo x)"b.txt`
	_, _, _, code := gateRun(t, root, []string{"--files", name}, okLints(t), nil)
	if log := precommitLog(t, root); code != 0 || !strings.Contains(log, name) {
		t.Errorf("名前がそのまま届いていない: code=%d log=%q", code, log)
	}
}

// TestLocalGateBrokenMakefileSays は Makefile が壊れているとき、1 行知らせて飛ばすことを見る。
func TestLocalGateBrokenMakefileSays(t *testing.T) {
	root := fakeRepo(t)
	if err := os.WriteFile(filepath.Join(root, "Makefile"), []byte("$(error 壊れている)\n"), 0o644); err != nil {
		t.Fatal(err)
	}
	parent, _, _, code := gateRun(t, root, []string{"--files", "notes.txt"}, okLints(t), nil)
	if code != 0 || !strings.Contains(parent, "precommit-local は飛ばします") {
		t.Errorf("壊れた Makefile を知らせていない: code=%d %q", code, parent)
	}
}

// TestLocalGateMissingIsSilent は口の無いゲームでは何も言わずに通すことを見る。
func TestLocalGateMissingIsSilent(t *testing.T) {
	root := fakeRepo(t)
	parent, _, _, code := gateRun(t, root, []string{"--files", "notes.txt"}, okLints(t), nil)
	if code != 0 || parent != "" {
		t.Errorf("口が無いのに何か言った: code=%d %q", code, parent)
	}
}

// driftRepo はリファレンス 1 枚（a.png）を持つゲームの根を作り、前のコミットの後に描き出した絵を build/shots/ に置く。
func driftRepo(t *testing.T, shotBytes string) string {
	t.Helper()
	return driftRepoIn(t, "build/shots", shotBytes)
}

// driftRepoIn は driftRepo の描き出しの置き場 shots を選べる形。
func driftRepoIn(t *testing.T, shots, shotBytes string) string {
	t.Helper()
	root := fakeRepo(t)
	for _, d := range []string{"reference", shots, "src"} {
		os.MkdirAll(filepath.Join(root, d), 0o755)
	}
	sum := sha256.Sum256([]byte("same"))
	os.WriteFile(filepath.Join(root, "reference", "SHA256SUMS.txt"), []byte(hex.EncodeToString(sum[:])+"  a.png\n"), 0o644)
	os.WriteFile(filepath.Join(root, "src", "View.flix"), []byte("mod View {}\n"), 0o644)
	git := func(args ...string) {
		cmd := exec.Command("git", append([]string{"-C", root}, args...)...)
		cmd.Env = append(os.Environ(), "GIT_AUTHOR_NAME=t", "GIT_AUTHOR_EMAIL=t@t", "GIT_COMMITTER_NAME=t", "GIT_COMMITTER_EMAIL=t@t",
			"GIT_AUTHOR_DATE=2020-01-01T00:00:00", "GIT_COMMITTER_DATE=2020-01-01T00:00:00")
		if out, err := cmd.CombinedOutput(); err != nil {
			t.Fatalf("git %v: %v %s", args, err, out)
		}
	}
	git("init", "-q")
	git("add", "reference", "src")
	git("commit", "-q", "-m", "base")
	old := time.Date(2020, 1, 1, 0, 0, 0, 0, time.UTC)
	os.Chtimes(filepath.Join(root, "reference", "SHA256SUMS.txt"), old, old)
	os.WriteFile(filepath.Join(root, shots, "a.png"), []byte(shotBytes), 0o644)
	return root
}

func TestReferenceDriftStopsRenderedDiff(t *testing.T) {
	root := driftRepo(t, "changed")
	parent, _, _, code := gateRun(t, root, []string{"--files", "src/View.flix"}, okLints(t), nil)
	if code == 0 || !strings.Contains(parent, "絵の差") || !strings.Contains(parent, "a.png") {
		t.Errorf("描き出した差のあるコミットが通った: parent=%q code=%d", parent, code)
	}
}

func TestReferenceDriftReadsLegacyGalleryOfAnOlderGame(t *testing.T) {
	root := driftRepoIn(t, "gallery", "changed")
	parent, _, _, code := gateRun(t, root, []string{"--files", "src/View.flix"}, okLints(t), nil)
	if code == 0 || !strings.Contains(parent, "gallery/") || !strings.Contains(parent, "a.png") {
		t.Errorf("古い置き場の差のあるコミットが通った: parent=%q code=%d", parent, code)
	}
}

func TestReferenceDriftPassesWithUpdatedSums(t *testing.T) {
	root := driftRepo(t, "changed")
	parent, _, _, code := gateRun(t, root, []string{"--files", "src/View.flix,reference/SHA256SUMS.txt"}, okLints(t), nil)
	if code != 0 || strings.Contains(parent, "絵の差") {
		t.Errorf("SHA256SUMS を入れた（意図した差のマーカー）のに止まった: parent=%q code=%d", parent, code)
	}
}

func TestReferenceDriftPassesSamePicture(t *testing.T) {
	root := driftRepo(t, "same")
	parent, _, _, code := gateRun(t, root, []string{"--files", "src/View.flix"}, okLints(t), nil)
	if code != 0 || strings.Contains(parent, "絵の差") {
		t.Errorf("同じ絵なのに止まった: parent=%q code=%d", parent, code)
	}
}

func TestReferenceDriftIgnoresDocsOnlyCommit(t *testing.T) {
	root := driftRepo(t, "changed")
	os.MkdirAll(filepath.Join(root, "docs"), 0o755)
	os.WriteFile(filepath.Join(root, "docs", "x.md"), []byte("x"), 0o644)
	parent, _, _, code := gateRun(t, root, []string{"--files", "docs/x.md"}, okLints(t), nil)
	if code != 0 || strings.Contains(parent, "絵の差") {
		t.Errorf("絵を変えない文書のコミットで止まった: parent=%q code=%d", parent, code)
	}
}

// engine の作業場では templates/<名前>/ の組ごとに見て、engine のソースの直しでも止める。
func TestReferenceDriftInEngineLayout(t *testing.T) {
	game := driftRepo(t, "changed")
	root := fakeRepo(t)
	tpl := filepath.Join(root, "templates", "demo")
	os.MkdirAll(filepath.Join(root, "templates"), 0o755)
	if err := os.Rename(filepath.Join(game, "reference"), filepath.Join(tpl+"-tmp")); err != nil {
		t.Fatal(err)
	}
	os.MkdirAll(tpl, 0o755)
	os.Rename(tpl+"-tmp", filepath.Join(tpl, "reference"))
	os.Rename(filepath.Join(game, "build"), filepath.Join(tpl, "build"))
	os.MkdirAll(filepath.Join(root, "engine", "src"), 0o755)
	os.WriteFile(filepath.Join(root, "engine", "src", "Draw.flix"), []byte("mod Draw {}\n"), 0o644)
	exec.Command("git", "-C", root, "init", "-q").Run()
	parent, _, _, code := gateRun(t, root, []string{"--files", "engine/src/Draw.flix"}, okLints(t), nil)
	if code == 0 || !strings.Contains(parent, "templates/demo") {
		t.Errorf("engine のソースの直しで描き出した差が通った: parent=%q code=%d", parent, code)
	}
}

// precommitLog は止めなかった検査の出力の回し先（build/precommit.log）の中身。
func precommitLog(t *testing.T, root string) string {
	t.Helper()
	data, err := os.ReadFile(filepath.Join(root, LogPath))
	if err != nil {
		return ""
	}
	return string(data)
}
