package tape

import (
	"os"
	"path/filepath"
	"strings"
	"testing"
)

// gameTapeDir は root をゲームのルート（シナリオつき）にし、その debug/tape/x に other.tape.json と動画を置いたフォルダを返す。
func gameTapeDir(t *testing.T, withGame bool) string {
	t.Helper()
	root := t.TempDir()
	if withGame {
		writeGame(t, root)
	}
	dir := filepath.Join(root, "debug", "tape", "x")
	if err := os.MkdirAll(dir, 0o755); err != nil {
		t.Fatal(err)
	}
	makeVideo(t, filepath.Join(dir, VideoFile), 1)
	if err := os.WriteFile(filepath.Join(dir, TapeFile), readFile(t, otherPath), 0o644); err != nil {
		t.Fatal(err)
	}
	return dir
}

func builtPage(t *testing.T, dir string) string {
	t.Helper()
	if _, err := Build(Options{Dir: dir, Commit: "abc1234"}); err != nil {
		t.Fatal(err)
	}
	return string(readFile(t, filepath.Join(dir, IndexFile)))
}

func TestBuildEmbedsGraphFromTheYarnFolder(t *testing.T) {
	// ゲームのルート（project.json）から tape.json の yarn のフォルダを読み、分岐のグラフを頁に埋める。
	if page := builtPage(t, gameTapeDir(t, true)); !strings.Contains(page, `"graph":{"h":{"w":`) || !strings.Contains(page, `"id":"Sleep"`) {
		t.Fatal("頁にグラフが入っていない")
	}
}

func TestBuildEmbedsReadingScript(t *testing.T) {
	// 同じフォルダからシナリオ原稿の Markdown を作って頁に埋める（話し手は id のまま・選択肢は ◆）。
	if page := builtPage(t, gameTapeDir(t, true)); !strings.Contains(page, `# シナリオ原稿 — 灯台守の夜`) || !strings.Contains(page, `◆ 選ぶ`) {
		t.Fatal("頁にシナリオ原稿が入っていない")
	}
}

func TestBuildWithoutGameRootHasNoGraph(t *testing.T) {
	// ゲームのルートが見つからなければ、グラフもシナリオ原稿も埋めない。
	if page := builtPage(t, gameTapeDir(t, false)); strings.Contains(page, `"graph":`) || strings.Contains(page, `"script":`) {
		t.Fatal("シナリオの無い頁にグラフかシナリオ原稿が入った")
	}
}

func TestBuildWithBrokenVocabStillWritesThePage(t *testing.T) {
	// vocab.json が壊れていても頁は作り、グラフとシナリオ原稿は載せずに注意を出す。
	dir := gameTapeDir(t, true)
	if err := os.WriteFile(filepath.Join(dir, "..", "..", "..", "assets", "talk", "vocab.json"), []byte("{"), 0o644); err != nil {
		t.Fatal(err)
	}
	var warn strings.Builder
	if _, err := Build(Options{Dir: dir, Commit: "abc1234", Warn: &warn}); err != nil {
		t.Fatal(err)
	}
	page := string(readFile(t, filepath.Join(dir, IndexFile)))
	if strings.Contains(page, `"graph":`) || !strings.Contains(warn.String(), "シナリオ") {
		t.Fatalf("注意: %q", warn.String())
	}
}
