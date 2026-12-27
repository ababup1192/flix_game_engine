package layers

import (
	"crypto/sha256"
	"encoding/hex"
	"os"
	"path/filepath"
	"strings"
	"testing"
	"time"
)

func engineRoot(t *testing.T) string {
	t.Helper()
	dir, err := os.Getwd()
	if err != nil {
		t.Fatal(err)
	}
	for {
		if _, err := os.Stat(filepath.Join(dir, "bin", "lint-rules", "layers.json")); err == nil {
			return dir
		}
		up := filepath.Dir(dir)
		if up == dir {
			t.Skip("layers.json のある根が見つかりません")
		}
		dir = up
	}
}

// layers add・freeze が書き換えても、差分が出るのは足した行だけにする（書き出しが今のファイルの形と同じ）。
func TestMarshalKeepsLayersJsonByteForByte(t *testing.T) {
	root := engineRoot(t)
	m, err := Load(root)
	if err != nil {
		t.Fatal(err)
	}
	got, err := m.Marshal()
	if err != nil {
		t.Fatal(err)
	}
	want, _ := os.ReadFile(filepath.Join(root, "bin", "lint-rules", "layers.json"))
	if strings.TrimRight(string(got), "\n") != strings.TrimRight(string(want), "\n") {
		t.Fatalf("書き出しが layers.json と違います（先頭の違い: %q）", firstDiff(string(want), string(got)))
	}
}

func firstDiff(a, b string) string {
	n := min(len(a), len(b))
	for i := 0; i < n; i++ {
		if a[i] != b[i] {
			return a[max(0, i-30):min(len(a), i+30)] + " ≠ " + b[max(0, i-30):min(len(b), i+30)]
		}
	}
	return "長さが違う"
}

func writeDocs(t *testing.T, root string, m *Manifest) {
	t.Helper()
	text, err := GenDocs(m)
	if err != nil {
		t.Fatal(err)
	}
	p := filepath.Join(root, DocsPath)
	if err := os.MkdirAll(filepath.Dir(p), 0o755); err != nil {
		t.Fatal(err)
	}
	if err := os.WriteFile(p, []byte(text), 0o644); err != nil {
		t.Fatal(err)
	}
}

func runCheck(t *testing.T, manifest string, decls string) (int, string, string) {
	t.Helper()
	root := repo(t, manifest, map[string]string{
		"build/refactor/spans-resolved.decl.tsv": decls,
		"build/refactor/spans-resolved.refs.tsv": tinyRefs,
	})
	writeDocs(t, root, load(t, root))
	var out, errOut strings.Builder
	code, err := Check(&out, &errOut, root, load(t, root), CheckOptions{})
	if err != nil {
		t.Fatal(err)
	}
	return code, out.String(), errOut.String()
}

const frozenBoth = `"frozen": {"reverseEdges": [{"from": "renderer:plan", "to": "renderer:gl", "refs": 2}, {"from": "base", "to": "scene", "refs": 1}]}`

// 凍結に無い逆向きは止め、凍結に入っている物は通す。
func TestCheckStopsNewReverseEdgeAndPassesFrozenOne(t *testing.T) {
	code, _, errOut := runCheck(t, tinyManifest, tinyDecls)
	if code != 1 || !strings.Contains(errOut, "L1 逆向き が増えました") || !strings.Contains(errOut, "base → scene: 凍結 0・今 1") {
		t.Fatalf("新しい逆向きで止まるはず: code=%d %s", code, errOut)
	}
	withFrozen := strings.Replace(tinyManifest, `"frozen": {"reverseEdges": [{"from": "renderer:plan", "to": "renderer:gl", "refs": 2}]}`, frozenBoth, 1)
	code, out, errOut := runCheck(t, withFrozen, tinyDecls)
	if code != 0 {
		t.Fatalf("凍結の物は通るはず: code=%d out=%s err=%s", code, out, errOut)
	}
}

// 凍結より減った時は通し、縮めるよう知らせる。
func TestCheckPassesShrunkEdgesWithHint(t *testing.T) {
	grown := strings.Replace(tinyManifest, `"refs": 2}]}`, `"refs": 5}, {"from": "base", "to": "scene", "refs": 3}]}`, 1)
	code, out, errOut := runCheck(t, grown, tinyDecls)
	if code != 0 || !strings.Contains(out, "が減りました") {
		t.Fatalf("code=%d out=%s err=%s", code, out, errOut)
	}
}

// 参照が 0 の pub が新しく足されると止まり、publicApi に書けば通る。
func TestCheckStopsNewUnusedPub(t *testing.T) {
	frozen := strings.Replace(tinyManifest, `"frozen": {"reverseEdges": [{"from": "renderer:plan", "to": "renderer:gl", "refs": 2}]}`, frozenBoth, 1)
	decls := tinyDecls + "def-decl\tengine/src/Scene3d.flix\t5\t1\t5\t2\tScene3d.orphan\tScene3d.orphan\tpub ext=5:1:5:9\n"
	code, _, errOut := runCheck(t, frozen, decls)
	if code != 1 || !strings.Contains(errOut, "L4 参照が 0 の pub が増えました: Scene3d.orphan") {
		t.Fatalf("code=%d %s", code, errOut)
	}
	api := strings.Replace(frozen, `"exceptions"`, `"publicApi": {"Scene3d.orphan": "区画 LOD"}, "exceptions"`, 1)
	if code, _, errOut := runCheck(t, api, decls); code != 0 {
		t.Fatalf("publicApi に書けば通るはず: %d %s", code, errOut)
	}
}

// trait の instance の def は、名前で引く呼び手が無くても数えない。
func TestCheckSkipsUnusedInstanceDef(t *testing.T) {
	frozen := strings.Replace(tinyManifest, `"frozen": {"reverseEdges": [{"from": "renderer:plan", "to": "renderer:gl", "refs": 2}]}`, frozenBoth, 1)
	decls := tinyDecls + "def-decl\tengine/src/Scene3d.flix\t5\t1\t5\t2\tzRange\tzRange\tpub inst ext=5:1:5:9\n"
	if code, _, errOut := runCheck(t, frozen, decls); code != 0 {
		t.Fatalf("instance の def で止まった: %d %s", code, errOut)
	}
}

// 純粋な役のファイルに `\ IO` が新しく入ると止まる。
func TestCheckStopsNewIOInPureRole(t *testing.T) {
	frozen := strings.Replace(tinyManifest, `"frozen": {"reverseEdges": [{"from": "renderer:plan", "to": "renderer:gl", "refs": 2}]}`, `"ioForbidden": ["scene"], `+frozenBoth, 1)
	root := repo(t, frozen, map[string]string{
		"engine/src/Scene3d.flix":                "mod Scene3d {\n    pub def make(): Unit \\ IO = ()\n}\n",
		"build/refactor/spans-resolved.decl.tsv": strings.Replace(tinyDecls, "Scene3d.make\tScene3d.make\text=1:1:1:9", "Scene3d.make\tScene3d.make\tpub ext=2:5:2:30", 1),
		"build/refactor/spans-resolved.refs.tsv": tinyRefs,
	})
	writeDocs(t, root, load(t, root))
	var out, errOut strings.Builder
	code, err := Check(&out, &errOut, root, load(t, root), CheckOptions{})
	if err != nil || code != 1 || !strings.Contains(errOut.String(), "L3 純粋な役のファイルに新しく `\\ IO` が入りました: engine/src/Scene3d.flix") {
		t.Fatalf("code=%d err=%v %s", code, err, errOut.String())
	}
}

func TestHasIOReadsOnlyTheSignature(t *testing.T) {
	lines := []string{"    pub def a(x: Int32): Int32 \\ IO =", "        x", "    pub def b(): Int32 = IO.f()"}
	if !hasIO(lines, 1, 5) {
		t.Error("署名の \\ IO を見落とした")
	}
	if hasIO(lines, 3, 5) {
		t.Error("本文の IO を署名として数えた")
	}
}

// 別の役の Internal を引く参照は、凍結に無ければ止まる。
func TestCheckStopsInternalReferenceAcrossRoles(t *testing.T) {
	frozen := strings.Replace(tinyManifest, `"frozen": {"reverseEdges": [{"from": "renderer:plan", "to": "renderer:gl", "refs": 2}]}`, frozenBoth, 1)
	decls := tinyDecls + "def-decl\tengine/src/Scene3d.flix\t9\t1\t9\t2\tScene3d.Internal.x\tScene3d.Internal.x\text=9:1:9:9\n"
	root := repo(t, frozen, map[string]string{
		"build/refactor/spans-resolved.decl.tsv": decls,
		"build/refactor/spans-resolved.refs.tsv": tinyRefs + "def-use\tengine/src/core/Vec2.flix\t3\t1\tScene3d.Internal.x\tVec2.f\n",
	})
	writeDocs(t, root, load(t, root))
	var out, errOut strings.Builder
	code, _ := Check(&out, &errOut, root, load(t, root), CheckOptions{})
	if code != 1 || !strings.Contains(errOut.String(), "L6 別の役の Internal が増えました") || !strings.Contains(errOut.String(), "base → scene: 凍結 0・今 1") {
		t.Fatalf("code=%d %s", code, errOut.String())
	}
}

func TestEffectUsesFindsQualifiedAndImportedNames(t *testing.T) {
	root := t.TempDir()
	decl := "mod Platform {\n    pub eff Input {\n        def poll(): Int32\n    }\n}\n"
	use := "mod Game {\n    use Platform.{Input}\n    // \\ Platform.Input は注釈\n" +
		"    def a(): Int32 \\ Platform.Input = 1\n    def b(): Int32 \\ { Input, IO } = 2\n    def c(): Int32 = \"\\ Platform.Input\"\n}\n"
	for p, s := range map[string]string{"engine/src/Platform.flix": decl, "engine_world/src/Game.flix": use} {
		if err := os.MkdirAll(filepath.Dir(filepath.Join(root, p)), 0o755); err != nil {
			t.Fatal(err)
		}
		if err := os.WriteFile(filepath.Join(root, p), []byte(s), 0o644); err != nil {
			t.Fatal(err)
		}
	}
	files := []File{{Path: "engine/src/Platform.flix", Kind: Src}, {Path: "engine_world/src/Game.flix", Kind: Src}}
	effs, err := FindEffects(root, files)
	if err != nil || len(effs) != 1 || effs[0].Name != "Platform.Input" {
		t.Fatalf("effs=%v err=%v", effs, err)
	}
	uses, err := EffectUses(root, files[1], effs)
	if err != nil || uses["Platform.Input"] != 2 {
		t.Fatalf("a と b の 2 回のはず（注釈・文字列は数えない）: %v err=%v", uses, err)
	}
	if self, _ := EffectUses(root, files[0], effs); len(self) != 0 {
		t.Errorf("自分が宣言した effect は数えない: %v", self)
	}
}

func miniManifest() *Manifest {
	return &Manifest{
		Roles: []Role{
			{Name: "base", Kind: "pure", Packages: []string{"engine"}},
			{Name: "scene", Kind: "pure", Deps: []string{"base"}, Packages: []string{"engine"}},
		},
		Sources: Sources{Src: []string{"engine/src"}},
		Rules: []Rule{
			{Where: "engine/src/", Heads: []string{"Scene"}, Role: "scene"},
			{Where: "engine/src/", Heads: []string{"Vec"}, Role: "base"},
		},
	}
}

func touch(t *testing.T, root, rel string) {
	t.Helper()
	p := filepath.Join(root, rel)
	if err := os.MkdirAll(filepath.Dir(p), 0o755); err != nil {
		t.Fatal(err)
	}
	if err := os.WriteFile(p, []byte("mod X {}\n"), 0o644); err != nil {
		t.Fatal(err)
	}
}

// 頭の語の規則が同じ役にあればその語を足し、無ければ例外表へ書く。
func TestAddFileAppendsHeadWordOrException(t *testing.T) {
	root := t.TempDir()
	touch(t, root, "engine/src/RayCast.flix")
	touch(t, root, "engine/src/core/Odd.flix")
	m := miniManifest()
	msg, err := AddFile(root, m, nil, "engine/src/RayCast.flix", "scene")
	if err != nil || !strings.Contains(msg, "頭の語に Ray を足した") {
		t.Fatalf("msg=%q err=%v", msg, err)
	}
	if got := m.Assign(File{Path: "engine/src/RayCast.flix"}).Node; got != "scene" {
		t.Errorf("RayCast -> %q", got)
	}
	msg, err = AddFile(root, m, nil, "engine/src/core/Odd.flix", "base")
	if err != nil || !strings.Contains(msg, "例外表へ") || m.Exceptions["engine/src/core/Odd.flix"] != "base" {
		t.Fatalf("msg=%q err=%v exc=%v", msg, err, m.Exceptions)
	}
	if msg, _ := AddFile(root, m, nil, "engine/src/RayCast.flix", "scene"); !strings.Contains(msg, "既に scene に当たっています") {
		t.Errorf("二重に足さない: %q", msg)
	}
	if _, err := AddFile(root, m, nil, "engine/src/core/Odd.flix", "nowhere"); err == nil {
		// Odd は既に当たっているので成功する。存在しない役は新しいファイルで確かめる。
		touch(t, root, "engine/src/Odd2.flix")
		if _, err := AddFile(root, m, nil, "engine/src/Odd2.flix", "nowhere"); err == nil {
			t.Error("役に無い名前を通した")
		}
	}
}

func TestFilterSearchKeepsOnlyTheRoleAndFixesCount(t *testing.T) {
	m := miniManifest()
	m.Sources.Test = []string{"engine/test"}
	text := "search Foo: 3 件\n" +
		"  src/engine/SceneA.flix:10  def SceneA.foo  pub\n" +
		"  src/engine/VecB.flix:20  def VecB.foo\n" +
		"  engine/src/SceneC.flix:5  def SceneC.foo\n"
	got, err := FilterSearch("", m, "scene", text, 0)
	if err != nil {
		t.Fatal(err)
	}
	if !strings.Contains(got, "search Foo: 2 件（--layer scene）") || strings.Contains(got, "VecB") || !strings.Contains(got, "SceneA.flix:10") {
		t.Errorf("got:\n%s", got)
	}
	cut, _ := FilterSearch("", m, "scene", text+"  src/engine/SceneD.flix:7  def SceneD.foo\n", 1)
	if !strings.Contains(cut, "…ほか 2 件（--all で全部）") || strings.Contains(cut, "SceneD") {
		t.Errorf("limit で切る:\n%s", cut)
	}
	if _, err := FilterSearch("", m, "nowhere", text, 0); err == nil {
		t.Error("役に無い名前を通した")
	}
}

func TestGenDocsListsRolesAndQuestions(t *testing.T) {
	m := miniManifest()
	m.Roles[0].Summary = "数学"
	m.Questions.Perf = []Question{{Ask: "遅い | 重い", Role: "scene", Note: "補足"}, {Ask: "型検査", Role: ""}}
	got, err := GenDocs(m)
	if err != nil {
		t.Fatal(err)
	}
	for _, want := range []string{"| **base** | 数学 | なし | 純粋 | engine |", "| 遅い \\| 重い | `scene` | 補足 |", "| 型検査 | （その役の `--top`） |  |"} {
		if !strings.Contains(got, want) {
			t.Errorf("%q が無い:\n%s", want, got)
		}
	}
}

func TestFreezeOnlyShrinks(t *testing.T) {
	m := miniManifest()
	m.Frozen.ReverseEdges = []FrozenEdge{{From: "a", To: "b", Refs: 3}}
	m.Frozen.UnusedPub = []string{"X.a", "X.b"}
	rep := &EdgeReport{Reverse: []EdgeRow{{From: "a", To: "b", Refs: 2}}}
	res := Freeze("", m, rep, &State{Unused: []string{"X.a"}}, false)
	if len(res.Grew) != 0 || m.Frozen.ReverseEdges[0].Refs != 2 || len(m.Frozen.UnusedPub) != 1 {
		t.Fatalf("縮める時は書く: %+v %+v", res, m.Frozen)
	}
	grow := &EdgeReport{Reverse: []EdgeRow{{From: "a", To: "b", Refs: 9}}}
	if res := Freeze("", m, grow, &State{Unused: []string{"X.a", "X.new"}}, false); len(res.Grew) != 2 {
		t.Fatalf("増える物は止める: %+v", res)
	}
	if m.Frozen.ReverseEdges[0].Refs != 2 {
		t.Errorf("止めた時は書き換えない")
	}
	if res := Freeze("", m, grow, &State{Unused: []string{"X.a", "X.new"}}, true); len(res.Grew) != 0 || m.Frozen.ReverseEdges[0].Refs != 9 {
		t.Fatalf("--init は全部書く: %+v", res)
	}
}

// 役の package の列と、見える向きの合わない manifest は止まる（組み立てはどの package も見える）。
func TestValidatePackagesRejectsInvisibleDependency(t *testing.T) {
	m := &Manifest{Roles: []Role{
		{Name: "base", Kind: "pure", Packages: []string{"engine_world"}},
		{Name: "app", Kind: "effect", Deps: []string{"base"}, Packages: []string{"render_gl"}},
		{Name: "assembly", Kind: "effect", Deps: []string{"*"}, Packages: []string{"engine_full"}},
	}}
	var got []string
	m.validatePackages(func(f string, a ...any) { got = append(got, strings.TrimSpace(f)) })
	if len(got) != 1 {
		t.Fatalf("app → base だけが見えない: %v", got)
	}
}

// 索引の古さは更新時刻でなく #file の中身のハッシュで決める（usages が spans-resolved.tsv だけ書き直しても、時刻の差で古いと言わない）。
func TestIndexStaleComparesContentHashes(t *testing.T) {
	const body = "module A {}\n"
	hash := fileHash16Text(body)
	decl := func(src, entries string) string { return "# fge-refactor-decls 1 src=" + src + " env=e\n" + entries }
	const head = "# fge-refactor-refs 1 src="
	cases := []struct {
		name     string
		decl     string
		refs     string
		src      string // a.flix の中身
		extra    string // 足した b.flix（索引に無い）
		wantWhy  string // 理由に含む語（"" なら合っている）
		touchNew bool   // ソースを索引より新しい時刻にする
	}{
		{"合っている", decl("k", "#file engine/src/a.flix "+hash+"\n"), head + "k\n", body, "", "", false},
		{"時刻だけ新しい", decl("k", "#file engine/src/a.flix "+hash+"\n"), head + "k\n", body, "", "", true},
		{"中身が替わった", decl("k", "#file engine/src/a.flix "+hash+"\n"), head + "k\n", body + "// x\n", "", "1 本", false},
		{"足したファイル", decl("k", "#file engine/src/a.flix "+hash+"\n"), head + "k\n", body, "module B {}\n", "engine/src/b.flix", false},
		{"写しの道で載る", decl("k", "#file src/engine/a.flix "+hash+"\n"), head + "k\n", body, "", "", false},
		{"decl と refs の鍵が違う", decl("k", "#file engine/src/a.flix "+hash+"\n"), head + "z\n", body, "", "別の走行", false},
		{"refs が無い", decl("k", "#file engine/src/a.flix "+hash+"\n"), "", body, "", "refs.tsv", false},
	}
	for _, c := range cases {
		t.Run(c.name, func(t *testing.T) {
			root := t.TempDir()
			write := func(rel, text string) {
				p := filepath.Join(root, filepath.FromSlash(rel))
				if err := os.MkdirAll(filepath.Dir(p), 0o755); err != nil {
					t.Fatal(err)
				}
				if err := os.WriteFile(p, []byte(text), 0o644); err != nil {
					t.Fatal(err)
				}
			}
			write("build/refactor/spans-resolved.decl.tsv", c.decl)
			if c.refs != "" {
				write("build/refactor/spans-resolved.refs.tsv", c.refs)
			}
			write("engine/src/a.flix", c.src)
			files := []File{{Path: "engine/src/a.flix", Kind: Src}}
			if c.extra != "" {
				write("engine/src/b.flix", c.extra)
				files = append(files, File{Path: "engine/src/b.flix", Kind: Src})
			}
			if c.touchNew {
				future := time.Now().Add(time.Hour)
				if err := os.Chtimes(filepath.Join(root, "engine", "src", "a.flix"), future, future); err != nil {
					t.Fatal(err)
				}
			}
			got := IndexStale(root, files)
			if (c.wantWhy == "") != (got == "") || !strings.Contains(got, c.wantWhy) {
				t.Fatalf("理由に %q を含むはず（空なら合っている）: %q", c.wantWhy, got)
			}
		})
	}
}

func fileHash16Text(s string) string {
	h := sha256.Sum256([]byte(s))
	return hex.EncodeToString(h[:8])
}
