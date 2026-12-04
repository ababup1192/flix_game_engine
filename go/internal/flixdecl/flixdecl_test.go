package flixdecl

import (
	"os"
	"path/filepath"
	"strings"
	"testing"
)

func repoRoot() string { return filepath.Join("..", "..", "..") }

// declsOf は 1 つの mod の宣言本文だけを取り出す。
func declsOf(t *testing.T, src, mod string) []string {
	t.Helper()
	for _, md := range ScanText(src) {
		if md.Mod != mod {
			continue
		}
		var out []string
		for _, d := range md.Decls {
			out = append(out, d.Text)
		}
		return out
	}
	return nil
}

func TestDefSignatureStopsAtBody(t *testing.T) {
	got := declsOf(t, "mod M {\n    pub def add(a: Int32, b: Int32): Int32 = a + b\n}\n", "M")
	if len(got) != 1 || got[0] != "pub def add(a: Int32, b: Int32): Int32" {
		t.Fatalf("シグネチャが %q", got)
	}
}

func TestDefSignatureKeepsComparisonOperators(t *testing.T) {
	src := "mod M {\n    pub def near(a: Int32): Bool = a == 1 and a != 2\n}\n"
	got := declsOf(t, src, "M")
	if len(got) != 1 || got[0] != "pub def near(a: Int32): Bool" {
		t.Fatalf("`==` を本体の開始と読み違えた: %q", got)
	}
}

func TestDefSignatureKeepsFatArrow(t *testing.T) {
	src := "mod M {\n    pub def apply(f: Int32 -> Int32 \\ ef): Int32 \\ ef = f(1)\n}\n"
	got := declsOf(t, src, "M")
	if len(got) != 1 || !strings.HasSuffix(got[0], "\\ ef") {
		t.Fatalf("効果注釈まで拾えていない: %q", got)
	}
}

func TestDefSignatureSpansLines(t *testing.T) {
	src := "mod M {\n    pub def wide(\n        a: Int32,\n        b: Int32\n    ): Int32 =\n        a + b\n}\n"
	got := declsOf(t, src, "M")
	if len(got) != 1 || got[0] != "pub def wide( a: Int32, b: Int32 ): Int32" {
		t.Fatalf("複数行のシグネチャが %q", got)
	}
}

func TestTypeAliasSpansLines(t *testing.T) {
	src := "mod M {\n    pub type alias V = {\n        at = Vec2.Vec2,\n        alpha = Float32\n    }\n}\n"
	got := declsOf(t, src, "M")
	if len(got) != 1 || got[0] != "pub type alias V = { at = Vec2.Vec2, alpha = Float32 }" {
		t.Fatalf("複数行の type alias が %q", got)
	}
}

func TestEffOpsAreListed(t *testing.T) {
	src := "mod M {\n    pub eff Audio {\n        /// 音量\n        def setVolume(name: String): Unit\n        def stop(): Unit\n    }\n}\n"
	got := declsOf(t, src, "M")
	want := []string{
		"pub eff Audio",
		"pub eff Audio { def setVolume(name: String): Unit }",
		"pub eff Audio { def stop(): Unit }",
	}
	if strings.Join(got, "\n") != strings.Join(want, "\n") {
		t.Fatalf("eff の op が %q", got)
	}
}

// TestTopLevelEffGoesToSameNamedMod は mod の外の eff を同じ名前の mod の宣言として返す
func TestTopLevelEffGoesToSameNamedMod(t *testing.T) {
	src := "pub eff Load {\n    def report(done: Int32): Unit\n}\n\npub mod Load {\n    pub def runNoop(): Unit = ()\n}\n"
	got := declsOf(t, src, "Load")
	want := []string{
		"pub eff Load",
		"pub eff Load { def report(done: Int32): Unit }",
		"pub def runNoop(): Unit",
	}
	if strings.Join(got, "\n") != strings.Join(want, "\n") {
		t.Fatalf("mod の外の eff が %q", got)
	}
}

// TestEffEndsAtBraceInsideString は eff の範囲だけ文字列リテラルの中の括弧も数える
// ことを縛る。
func TestEffEndsAtBraceInsideString(t *testing.T) {
	src := "mod M {\n    pub eff E {\n        def a(): Unit\n        def brace(): String = \"}\"\n        def c(): Unit\n    }\n}\n"
	got := declsOf(t, src, "M")
	want := []string{"pub eff E", "pub eff E { def a(): Unit }"}
	if strings.Join(got, "\n") != strings.Join(want, "\n") {
		t.Fatalf("eff の終わりが Python とずれている: %q", got)
	}
}

func TestCommentAndStringAreNotParsed(t *testing.T) {
	src := "mod M {\n    // pub def ghost(): Unit\n    pub def quiet(): String = \"pub def inside\"\n}\n"
	got := declsOf(t, src, "M")
	if len(got) != 1 || got[0] != "pub def quiet(): String" {
		t.Fatalf("コメントか文字列の中を宣言と読んだ: %q", got)
	}
}

func TestDocCommentTakesFirstLineOnly(t *testing.T) {
	src := "mod M {\n    /// さきの行\n    /// あとの行\n    pub def f(): Unit = ()\n}\n"
	mods := ScanText(src)
	if len(mods) != 1 || len(mods[0].Decls) != 1 {
		t.Fatalf("宣言が %v", mods)
	}
	if mods[0].Decls[0].Doc != "さきの行" {
		t.Fatalf("doc が %q", mods[0].Decls[0].Doc)
	}
}

func TestDocCommentSurvivesLineCommentsBeforeDecl(t *testing.T) {
	src := "mod M {\n    /// 説明\n    // WhyNot: 一行目\n    //   続き\n    pub def f(): Unit = ()\n}\n"
	mods := ScanText(src)
	if len(mods) != 1 || len(mods[0].Decls) != 1 || mods[0].Decls[0].Doc != "説明" {
		t.Fatalf("// の行の後の宣言の doc が %v", mods)
	}
}

func TestDocCommentSurvivesAnnotationBeforeDecl(t *testing.T) {
	src := "mod M {\n    /// 説明\n    @DontInline\n    pub def f(): Unit = ()\n}\n"
	mods := ScanText(src)
	if len(mods) != 1 || len(mods[0].Decls) != 1 || mods[0].Decls[0].Doc != "説明" {
		t.Fatalf("注釈の後の宣言の doc が %v", mods)
	}
}

func TestLineCommentAloneGivesNoDoc(t *testing.T) {
	src := "mod M {\n    // ただのコメント\n    pub def f(): Unit = ()\n}\n"
	mods := ScanText(src)
	if len(mods) != 1 || len(mods[0].Decls) != 1 || mods[0].Decls[0].Doc != "" {
		t.Fatalf("// の行だけで doc が付いた: %v", mods)
	}
}

func TestDeclOutsideModIsDropped(t *testing.T) {
	if got := ScanText("pub def loose(): Unit = ()\n"); len(got) != 0 {
		t.Fatalf("mod の外の宣言を拾った: %v", got)
	}
}

func TestNestedModIsTracked(t *testing.T) {
	src := "mod Outer {\n    mod Inner {\n        pub def deep(): Unit = ()\n    }\n    pub def shallow(): Unit = ()\n}\n"
	var mods []string
	for _, md := range ScanText(src) {
		mods = append(mods, md.Mod)
	}
	if strings.Join(mods, ",") != "Inner,Outer" {
		t.Fatalf("mod の並びが %v", mods)
	}
}

func TestDeclName(t *testing.T) {
	cases := map[string]string{
		"pub def setScale(v: Float32): Unit":      "setScale",
		"pub enum Shape { case Box }":             "Shape",
		"pub type alias V = { a = Float32 }":      "V",
		"pub eff Audio":                           "Audio",
		"pub eff Audio { def setVolume(): Unit }": "Audio.setVolume",
		"どれでもない":                                  "?",
	}
	for decl, want := range cases {
		if got := DeclName(decl); got != want {
			t.Errorf("DeclName(%q) = %q (期待 %q)", decl, got, want)
		}
	}
}

func TestCollapseHandlesFullWidthSpace(t *testing.T) {
	if got := Collapse("　pub  def\tf()　"); got != "pub def f()" {
		t.Fatalf("全角空白の潰し方が %q", got)
	}
}

func TestTruncateCountsRunes(t *testing.T) {
	if got := Truncate("あいうえお", 3); got != "あいう" {
		t.Fatalf("文字数でなくバイト数で切っている: %q", got)
	}
}

func TestScanFileOnMissingPath(t *testing.T) {
	if _, err := ScanFile(filepath.Join(t.TempDir(), "無い.flix")); err == nil {
		t.Fatal("無いファイルでエラーが返らない")
	}
}

func TestFlixFilesIsSorted(t *testing.T) {
	root := t.TempDir()
	src := filepath.Join(root, "pkg", "src")
	if err := os.MkdirAll(filepath.Join(src, "sub"), 0o755); err != nil {
		t.Fatal(err)
	}
	for _, rel := range []string{"b.flix", "a.flix", filepath.Join("sub", "c.flix"), "d.txt"} {
		if err := os.WriteFile(filepath.Join(src, rel), []byte("mod M {}\n"), 0o644); err != nil {
			t.Fatal(err)
		}
	}
	var got []string
	for _, p := range FlixFiles(root, "pkg/src") {
		got = append(got, RelTo(root, p))
	}
	want := "pkg/src/a.flix,pkg/src/b.flix,pkg/src/sub/c.flix"
	if strings.Join(got, ",") != want {
		t.Fatalf("並びが %v (期待 %s)", got, want)
	}
}

func scanWith(src string, opt ScanOptions) map[string][]Decl {
	out := map[string][]Decl{}
	for _, md := range ScanTextWith(src, opt) {
		out[md.Mod] = append(out[md.Mod], md.Decls...)
	}
	return out
}

func TestScanTextKeepsInnermostModAndIgnoresStructAndTrait(t *testing.T) {
	src := "mod A {\n    mod B {\n        pub def f(): Int32 = 1\n    }\n}\npub struct P {\n    x: Int32\n}\npub trait T[a] {\n    pub def g(x: a): Int32\n}\n"
	got := scanWith(src, ScanOptions{})
	if len(got["B"]) != 1 || len(got) != 1 {
		t.Fatalf("ScanText の読み方が変わった（api-digest の出力が動く）: %v", got)
	}
}

func TestScanTextWithNestedModsJoinsOuterNames(t *testing.T) {
	src := "mod A {\n    mod B {\n        pub def f(): Int32 = 1\n    }\n    pub def h(): Int32 = 2\n}\nmod Sys.Env {\n    pub def k(): Int32 = 3\n}\n"
	got := scanWith(src, ScanOptions{NestedMods: true})
	if len(got["A.B"]) != 1 || len(got["A"]) != 1 || len(got["Sys.Env"]) != 1 {
		t.Fatalf("入れ子の mod を点でつなぐ: %v", got)
	}
}

func TestScanTextWithTypesPicksStructTraitAndTraitMembers(t *testing.T) {
	src := "/// 点\npub struct P[a] {\n    x: a,\n    y: a\n}\npub lawful trait T[a] {\n    /// 1 つ取る\n    pub def g(x: a): Int32\n    pub def h(x: a): Int32 = 1\n}\npub enum E {\n    case X\n}\n"
	got := scanWith(src, ScanOptions{Types: true})
	if len(got["P"]) != 1 || got["P"][0].Doc != "点" || got["P"][0].Line != 2 {
		t.Errorf("struct: %+v", got["P"])
	}
	if len(got["T"]) != 3 || got["T"][0].Text != "pub lawful trait T[a]" || got["T"][1].Doc != "1 つ取る" {
		t.Errorf("trait の頭と中の pub def は trait と同じ名前の mod へ: %+v", got["T"])
	}
	if len(got["E"]) != 1 {
		t.Errorf("mod の外の enum は同じ名前の mod へ: %+v", got["E"])
	}
}

func TestScanTextSetsDeclLine(t *testing.T) {
	got := scanWith("mod M {\n\n    pub def f(): Int32 = 1\n}\n", ScanOptions{})
	if len(got["M"]) != 1 || got["M"][0].Line != 3 {
		t.Fatalf("宣言の行: %+v", got["M"])
	}
}
