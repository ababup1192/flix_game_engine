package apidigest

// 何を守るか: digest の宣言を説明の頭が backtick でも取りこぼさず読み、節・ファイル → Mod・畳みの出力が決まった形で返ること。

import (
	"os"
	"path/filepath"
	"strings"
	"testing"
)

const textDraw = "## TextDraw — `engine_world/src/TextDraw.flix`\n" +
	"- 幅。\n  `pub def width(text: String): Float64`\n" +
	"- `wrapWidth` で折り返した寸法。\n  `pub def wrappedSize(text: String, wrapWidth: Float64): Vec2.Vec2`\n" +
	"- `pub def bare(): Int32`\n"

func engineWith(t *testing.T, body string) string {
	t.Helper()
	root := t.TempDir()
	dir := filepath.Join(root, "docs", "api-digest")
	if err := os.MkdirAll(dir, 0o755); err != nil {
		t.Fatal(err)
	}
	if err := os.WriteFile(filepath.Join(dir, "w.md"), []byte(body), 0o644); err != nil {
		t.Fatal(err)
	}
	return root
}

func TestEntriesKeepsDeclWhenDocStartsWithBacktick(t *testing.T) {
	es := Entries(strings.Split(textDraw, "\n"))
	if len(es) != 3 {
		t.Fatalf("宣言 3 つのはず: %d", len(es))
	}
	if !strings.Contains(es[1].Decl, "wrappedSize") || !strings.HasPrefix(es[1].Doc, "`wrapWidth`") {
		t.Fatalf("説明と宣言を取り違えた: %+v", es[1])
	}
	if es[2].Doc != "" || !strings.Contains(es[2].Decl, "bare") {
		t.Fatalf("説明の無い宣言: %+v", es[2])
	}
}

func TestSectionsSplitAtHeadings(t *testing.T) {
	root := engineWith(t, "# 頭\n\n"+textDraw+"\n## Other — `a/Other.flix`\n- 別。\n  `pub def x(): Int32`\n")
	secs := Sections(root)
	if len(secs) != 2 || secs[0].Mod != "TextDraw" || len(secs[0].Entries) != 3 || secs[1].Mod != "Other" {
		t.Fatalf("節: %+v", secs)
	}
	if got := secs[0].Lines[len(secs[0].Lines)-1]; strings.TrimSpace(got) == "" {
		t.Fatalf("末尾の空行が残った")
	}
}

func TestFileModsMatchesWholePathOnly(t *testing.T) {
	root := engineWith(t, textDraw+"\n## Draw — `engine_world/src/Draw.flix`\n- a。\n  `pub def a(): Int32`\n")
	if got := FileMods(root, "engine_world/src/Draw.flix"); len(got) != 1 || got[0] != "Draw" {
		t.Fatalf("Draw.flix: %v", got)
	}
	if got := FileMods(root, "src/TextDraw.flix"); len(got) != 0 {
		t.Fatalf("末尾の一致を使わない: %v", got)
	}
}

func TestRenderFoldsToDeclarationsThenCuts(t *testing.T) {
	var b strings.Builder
	b.WriteString("## Big — `a/Big.flix`\n")
	for i := 0; i < 80; i++ {
		b.WriteString("- 説明。\n  `pub def f" + strings.Repeat("x", i%3) + "(a: Int32): Int32`\n")
	}
	s := Sections(engineWith(t, b.String()))[0]
	if full := Render(s, 0, 0); strings.Count(full, "\n")+1 != 160 {
		t.Fatalf("上限なしは全部")
	}
	folded := Render(s, 60, 0)
	lines := strings.Split(folded, "\n")
	if len(lines) != 60 || strings.Contains(folded, "説明") || !strings.Contains(lines[59], "ほか 21 個") {
		t.Fatalf("宣言だけ 59 行 + 続き: %d 行\n%s", len(lines), lines[len(lines)-1])
	}
	if short := Render(s, 60, 400); len([]rune(short)) > 600 || !strings.Contains(short, "bin/fge api Big") {
		t.Fatalf("字数でも切る: %d", len([]rune(short)))
	}
}

func TestRenderSmallSectionKeepsDocs(t *testing.T) {
	s := Sections(engineWith(t, textDraw))[0]
	if got := Render(s, 60, 3000); !strings.Contains(got, "幅。") {
		t.Fatalf("小さい節は説明つき: %q", got)
	}
}
