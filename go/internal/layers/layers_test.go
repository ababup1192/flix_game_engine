package layers

import (
	"os"
	"path/filepath"
	"strings"
	"testing"
)

const tinyManifest = `{
 "roles": [
  {"name": "base",  "kind": "pure",   "deps": [], "packages": ["engine"]},
  {"name": "scene", "kind": "pure",   "deps": ["base"], "packages": ["engine"]},
  {"name": "renderer", "kind": "effect", "deps": ["scene"], "packages": ["render_gl"],
   "sections": [{"name": "plan", "deps": []}, {"name": "gl", "deps": ["plan"]}]}
 ],
 "sources": {"src": ["engine/src", "render_gl/src"], "test": ["engine/test"]},
 "rules": [
  {"where": "engine/src/core/", "role": "base"},
  {"where": "engine/src/", "role": "scene"},
  {"where": "render_gl/src/", "regex": "^Gl", "role": "renderer:gl"},
  {"where": "render_gl/src/", "role": "renderer:plan"},
  {"where": "engine/test/", "heads": ["Vec"], "role": "base"},
  {"where": "engine/test/", "role": "scene"}
 ],
 "exceptions": {"engine/src/core/Odd.flix": "scene"},
 "frozen": {"reverseEdges": [{"from": "renderer:plan", "to": "renderer:gl", "refs": 2}]}
}`

func repo(t *testing.T, manifest string, extra map[string]string) string {
	t.Helper()
	root := t.TempDir()
	files := map[string]string{
		"bin/lint-rules/layers.json":   manifest,
		"engine/src/core/Vec2.flix":    "mod Vec2 {}\n",
		"engine/src/core/Odd.flix":     "mod Odd {}\n",
		"engine/src/Scene3d.flix":      "mod Scene3d {}\n",
		"render_gl/src/GlRows.flix":    "mod GlRows {}\n",
		"render_gl/src/Paint.flix":     "mod Paint {}\n",
		"engine/test/TestVec2.flix":    "mod TestVec2 {}\n",
		"engine/test/TestScene3d.flix": "mod TestScene3d {}\n",
	}
	for k, v := range extra {
		files[k] = v
	}
	for rel, text := range files {
		p := filepath.Join(root, filepath.FromSlash(rel))
		if err := os.MkdirAll(filepath.Dir(p), 0o755); err != nil {
			t.Fatal(err)
		}
		if err := os.WriteFile(p, []byte(text), 0o644); err != nil {
			t.Fatal(err)
		}
	}
	return root
}

func load(t *testing.T, root string) *Manifest {
	t.Helper()
	m, err := Load(root)
	if err != nil {
		t.Fatal(err)
	}
	return m
}

func TestHeadWord(t *testing.T) {
	cases := []struct {
		below string
		test  bool
		want  string
	}{
		{"PhysicsWorld2d.flix", false, "Physics"},
		{"App/Internal/Runner.flix", false, "App"},
		{"TestPxSprite.flix", true, "Px"},
		{"TestPxSprite.flix", false, "Test"},
	}
	for _, c := range cases {
		if got := HeadWord(c.below, c.test); got != c.want {
			t.Errorf("HeadWord(%q, %v) = %q, want %q", c.below, c.test, got, c.want)
		}
	}
}

// 規則と例外表が全ファイルを 1 度ずつ覆い、例外は規則を上書きし、最初に当たった規則が効く。
func TestCoverAssignsEveryFileOnce(t *testing.T) {
	root := repo(t, tinyManifest, nil)
	m := load(t, root)
	rep, err := Cover(root, m)
	if err != nil {
		t.Fatal(err)
	}
	if len(rep.Problems) != 0 {
		t.Fatalf("problems: %v", rep.Problems)
	}
	want := map[string]string{
		"engine/src/core/Vec2.flix":    "base",
		"engine/src/core/Odd.flix":     "scene",
		"engine/src/Scene3d.flix":      "scene",
		"render_gl/src/GlRows.flix":    "renderer:gl",
		"render_gl/src/Paint.flix":     "renderer:plan",
		"engine/test/TestVec2.flix":    "base",
		"engine/test/TestScene3d.flix": "scene",
	}
	for p, n := range want {
		if rep.Assigned[p] != n {
			t.Errorf("%s -> %q, want %q", p, rep.Assigned[p], n)
		}
	}
	if rep.SrcFiles != 5 || rep.TestFiles != 2 {
		t.Errorf("src %d test %d", rep.SrcFiles, rep.TestFiles)
	}
}

func problems(t *testing.T, manifest string, extra map[string]string) string {
	t.Helper()
	root := repo(t, manifest, extra)
	rep, err := Cover(root, load(t, root))
	if err != nil {
		t.Fatal(err)
	}
	return strings.Join(rep.Problems, "\n")
}

// どの規則にも当たらないファイル・効かない規則・規則と同じ例外・実在しない例外は止まる。
func TestCoverRejectsGapsAndDeadEntries(t *testing.T) {
	gap := strings.Replace(tinyManifest, `{"where": "engine/src/", "role": "scene"},`, "", 1)
	if got := problems(t, gap, nil); !strings.Contains(got, "engine/src/Scene3d.flix はどの規則にも例外表にも当たりません") {
		t.Errorf("gap: %s", got)
	}
	dead := strings.Replace(tinyManifest, `"rules": [`, `"rules": [{"where": "engine/src/", "role": "base"},`, 1)
	if got := problems(t, dead, nil); !strings.Contains(got, "はどのファイルにも効きません") {
		// 先頭の規則が全部を取るので、後ろの規則が隠れる
		t.Errorf("dead: %s", got)
	}
	redundant := strings.Replace(tinyManifest, `"engine/src/core/Odd.flix": "scene"`, `"engine/src/core/Odd.flix": "base"`, 1)
	if got := problems(t, redundant, nil); !strings.Contains(got, "規則（rules[0]）と同じ base です") {
		t.Errorf("redundant: %s", got)
	}
	ghost := strings.Replace(tinyManifest, `"exceptions": {`, `"exceptions": {"engine/src/Gone.flix": "scene", `, 1)
	if got := problems(t, ghost, nil); !strings.Contains(got, "engine/src/Gone.flix はファイルがありません") {
		t.Errorf("ghost: %s", got)
	}
	badNode := strings.Replace(tinyManifest, `"engine/src/core/Odd.flix": "scene"`, `"engine/src/core/Odd.flix": "nowhere"`, 1)
	if got := problems(t, badNode, nil); !strings.Contains(got, `振り先 "nowhere" は役にありません`) {
		t.Errorf("badNode: %s", got)
	}
}

// 役の packages の外のパッケージにある src と、ファイルの無い packages の列は止まる。
func TestCoverChecksPackagesColumn(t *testing.T) {
	wrong := strings.Replace(tinyManifest, `"deps": ["base"], "packages": ["engine"]`, `"deps": ["base"], "packages": ["engine", "engine_world"]`, 1)
	if got := problems(t, wrong, nil); !strings.Contains(got, "役 scene の packages に engine_world がありますが") {
		t.Errorf("stale package: %s", got)
	}
	moved := strings.Replace(tinyManifest, `"packages": ["render_gl"]`, `"packages": ["engine"]`, 1)
	if got := problems(t, moved, nil); !strings.Contains(got, "の外のパッケージにあります") {
		t.Errorf("outside package: %s", got)
	}
}

func TestCyclicDepsAreRejected(t *testing.T) {
	cyc := strings.Replace(tinyManifest, `"deps": [], "packages": ["engine"]}`, `"deps": ["scene"], "packages": ["engine"]}`, 1)
	if got := problems(t, cyc, nil); !strings.Contains(got, "役の依存に循環があります") {
		t.Errorf("cycle: %s", got)
	}
}

const (
	tinyDecls = "# fge-refactor-decls 1\n" +
		"def-decl\tengine/src/Scene3d.flix\t1\t1\t1\t2\tScene3d.make\tScene3d.make\text=1:1:1:9\n" +
		"def-decl\tengine/src/core/Vec2.flix\t1\t1\t1\t2\tVec2.zero\tVec2.zero\text=1:1:1:9\n" +
		"def-decl\trender_gl/src/GlRows.flix\t1\t1\t1\t2\tGlRows.rows\tGlRows.rows\text=1:1:1:9\n"
	// base → scene（逆向き）1・scene → base（許す向き）1・plan → gl（逆向き）2・同じ振り先の中 1・test から 1
	tinyRefs = "# fge-refactor-refs 1\n" +
		"def-use\tengine/src/core/Vec2.flix\t1\t1\tScene3d.make\tVec2.zero\n" +
		"def-use\tengine/src/Scene3d.flix\t1\t1\tVec2.zero\tScene3d.make\n" +
		"def-use\trender_gl/src/Paint.flix\t1\t1\tGlRows.rows\tPaint.x\n" +
		"def-use\trender_gl/src/Paint.flix\t2\t1\tGlRows.rows\tPaint.y\n" +
		"def-use\tengine/src/core/Odd.flix\t1\t1\tScene3d.make\tOdd.a\n" +
		"def-use\tengine/test/TestVec2.flix\t1\t1\tScene3d.make\tTestVec2.a\n"
)

func withIndex(t *testing.T) (string, *Manifest) {
	t.Helper()
	root := repo(t, tinyManifest, map[string]string{
		"build/refactor/spans-resolved.decl.tsv": tinyDecls,
		"build/refactor/spans-resolved.refs.tsv": tinyRefs,
	})
	return root, load(t, root)
}

// 逆向きだけを数え、許した向き・同じ振り先の中・test からの参照は数えない。frozen と食い違えば --check が 1 を返す。
func TestEdgesCountsOnlyReverseDirections(t *testing.T) {
	root, m := withIndex(t)
	files, _ := ListFiles(root, m)
	ix, err := LoadIndex(root)
	if err != nil {
		t.Fatal(err)
	}
	rep, err := Edges(m, ix, files)
	if err != nil {
		t.Fatal(err)
	}
	// base → scene は逆向き 1。scene → base は許す。plan → gl は frozen の 2 件（逆向き）。
	got := map[string]int{}
	for _, r := range rep.Reverse {
		got[r.From+">"+r.To] = r.Refs
	}
	if got["base>scene"] != 1 || got["renderer:plan>renderer:gl"] != 2 || len(got) != 2 {
		t.Fatalf("reverse = %v", got)
	}
	if rep.RoleBoundary != 1 || rep.SectionOnly != 2 {
		t.Errorf("boundary %d section %d", rep.RoleBoundary, rep.SectionOnly)
	}
	diffs := CompareFrozen(m, rep)
	if len(diffs) != 1 || !strings.Contains(diffs[0], "base → scene: frozen に無い組") {
		t.Errorf("diffs = %v", diffs)
	}
}

func TestTestRolesTakesTheHighestRoleReferenced(t *testing.T) {
	root, m := withIndex(t)
	files, _ := ListFiles(root, m)
	ix, _ := LoadIndex(root)
	got := TestRoles(m, ix, files)
	if got["engine/test/TestVec2.flix"] != "scene" {
		t.Errorf("TestVec2 -> %q", got["engine/test/TestVec2.flix"])
	}
	if got["engine/test/TestScene3d.flix"] != "" {
		t.Errorf("TestScene3d -> %q（引く物が無ければ空）", got["engine/test/TestScene3d.flix"])
	}
}

func TestRunDispatchAndCheckExitCode(t *testing.T) {
	root, _ := withIndex(t)
	var out, errOut strings.Builder
	code, err := Run(&out, &errOut, root, []string{"edges", "--check"})
	if err != nil || code != 1 || !strings.Contains(errOut.String(), "frozen") {
		t.Fatalf("code=%d err=%v out=%s err=%s", code, err, out.String(), errOut.String())
	}
	out.Reset()
	errOut.Reset()
	if code, _ := Run(&out, &errOut, root, []string{"cover"}); code != 0 {
		t.Fatalf("cover code=%d %s", code, errOut.String())
	}
}

func TestParseLogKeepsOnlyFlixFiles(t *testing.T) {
	got := parseLog("@@abc|題 1\n\nengine/src/A.flix\nREADME.md\n@@def|題 2\nrender_gl/src/B.flix\n")
	if len(got) != 2 || len(got[0].Files) != 1 || got[1].Files[0] != "render_gl/src/B.flix" || got[0].Subject != "題 1" {
		t.Fatalf("got %+v", got)
	}
}
