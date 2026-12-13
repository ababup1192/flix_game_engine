package doclookup

// 何を守るか: bin/fge api <Mod> が節を丸ごと出し、他の道具（module・guide）が出力の末尾に api への案内を 1 行まとめること。

import (
	"fmt"
	"path/filepath"
	"strings"
	"testing"
)

const apiTextDraw = "## TextDraw — `engine_world/src/TextDraw.flix`\n" +
	"- 幅。\n  `pub def width(text: String): Float64`\n" +
	"- `wrapWidth` で折り返した寸法。\n  `pub def wrappedSize(text: String, wrapWidth: Float64): Vec2.Vec2`\n" +
	"\n## Other — `engine_world/src/Other.flix`\n- TextDraw.width を使う別の物。\n  `pub def other(): Int32`\n"

func apiEngine(t *testing.T, digest string) string {
	t.Helper()
	dir := t.TempDir()
	write(t, filepath.Join(dir, "docs", "api-digest", "w.md"), digest)
	return dir
}

func api(t *testing.T, dir, q string, all bool) string {
	t.Helper()
	var out strings.Builder
	API(&out, dir, q, all)
	return out.String()
}

func TestAPIModNamePrintsWholeSection(t *testing.T) {
	got := api(t, apiEngine(t, apiTextDraw), "TextDraw", false)
	if !strings.HasPrefix(got, "[api] TextDraw — engine_world/src/TextDraw.flix（pub 2 個）\n") ||
		!strings.Contains(got, "wrappedSize") || strings.Contains(got, "other()") {
		t.Fatalf("節の全宣言だけ:\n%s", got)
	}
}

func TestAPIFoldsBigSectionAndAllLiftsTheCut(t *testing.T) {
	var b strings.Builder
	b.WriteString("## Big — `a/Big.flix`\n")
	for i := 0; i < 70; i++ {
		fmt.Fprintf(&b, "- 説明。\n  `pub def f%d(): Int32`\n", i)
	}
	dir := apiEngine(t, b.String())
	folded := api(t, dir, "Big", false)
	if strings.Contains(folded, "説明") || !strings.Contains(folded, "bin/fge api Big --all") {
		t.Fatalf("宣言だけに畳んで続きを出す:\n%s", folded)
	}
	if all := api(t, dir, "Big", true); !strings.Contains(all, "f69") || !strings.Contains(all, "説明") {
		t.Fatalf("--all は全部")
	}
}

func TestAPISectionBeatsQualifiedName(t *testing.T) {
	dir := apiEngine(t, "## App — `a/App.flix`\n- 動かす。\n  `pub def RemoteDebug(): Int32`\n\n## App.RemoteDebug — `a/App/RemoteDebug.flix`\n- 子。\n  `pub def attach(): Int32`\n")
	got := api(t, dir, "App.RemoteDebug", false)
	if !strings.Contains(got, "attach") || strings.Contains(got, "動かす") {
		t.Fatalf("子の節:\n%s", got)
	}
	parent := api(t, dir, "App", false)
	if !strings.Contains(parent, "子の Mod: App.RemoteDebug") {
		t.Fatalf("親の末尾に子の行:\n%s", parent)
	}
}

func TestAPICaseInsensitiveOnlyWhenOneSection(t *testing.T) {
	dir := apiEngine(t, apiTextDraw)
	if got := api(t, dir, "textdraw", false); !strings.Contains(got, "'textdraw' を TextDraw として引いた") || !strings.Contains(got, "wrappedSize") {
		t.Fatalf("1 つに決まる:\n%s", got)
	}
	two := apiEngine(t, "## Ab — `a/Ab.flix`\n- a。\n  `pub def a(): Int32`\n\n## AB — `a/AB.flix`\n- b。\n  `pub def b(): Int32`\n")
	if got := api(t, two, "ab", false); strings.Contains(got, "として引いた") {
		t.Fatalf("2 つ以上は節にしない:\n%s", got)
	}
}

func TestAPIMissingModSuggestsNear(t *testing.T) {
	got := api(t, apiEngine(t, apiTextDraw), "TextDrawz", false)
	if !strings.Contains(got, "近い Mod: TextDraw") {
		t.Fatalf("近い Mod:\n%s", got)
	}
}

func TestAPIFooterFindsModsOnlyInTheRightOfArrow(t *testing.T) {
	mods := map[string]string{"Flex": "", "TextDraw": "", "Page": "", "UiDialog": ""}
	text := []string{
		"docs/modules/ui.md:21  折り返す → Flex（wrappedText）/ TextDraw（wrappedSize）  （実例: templates/x/src/Page.flix）",
		"docs/modules/ui.md:22  Zzz → TextDraw.width / Unknown / UiDialog",
		"docs/modules/ui.md:23  何か → bin/fge api Flex",
	}
	got := apiFooterMods(text, mods, 5, nil)
	if strings.Join(got, ",") != "Flex,TextDraw,UiDialog" {
		t.Fatalf("%v", got)
	}
	if got := apiFooterMods(text, mods, 2, nil); len(got) != 2 {
		t.Fatalf("最大 2: %v", got)
	}
	if got := apiFooterMods(text[2:], mods, 5, nil); len(got) != 0 {
		t.Fatalf("api が既にある行は見ない: %v", got)
	}
}

func TestModuleEndsWithOneAPIFooterLine(t *testing.T) {
	engine := guideEngine(t)
	var out strings.Builder
	Module(&out, engine, "", "傾ける")
	lines := strings.Split(strings.TrimRight(out.String(), "\n"), "\n")
	if len(lines) != 2 || lines[0] != "docs/modules/render.md:5  絵を傾ける → Render（turned）" || !strings.HasPrefix(lines[1], "[module] 型・引数: bin/fge api Render") {
		t.Fatalf("行の形は変えず末尾に 1 行:\n%s", out.String())
	}
	out.Reset()
	Module(&out, engine, "", "3D")
	if strings.Contains(out.String(), "bin/fge api") {
		t.Fatalf("Mod が無ければ出さない:\n%s", out.String())
	}
}

func TestGuideModuleHitGetsFooterButNotAPIGroup(t *testing.T) {
	got, _ := guide(t, guideEngine(t), "傾ける", GuideOptions{})
	if !strings.Contains(got, "[guide] 型・引数: bin/fge api Render") {
		t.Fatalf("module の当たりの後に 1 行:\n%s", got)
	}
}

func TestGuideModListPointsToAPI(t *testing.T) {
	got, _ := guide(t, guideEngine(t), "Render", GuideOptions{})
	if !strings.Contains(got, "bin/fge api Render") {
		t.Fatalf("Mod 一覧の末尾に api:\n%s", got)
	}
}

func TestAPIWordListsModsWhoseNameContainsItAboveLineHits(t *testing.T) {
	digest := "## AaaDiag — `a/AaaDiag.flix`\n- JSON の字にする。\n  `pub def toJson(d: Int32): String`\n" +
		"\n## JsonCodec — `a/JsonCodec.flix`\n- 取り出す。\n  `pub def expectInt(e: Int32): Int32`\n" +
		"\n## DocJson — `a/DocJson.flix`\n- 読む。\n  `pub def read(e: Int32): Int32`\n"
	got := api(t, apiEngine(t, digest), "Json", false)
	first, _, _ := strings.Cut(got, "\n")
	if !strings.Contains(first, "JsonCodec・DocJson") || strings.Index(got, "toJson") < len(first) {
		t.Fatalf("先頭 1 行に前方一致 → 途中一致の順で Mod を出し、その下に行の当たり:\n%s", got)
	}
}

func TestAPIShortWordDoesNotListMods(t *testing.T) {
	got := api(t, apiEngine(t, apiTextDraw), "te", false)
	if strings.Contains(got, "Mod 名に") {
		t.Fatalf("2 字以下は Mod 名の列を出さない:\n%s", got)
	}
}

func TestSceneEntryPointsKeepExactLookupAndAll(t *testing.T) {
	var b strings.Builder
	b.WriteString("## Scene3d — `a/Scene3d.flix`\n")
	for i := 0; i < 65; i++ {
		fmt.Fprintf(&b, "- 描画用。\n  `pub def helper%d(): Int32`\n", i)
	}
	legacy := apiEngine(t, b.String())
	if got := api(t, legacy, "Scene3d", false); !strings.Contains(got, "helper0") || strings.Contains(got, "placeMany") {
		t.Fatal(got)
	}
	for _, step := range firstSteps["Scene3d"] {
		fmt.Fprintf(&b, "- 基本。\n  `pub def %s(): Int32`\n", step.name)
	}
	dir := apiEngine(t, b.String())
	got := api(t, dir, "Scene3d", false)
	if !strings.Contains(got, "基本の 7 関数") || !strings.Contains(got, "placeMany(): Int32") || strings.Contains(got, "helper0") || !strings.Contains(got, "api Scene3d --all") {
		t.Fatal(got)
	}
	if !strings.Contains(api(t, dir, "Scene3d", true), "helper64") || !strings.Contains(api(t, dir, "Scene3d.helper64", false), "helper64") {
		t.Fatal("個別検索と全件表示を維持する")
	}
}

func TestPostStackParamsMigrationMatchesInstalledAPI(t *testing.T) {
	digest := "## App — `engine_world/src/App.flix`\n- `pub def withPostStack(f: w -> Stack, app: App[w]): App[w]`\n" +
		"\n## PostStack — `engine_world/src/PostStack.flix`\n- `pub def withBloom(b: Option[Bloom], s: Stack): Stack`\n"
	dir := apiEngine(t, digest)
	for old, want := range map[string]string{
		"App.withPostStackParams":           "App.withPostStack(w -> stack)",
		"PostStack.withParamsBloomStrength": "PostStack.withBloom(Some({ strength = value | bloom }), stack)",
	} {
		if got := api(t, dir, old, false); !strings.Contains(got, want) {
			t.Fatal(got)
		}
	}
	if got := api(t, dir, "PostStack.withParamsFloats", false); strings.Contains(got, "移行先") {
		t.Fatal(got)
	}
}

func TestStackGetterMigrationMatchesInstalledAPI(t *testing.T) {
	digest := "## PostStack — `engine_world/src/PostStack.flix`\n- 設定を読む。\n  `pub def fieldsOf(s: Stack): Fields`\n"
	dir := apiEngine(t, digest)
	for old, field := range map[string]string{"isFxaa": "fxaa", "bloomOf": "bloom", "timeOf": "time"} {
		if got := api(t, dir, "PostStack."+old, false); !strings.Contains(got, "PostStack.fieldsOf(stack)#"+field) {
			t.Fatal(got)
		}
	}
	if got := api(t, dir, "PostStack.unknownOf", false); strings.Contains(got, "移行先") {
		t.Fatal(got)
	}
	old := apiEngine(t, digest+"- `pub def bloomOf(s: Stack): Option[Bloom]`\n")
	if got := api(t, old, "PostStack.bloomOf", false); !strings.Contains(got, "pub def bloomOf") || strings.Contains(got, "fieldsOf") {
		t.Fatal(got)
	}
}

func TestSceneMigrationOnlyWhenReplacementIsAvailable(t *testing.T) {
	const header = "## Scene3d — `engine/src/scene3d/Scene3d.flix`\n"
	dir := apiEngine(t, header+"- `pub def materialFieldsOf(m: Material3d): MaterialFields`\n- `pub def shadowLimits(): Limits`\n")
	for name, want := range map[string]string{
		"clearcoatOf":            "Scene3d.materialFieldsOf(material)#clearcoat",
		"hasBumpField":           "Option.nonEmpty(fields#bumpField)",
		"maxShadowedPointLights": "Scene3d.shadowLimits()#pointLights",
	} {
		if got := api(t, dir, "Scene3d."+name, false); !strings.Contains(got, want) {
			t.Fatal(got)
		}
	}
	for _, name := range []string{"irradianceOf", "unknownOf"} {
		if got := api(t, dir, "Scene3d."+name, false); strings.Contains(got, "移行先") {
			t.Fatal(got)
		}
	}
}

func TestSceneBackendMigration(t *testing.T) {
	const scene = "## Scene3d — `engine/src/scene3d/Scene3d.flix`\n- `pub def instanceFieldsOf(i: Instance3d): InstanceFields`\n"
	const backend = "## Scene3d.Backend — `engine/src/scene3d/Scene3d/Backend.flix`\n- `pub def pickLights(s: Scene3dCmd): Scene3dCmd`\n- `pub def spotConeOf(s: SpotLight): Cone`\n"
	dir := apiEngine(t, scene+backend)
	for name, want := range map[string]string{
		"pickLights":      "Scene3d.Backend.pickLights",
		"spotInnerRatio":  "Scene3d.Backend.spotConeOf",
		"nameOf":          "Scene3d.instanceFieldsOf(instance)#name",
		"ditherOpacityOf": "Scene3d.instanceFieldsOf(instance)#ditherOpacity",
	} {
		if got := api(t, dir, "Scene3d."+name, false); !strings.Contains(got, want) {
			t.Fatal(got)
		}
	}
	if got := api(t, dir, "Scene3d.spotInnerRatio", false); !strings.Contains(got, "0.8") {
		t.Fatal(got)
	}
	old := apiEngine(t, scene+"- `pub def pickLights(s: Scene3dCmd): Scene3dCmd`\n"+backend)
	for _, got := range []string{api(t, old, "Scene3d.pickLights", false), api(t, dir, "Scene3d.pick", false), api(t, dir, "Other.pickLights", false)} {
		if strings.Contains(got, "移行先") {
			t.Fatal(got)
		}
	}
}

func TestSceneUpdatesFollowInstalledFields(t *testing.T) {
	const header = "## Scene3d — `engine/src/scene3d/Scene3d.flix`\n"
	const fields = "- `pub type alias Scene3dCmd = { lightUnits = LightUnits, unitsPerMeter = Float64, pointShadows = Option[PointShadowMap], psx = PsxLook }`\n"
	dir := apiEngine(t, header+fields)
	for name, want := range map[string]string{
		"withLightUnits":    "{ lightUnits = units | scene }",
		"withUnitsPerMeter": "{ unitsPerMeter = scale | scene }",
		"withPointShadows":  "{ pointShadows = Some(shadowMap) | scene }",
		"withPsx":           "{ psx = look | scene }",
	} {
		if got := api(t, dir, "Scene3d."+name, false); !strings.Contains(got, want) {
			t.Fatal(got)
		}
	}
	old := apiEngine(t, header+fields+"- `pub def withPsx(look: PsxLook, scene: Scene3dCmd): Scene3dCmd`\n")
	missing := apiEngine(t, header+"- `pub type alias Scene3dCmd = { time = Float64 }`\n")
	for _, sdk := range []string{old, missing} {
		if got := api(t, sdk, "Scene3d.withPsx", false); strings.Contains(got, "移行先") {
			t.Fatal(got)
		}
	}
}

func TestRenderingAPIsRequireFullNameOrAll(t *testing.T) {
	dir := guideEngine(t)
	write(t, filepath.Join(dir, "docs", "api-digest", "engine.md"),
		"# API\n\n## MultiMesh3d — `engine/src/MultiMesh3d.flix`\n"+
			"- 群れを描く。\n  `pub def build(): Group`\n"+
			"- 群れを展開する。\n  `pub def toInstances(): List[Int32]`\n"+
			"- `pub def headOf(): Int32`\n"+
			"- `pub def animated(): Group`\n\n"+
			"## Scene3d.StaticBatch — `engine/src/Scene3d/StaticBatch.flix`\n"+
			"- 群れをまとめる。\n  `pub def combineWith(): Int32`\n\n"+
			"## Other — `engine/src/Other.flix`\n- `pub def headOf(): Bool`\n")
	for _, q := range []string{"MultiMesh3d", "Scene3d.StaticBatch", "群れ", "headOf", "combineWith"} {
		got := api(t, dir, q, false)
		for _, hidden := range []string{"pub def toInstances", "群れを展開", "pub def headOf(): Int32", "pub def combineWith", "群れをまとめる"} {
			if strings.Contains(got, hidden) {
				t.Errorf("api %s に %s が残った: %s", q, hidden, got)
			}
		}
	}
	if got := api(t, dir, "headOf", false); !strings.Contains(got, "headOf(): Bool") {
		t.Errorf("別モジュールの同名関数を保持: %s", got)
	}
	if got := api(t, dir, "Scene3d.StaticBatch.combine", false); !strings.Contains(got, "combineWith(mode, items)") || !strings.Contains(got, "sharedShapes = false") {
		t.Errorf("廃止した関数から移行先を案内: %s", got)
	}
	for _, q := range []string{"MultiMesh3d", "群れ", "Scene3d.StaticBatch"} {
		got, _ := guide(t, dir, q, GuideOptions{Kinds: []Kind{KindAPI}})
		if strings.Contains(got, "toInstances") || strings.Contains(got, "combineWith") || strings.Contains(got, "headOf") {
			t.Errorf("guide %s に描画用関数が残った: %s", q, got)
		}
		if q != "Scene3d.StaticBatch" && !strings.Contains(got, "build") {
			t.Errorf("guide %s に通常の候補がない: %s", q, got)
		}
	}
	for _, check := range []struct {
		q, want string
		all     bool
	}{
		{"MultiMesh3d", "animated", false},
		{"MultiMesh3d", "toInstances", true},
		{"MultiMesh3d.toInstances", "toInstances", false},
		{"Scene3d.StaticBatch.combineWith", "combineWith", false},
		{"Scene3d.StaticBatch", "combineWith", true},
	} {
		a := api(t, dir, check.q, check.all)
		g, _ := guide(t, dir, check.q, GuideOptions{All: check.all})
		if !strings.Contains(a, check.want+"(") || !strings.Contains(g, check.want+"(") {
			t.Errorf("%s all=%v で %s を引けない: api=%s guide=%s", check.q, check.all, check.want, a, g)
		}
	}
}
