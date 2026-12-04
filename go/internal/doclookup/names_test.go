package doclookup

// 何を守るか: Mod の一覧・Mod.名前・近い名前・正規表現らしい字の道が、engine の api-digest・ゲームの src・
// Flix の標準ライブラリを引いて、在る物は種類つきで・無い物は近い名前つきで出すこと。

import (
	"archive/zip"
	"os"
	"path/filepath"
	"strings"
	"testing"
)

const stdlibMutList = "mod MutList {\n    /// 末尾へ足す\n    pub def push(x: a, v: MutList[a, r]): Unit \\ r = ()\n    pub def empty(r: Region[r]): MutList[a, r] = ???\n    pub def push!(x: a): Unit = ()\n}\npub enum MutList[a: Type, r: Eff] {\n    case Cons\n}\n"

const stdlibSysEnv = "mod Sys.Env {\n    pub eff Env {\n        /// 起動の引数\n        def getArgs(): List[String]\n        def getVar(name: String): Option[String]\n    }\n}\n"

const stdlibFloat = "mod Float64 {\n    pub def sin(x: Float64): Float64 = ???\n}\n"

func writeJar(t *testing.T, path string, files map[string]string) {
	t.Helper()
	if err := os.MkdirAll(filepath.Dir(path), 0o755); err != nil {
		t.Fatal(err)
	}
	f, err := os.Create(path)
	if err != nil {
		t.Fatal(err)
	}
	zw := zip.NewWriter(f)
	for name, body := range files {
		w, err := zw.Create(name)
		if err != nil {
			t.Fatal(err)
		}
		w.Write([]byte(body))
	}
	if err := zw.Close(); err != nil {
		t.Fatal(err)
	}
	f.Close()
}

// namesEngine は guideEngine に api-digest の宣言と、Flix の jar・flix.toml を足した engine。
func namesEngine(t *testing.T, withJar bool) string {
	t.Helper()
	engine := guideEngine(t)
	write(t, filepath.Join(engine, "docs", "api-digest", "engine_world.md"), "# API\n\n"+
		"## Render — `engine_world/src/Render.flix`\n"+
		"- 全テクスチャのスプライト。\n  `pub def sprite(texture: String, zIndex: Int32): Item`\n"+
		"- 回したスプライト。\n  `pub def spriteFlipped(texture: String): Item`\n"+
		"- 多角形を塗る。\n  `pub def polygon(points: List[Vec2.Vec2]): Item`\n"+
		"\n## Color — `engine/src/Color.flix`\n"+
		"- 2 色を混ぜる。\n  `pub def mix(a: Color, b: Color, t: Float64): Color`\n"+
		"\n## Num — `engine/src/Num.flix`\n"+
		"- 平方根。\n  `pub def sqrt(x: Float64): Float64`\n"+
		"\n## Audio — `engine/src/Audio.flix`\n- `pub eff Audio`\n- `pub eff Audio { def playAudio(name: String): Unit }`\n")
	write(t, filepath.Join(engine, "flix.toml"), "[package]\nversion = \"0.1.0\"\nflix = \"0.80.0\"\n")
	if withJar {
		writeJar(t, filepath.Join(engine, "bin", "flix.jar"), map[string]string{
			"src/library/MutList.flix":     stdlibMutList,
			"src/library/Sys/Env.flix":     stdlibSysEnv,
			"src/library/Float64.flix":     stdlibFloat,
			"src/library/Fixpoint3/X.flix": "mod Fixpoint3.X {\n    pub def hidden(): Int32 = 1\n}\n",
		})
	}
	return engine
}

func gameWithSrc(t *testing.T) string {
	t.Helper()
	game := t.TempDir()
	write(t, filepath.Join(game, "src", "Hero.flix"), "mod Hero {\n    /// 勇者を作る\n    pub def make(name: String): Hero = ???\n}\n")
	return game
}

func guideOut(t *testing.T, engine, q string, opt GuideOptions) string {
	t.Helper()
	got, _ := guide(t, engine, q, opt)
	return got
}

func TestModListShowsEveryPubWithOutlineHint(t *testing.T) {
	for _, q := range []string{"Render", "Render."} {
		got := guideOut(t, namesEngine(t, true), q, GuideOptions{})
		for _, want := range []string{"[api] Render — engine_world/src/Render.flix（pub 3 個）", "  sprite(texture: String, zIndex: Int32): Item — 全テクスチャのスプライト。", "  polygon(points: List[Vec2.Vec2]): Item", "bin/fge refactor outline engine_world/src/Render.flix", "bin/fge refactor show Render.<名前>"} {
			if !strings.Contains(got, want) {
				t.Errorf("%q に %q がない:\n%s", q, want, got)
			}
		}
	}
}

func TestModListTruncatesAtMaxLinesAll(t *testing.T) {
	engine := namesEngine(t, false)
	var b strings.Builder
	b.WriteString("# API\n\n## Big — `engine/src/Big.flix`\n")
	for i := 0; i < 80; i++ {
		b.WriteString("- `pub def f" + strings.Repeat("a", i%7) + string(rune('a'+i%26)) + string(rune('a'+i/26)) + "(): Int32`\n")
	}
	write(t, filepath.Join(engine, "docs", "api-digest", "big.md"), b.String())
	got := guideOut(t, engine, "Big", GuideOptions{})
	if !strings.Contains(got, "ほか ") || !strings.Contains(got, "bin/fge guide Big.<頭の字>") {
		t.Errorf("切れた時の案内がない:\n%s", got)
	}
	if n := strings.Count(got, "\n"); n > 60 {
		t.Errorf("%d 行（maxLinesAll は 60）", n)
	}
}

func TestQualifiedNameShowsApiWithBodyHint(t *testing.T) {
	got := guideOut(t, namesEngine(t, true), "Render.sprite", GuideOptions{Prefix: "engine/"})
	for _, want := range []string{"[api] Render.sprite — engine/engine_world/src/Render.flix", "      全テクスチャのスプライト。", "      `pub def sprite(texture: String, zIndex: Int32): Item`", "本文: bin/fge refactor show Render.sprite"} {
		if !strings.Contains(got, want) {
			t.Errorf("%q がない:\n%s", want, got)
		}
	}
}

func TestQualifiedNameFromStdlibShowsSignatureAndFlixVersion(t *testing.T) {
	got := guideOut(t, namesEngine(t, true), "MutList.push", GuideOptions{})
	if !strings.HasPrefix(got, "[stdlib] MutList.push（Flix 0.80.0 の標準ライブラリ）\n") || !strings.Contains(got, "`pub def push(x: a, v: MutList[a, r]): Unit \\ r`") {
		t.Errorf("標準ライブラリの当たり:\n%s", got)
	}
	if strings.Contains(got, "refactor show") {
		t.Errorf("標準ライブラリには refactor の案内を出さない:\n%s", got)
	}
}

func TestQualifiedNameKeepsBangInStdlibName(t *testing.T) {
	got := guideOut(t, namesEngine(t, true), "MutList.push!", GuideOptions{})
	if !strings.Contains(got, "[stdlib] MutList.push!（") {
		t.Errorf("! つきの名前:\n%s", got)
	}
}

func TestQualifiedNameFindsEffOpUnderEffName(t *testing.T) {
	for _, q := range []string{"Sys.Env.Env.getArgs", "Sys.Env.getArgs"} {
		got := guideOut(t, namesEngine(t, true), q, GuideOptions{})
		if !strings.Contains(got, "[stdlib] Sys.Env.Env.getArgs") {
			t.Errorf("%s で eff の op が出ない:\n%s", q, got)
		}
	}
}

func TestQualifiedNameFromGameSrc(t *testing.T) {
	game := gameWithSrc(t)
	got := guideOut(t, namesEngine(t, true), "Hero.make", GuideOptions{Game: game, Prefix: "engine/"})
	if !strings.Contains(got, "[src] Hero.make — src/Hero.flix:3") || strings.Contains(got, "engine/src/") {
		t.Errorf("ゲームの src の当たり（engine の前置きは付けない）:\n%s", got)
	}
	if got := guideOut(t, namesEngine(t, true), "Hero.make", GuideOptions{}); !strings.Contains(got, "どれにもありません") {
		t.Errorf("game を渡さなければ src は引かない:\n%s", got)
	}
}

func TestMissingNameSuggestsSameModNeighbours(t *testing.T) {
	got := guideOut(t, namesEngine(t, true), "Render.spriteRotated", GuideOptions{})
	if !strings.Contains(got, "Render.spriteRotated は engine・このゲームの src・Flix 0.80.0 の標準ライブラリのどれにもありません") {
		t.Errorf("無いと言う:\n%s", got)
	}
	if !strings.Contains(got, "近い名前: Render.sprite\n") {
		t.Errorf("同じ mod の近い名前:\n%s", got)
	}
}

func TestMissingNameUsesIdentifierSynonyms(t *testing.T) {
	got := guideOut(t, namesEngine(t, true), "Color.lerp", GuideOptions{})
	if !strings.Contains(got, "近い名前: Color.mix") {
		t.Errorf("identifiers の言い換え（Godot lerp・Bevy mix）:\n%s", got)
	}
}

func TestMissingNameFindsSameNameInOtherMod(t *testing.T) {
	cases := map[string]string{"Float64.sqrt": "Num.sqrt", "Environment.getArgs": "Sys.Env.Env.getArgs"}
	for q, want := range cases {
		got := guideOut(t, namesEngine(t, true), q, GuideOptions{})
		if !strings.Contains(got, "近い名前: ") || !strings.Contains(got, want) {
			t.Errorf("%s の近い名前に %s がない:\n%s", q, want, got)
		}
	}
}

func TestMissingNameWithoutStdlibSaysSo(t *testing.T) {
	got := guideOut(t, namesEngine(t, false), "MutList.push", GuideOptions{})
	if !strings.Contains(got, "標準ライブラリは引けません") || strings.Contains(got, "Flix  ") {
		t.Errorf("jar が無い時の文:\n%s", got)
	}
}

func TestMissingNameWithNothingNearSaysSeeAlso(t *testing.T) {
	got := guideOut(t, namesEngine(t, true), "Zzz.qqqqqq", GuideOptions{})
	if !strings.Contains(got, "どれにもありません") || !strings.Contains(got, "bin/fge refactor search") {
		t.Errorf("何も無い時:\n%s", got)
	}
}

func TestStdlibSkipListHidesInternalMods(t *testing.T) {
	if got := guideOut(t, namesEngine(t, true), "Fixpoint3.X.hidden", GuideOptions{}); strings.Contains(got, "[stdlib]") {
		t.Errorf("skip の下は引かない:\n%s", got)
	}
}

func TestRegexLikeQueryTurnsSymbolsIntoWords(t *testing.T) {
	cases := map[string]string{"draw.*Text": "draw Text", "Render.": "Render.", "a|b": "a b", "foo(bar)": "foo bar"}
	for q, want := range cases {
		if got := regexToWords(q, "*+?[](){}|^$\\"); q != "Render." && got != want {
			t.Errorf("%q → %q（want %q）", q, got, want)
		}
	}
	got := guideOut(t, namesEngine(t, true), "Render.*", GuideOptions{})
	if !strings.Contains(got, "[api] Render — ") || !strings.Contains(got, "pub 3 個") {
		t.Errorf("記号を替えた問いが mod に当たれば一覧:\n%s", got)
	}
}

func TestFileLikeQueryIsNotAName(t *testing.T) {
	got := guideOut(t, namesEngine(t, true), "README.md", GuideOptions{})
	if strings.Contains(got, "どれにもありません") {
		t.Errorf("README.md を名前として外さない:\n%s", got)
	}
}

func TestUnknownCapitalWordFallsThroughToWords(t *testing.T) {
	got := guideOut(t, namesEngine(t, true), "SubViewport", GuideOptions{})
	if strings.Contains(got, "どれにもありません") {
		t.Errorf("mod でない大文字の 1 語は BM25 へ:\n%s", got)
	}
}

func TestKindFilterLimitsNameHits(t *testing.T) {
	got := guideOut(t, namesEngine(t, true), "MutList.push", GuideOptions{Kinds: []Kind{KindAPI}})
	if strings.Contains(got, "[stdlib] MutList.push（") {
		t.Errorf("--kind api では標準ライブラリを出さない:\n%s", got)
	}
}

func TestSrcDeclarationsAreAlsoSearchedByWords(t *testing.T) {
	game := gameWithSrc(t)
	got := guideOut(t, namesEngine(t, true), "勇者 make", GuideOptions{Game: game})
	if !strings.Contains(got, "[src] src/Hero.flix:3: pub def make(name: String): Hero") {
		t.Errorf("語の問いでも src の宣言が当たる:\n%s", got)
	}
}
