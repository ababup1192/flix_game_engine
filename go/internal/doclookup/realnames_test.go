package doclookup

// 何を守るか: swarm の担当が推測で打った名前（plans/docsearch.md §1.2）を本物の engine で引いた時、
// 在る物は 1 位に種類つきで出て、無い物は近い名前を出すこと。後退の検査であって効き目の証拠ではない
// （答えを知っている名前なので。効き目は held-out の Mod.名前 で見る）。

import (
	"os"
	"path/filepath"
	"strings"
	"testing"
	"time"
)

func realGuide(t *testing.T, q string) string {
	t.Helper()
	var b strings.Builder
	Guide(&b, engineRoot, q, GuideOptions{})
	return b.String()
}

func needJar(t *testing.T) {
	t.Helper()
	if _, err := os.Stat(filepath.Join(engineRoot, "bin", "flix.jar")); err != nil {
		t.Skip("bin/flix.jar が無いので標準ライブラリの問いは数えない")
	}
}

func TestRealEngineNamesThatExistComeFirst(t *testing.T) {
	for _, q := range []string{"SpatialGrid.build", "SpatialGrid.foldNearIndex", "Render.sprite", "PxSprite.drawQuad"} {
		if got := realGuide(t, q); !strings.HasPrefix(got, "[api] "+q+" — ") {
			t.Errorf("%s の 1 行目が api の当たりでない:\n%s", q, got)
		}
	}
}

func TestRealEngineStdlibNamesThatExistComeFirst(t *testing.T) {
	needJar(t)
	for _, q := range []string{"MutList.push", "MutList.empty", "Vector.sum"} {
		if got := realGuide(t, q); !strings.HasPrefix(got, "[stdlib] "+q+"（Flix ") {
			t.Errorf("%s:\n%s", q, got)
		}
	}
}

func TestRealEngineNamesThatDoNotExistGetNearNames(t *testing.T) {
	needJar(t)
	cases := map[string]string{
		"Array.fill":           "Array.repeat",
		"Float64.sqrt":         "Num.sqrt",
		"Environment.getArgs":  "Sys.Env.Env.getArgs",
		"Color.lerp":           "Color.mix",
		"Render.spriteRotated": "Render.sprite",
		"Render.triangle":      "RawDraw.polygon",
		"Render.polygon":       "RawDraw.polygon",
	}
	for q, want := range cases {
		got := realGuide(t, q)
		if !strings.Contains(got, "どれにもありません") {
			t.Errorf("%s が在ると言った:\n%s", q, got)
		}
		near := ""
		for _, l := range strings.Split(got, "\n") {
			if strings.HasPrefix(l, "近い名前: ") {
				near = l
			}
		}
		if !strings.Contains(near, want) {
			t.Errorf("%s の近い名前に %s がない: %q\n%s", q, want, near, got)
		}
	}
}

// 標準ライブラリを flixdecl で読んだ名前の数と時間（plans/docsearch.md §8.3 の 4）。取りこぼしが増えたら赤にする。
func TestRealStdlibCoverage(t *testing.T) {
	needJar(t)
	r, err := LoadRules(engineRoot)
	if err != nil {
		t.Fatal(err)
	}
	var src Source
	for _, s := range r.Sources {
		if s.Kind == KindStdlib {
			src = s
		}
	}
	start := time.Now()
	ns, err := loadStdlibNames(filepath.Join(engineRoot, src.Jar), src)
	if err != nil {
		t.Fatal(err)
	}
	took := time.Since(start)
	var bang, ops, structs, traits int
	for _, n := range ns {
		switch {
		case strings.HasSuffix(n.Ident, "!"):
			bang++
		case n.Eff != "":
			ops++
		}
		if strings.Contains(n.Signature, " struct ") {
			structs++
		}
		if strings.Contains(n.Signature, " trait ") {
			traits++
		}
	}
	t.Logf("名前 %d（eff の op %d・! つき %d・struct %d・trait %d）・%v", len(ns), ops, bang, structs, traits, took)
	if len(ns) < 4000 || structs+traits < 40 {
		t.Errorf("標準ライブラリの名前の取りこぼし: %d 件・struct+trait %d", len(ns), structs+traits)
	}
}
