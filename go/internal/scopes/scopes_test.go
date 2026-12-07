package scopes

import (
	"os"
	"path/filepath"
	"strings"
	"testing"

	"github.com/ababup1192/flix_game_engine/go/internal/layers"
)

func fixture() *Manifest {
	return &Manifest{
		Scopes:      []string{"core", "3d", "2d-pixel", "web", "tools"},
		TopicScopes: map[string][]string{"3d": {"3d"}, "3d-perf": {"3d"}, "web-publish": {"web"}, "2d-smooth": {}, "novel": {}},
		Origins:     []OriginRule{{Where: "engine/", Origin: "engine"}, {Where: "engine_world/", Origin: "engine"}, {Where: "plugins/talk/", Origin: "plugin:talk"}},
		Rules: []Rule{
			{Where: "engine/src/scene3d/", Scope: "3d"},
			{Where: "engine_world/src/", Heads: []string{"Px"}, Scope: "2d-pixel"},
		},
		Exceptions: map[string]string{"Hit": "core", "Water3d": "3d", "Render.scene3d": "3d"},
	}
}

func entries() []Entry {
	return []Entry{
		{Mod: "Scene3d", Path: "engine/src/scene3d/Scene3d.flix", Pubs: []string{"make"}},
		{Mod: "Hit", Path: "engine/src/scene3d/Hit.flix", Pubs: []string{"at"}},
		{Mod: "Rect", Path: "engine/src/render2d/Rect.flix", Pubs: []string{"make"}},
		{Mod: "PxSprite", Path: "engine_world/src/PxSprite.flix", Pubs: []string{"draw"}},
		{Mod: "PxSpriteDoc", Path: "engine_world/src/PxSpriteDoc.flix"},
		{Mod: "Water3d", Path: "engine_world/src/Water3d.flix"},
		{Mod: "Render", Path: "engine_world/src/Render.flix", Pubs: []string{"scene3d", "at"}},
	}
}

func TestAssign_RuleExceptionDefault(t *testing.T) {
	m := fixture()
	tests := []struct {
		mod, scope, why string
	}{
		{"Scene3d", "3d", "規則 0"},
		{"Hit", "core", "例外"},
		{"Rect", "core", "既定"},
		{"PxSprite", "2d-pixel", "規則 1"},
		{"Water3d", "3d", "例外"},
	}
	for _, e := range entries() {
		for _, tc := range tests {
			if e.Mod != tc.mod {
				continue
			}
			got := m.Assign(e)
			if got.Scope != tc.scope || got.Why != tc.why || got.Origin != "engine" {
				t.Errorf("%s: %+v, want scope %s why %s origin engine", tc.mod, got, tc.scope, tc.why)
			}
		}
	}
}

func TestAssignDecl_DeclarationExceptionBeatsMod(t *testing.T) {
	m := fixture()
	var render Entry
	for _, e := range entries() {
		if e.Mod == "Render" {
			render = e
		}
	}
	if got := m.AssignDecl(render, "scene3d").Scope; got != "3d" {
		t.Errorf("Render.scene3d = %s, want 3d", got)
	}
	if got := m.AssignDecl(render, "at").Scope; got != "core" {
		t.Errorf("Render.at = %s, want core", got)
	}
}

func TestTable_OfFindsDeclarationThenMod(t *testing.T) {
	tb := fixture().BuildTable(entries())
	if a, ok := tb.Of("Render", "scene3d"); !ok || a.Scope != "3d" {
		t.Errorf("Render.scene3d = %+v %v", a, ok)
	}
	if a, ok := tb.Of("Render", "at"); !ok || a.Scope != "core" {
		t.Errorf("Render.at = %+v %v", a, ok)
	}
	if _, ok := tb.Of("Nothing", ""); ok {
		t.Error("digest に無い Mod は ok=false")
	}
}

func TestOpen_TopicMapping(t *testing.T) {
	m := fixture()
	tests := []struct {
		name   string
		topics Topics
		want   []string
		all    bool
	}{
		{"3d-perf だけで 3d が開く", Topics{Topics: []string{"3d-perf"}}, []string{"core", "3d"}, false},
		{"web-publish だけで web が開く", Topics{Topics: []string{"web-publish"}}, []string{"core", "web"}, false},
		{"2d-smooth と novel は何も開かない", Topics{Topics: []string{"2d-smooth", "novel"}}, []string{"core"}, false},
		{"知らない名前は何も開かない", Topics{Topics: []string{"zzz"}}, []string{"core"}, false},
		{"all は絞らない", Topics{All: true}, nil, true},
	}
	for _, tc := range tests {
		open, restrict, err := m.Open(tc.topics, nil)
		if err != nil {
			t.Fatalf("%s: %v", tc.name, err)
		}
		if restrict == tc.all {
			t.Errorf("%s: restrict = %v", tc.name, restrict)
		}
		for _, s := range tc.want {
			if !open[s] {
				t.Errorf("%s: %s が開いていない（%v）", tc.name, s, open)
			}
		}
		if len(open) != len(tc.want) {
			t.Errorf("%s: 開いた scope %v, want %v", tc.name, open, tc.want)
		}
	}
}

// 常に開く core を uses に書いた例では何も確かめられないので、3d を uses する架空のプラグインで書く。
func TestOpen_PluginUsesOpensScopeThroughRequires(t *testing.T) {
	m := fixture()
	m.Plugins = []PluginDecl{
		{Name: "talk", Uses: []string{"core"}},
		{Name: "novel", Requires: []string{"talk"}, Uses: []string{"3d"}},
		{Name: "rpg", Requires: []string{"talk"}},
	}
	open, _, err := m.Open(Topics{Topics: []string{"2d-smooth"}}, []string{"novel"})
	if err != nil || !open["3d"] {
		t.Fatalf("novel を入れたら 3d が開く: %v %v", open, err)
	}
	open, _, _ = m.Open(Topics{Topics: []string{"2d-smooth"}}, []string{"rpg"})
	if open["3d"] {
		t.Error("rpg は 3d を uses していない")
	}
	if _, _, err := m.Open(Topics{Topics: []string{"2d-smooth"}}, []string{"ghost"}); err == nil {
		t.Error("宣言の無いプラグインはエラー")
	}
}

func TestIsOpen_PluginOriginIsNeverNarrowed(t *testing.T) {
	open := map[string]bool{"core": true}
	if IsOpen(open, true, Assignment{Origin: Engine, Scope: "3d"}) {
		t.Error("engine の 3d は範囲外")
	}
	if !IsOpen(open, true, Assignment{Origin: "plugin:talk", Scope: "3d"}) {
		t.Error("プラグインの当たりは絞らない")
	}
	if !IsOpen(nil, false, Assignment{Origin: Engine, Scope: "3d"}) {
		t.Error("restrict=false は何も絞らない")
	}
}

func TestCheckPlugins(t *testing.T) {
	tests := []struct {
		name  string
		decls []PluginDecl
		want  string
	}{
		{"循環", []PluginDecl{{Name: "a", Requires: []string{"b"}}, {Name: "b", Requires: []string{"a"}}}, "循環"},
		{"自己参照", []PluginDecl{{Name: "a", Requires: []string{"a"}}}, "循環"},
		{"知らない scope", []PluginDecl{{Name: "a", Uses: []string{"zzz"}}}, "知らない scope"},
		{"宣言の無い requires", []PluginDecl{{Name: "a", Requires: []string{"ghost"}}}, "宣言の無い"},
		{"重複", []PluginDecl{{Name: "a"}, {Name: "a"}}, "2 回"},
	}
	for _, tc := range tests {
		m := fixture()
		m.Plugins = tc.decls
		got := strings.Join(m.CheckPlugins(), "\n")
		if !strings.Contains(got, tc.want) {
			t.Errorf("%s: %q に %q が無い", tc.name, got, tc.want)
		}
	}
	m := fixture()
	m.Plugins = []PluginDecl{{Name: "talk"}, {Name: "novel", Requires: []string{"talk"}, Uses: []string{"3d"}}}
	if p := m.CheckPlugins(); len(p) != 0 {
		t.Errorf("正しい宣言が止まった: %v", p)
	}
}

func coverText(m *Manifest, e []Entry) string { return strings.Join(m.Cover(e), "\n") }

func TestCover_OKFixture(t *testing.T) {
	if got := coverText(fixture(), entries()); got != "" {
		t.Errorf("fixture が止まった: %s", got)
	}
}

func TestCover_Problems(t *testing.T) {
	tests := []struct {
		name   string
		mutate func(*Manifest, *[]Entry)
		want   string
	}{
		{"origin が決まらない", func(_ *Manifest, e *[]Entry) { *e = append(*e, Entry{Mod: "X", Path: "other/X.flix"}) }, "origin が決まりません"},
		{"知らない scope の規則", func(m *Manifest, _ *[]Entry) { m.Rules[0].Scope = "zzz" }, "規則 0 の scope"},
		{"効かない規則", func(m *Manifest, _ *[]Entry) {
			m.Rules = append(m.Rules, Rule{Where: "engine/src/nothing/", Scope: "3d"})
		}, "効いていません"},
		{"消せる例外", func(m *Manifest, _ *[]Entry) { m.Exceptions["Rect"] = "core" }, "消せます"},
		{"digest に無い例外の Mod", func(m *Manifest, _ *[]Entry) { m.Exceptions["Ghost"] = "3d" }, "digest にありません"},
		{"pub に無い宣言の例外", func(m *Manifest, _ *[]Entry) { m.Exceptions["Render.nope"] = "3d" }, "pub にありません"},
		{"digest に無い legacy", func(m *Manifest, _ *[]Entry) { m.Legacy = map[string]string{"Ghost": "x"} }, "legacy Ghost"},
		{"pub に無い legacy の宣言", func(m *Manifest, _ *[]Entry) { m.Legacy = map[string]string{"Render.nope": "x"} }, "legacy Render.nope"},
		{"知らない scope の topicScopes", func(m *Manifest, _ *[]Entry) { m.TopicScopes["3d"] = []string{"zzz"} }, "topicScopes"},
		{"plannedOrigin の Mod が無い", func(m *Manifest, _ *[]Entry) {
			m.PlannedOrigin = map[string]Planned{"talk": {Mods: []string{"Ghost"}}}
		}, "plannedOrigin talk"},
	}
	for _, tc := range tests {
		m, e := fixture(), entries()
		tc.mutate(m, &e)
		if got := coverText(m, e); !strings.Contains(got, tc.want) {
			t.Errorf("%s: %q に %q が無い", tc.name, got, tc.want)
		}
	}
}

func planIndex(refs ...layers.Ref) *layers.Index {
	ix := &layers.Index{DeclFile: map[string]string{
		"Yarn.escape":       "engine_world/src/Yarn.flix",
		"YarnRunner.run":    "engine_world/src/YarnRunner.flix",
		"Flow.vocabJson":    "engine_world/src/Flow.flix",
		"Timeline.build":    "engine_world/src/Timeline.flix",
		"YarnStorage.write": "engine_world/src/YarnStorage.flix",
	}}
	ix.Refs = refs
	return ix
}

func plannedManifest(frozen int) *Manifest {
	m := fixture()
	m.PlannedOrigin = map[string]Planned{"talk": {Mods: []string{"Yarn", "YarnRunner", "YarnStorage"}, FrozenRefs: frozen}}
	return m
}

func TestCheckPlanned_FrozenCount(t *testing.T) {
	flowToYarn := layers.Ref{File: "engine_world/src/Flow.flix", Sym: "Yarn.escape"}
	tests := []struct {
		name   string
		frozen int
		refs   []layers.Ref
		want   string
	}{
		{"凍結どおり（呼び出し 1 つの 2 行は 1 件）", 1, []layers.Ref{flowToYarn, flowToYarn}, ""},
		{"増えたら止める", 1, []layers.Ref{flowToYarn, {File: "engine_world/src/Timeline.flix", Sym: "YarnRunner.run"}}, "増えました"},
		{"減ったら凍結を下げさせる", 2, []layers.Ref{flowToYarn}, "下げる"},
		{"束の中どうしの参照は数えない", 0, []layers.Ref{{File: "engine_world/src/YarnRunner.flix", Sym: "YarnStorage.write"}}, ""},
		{"test からの参照は数えない", 0, []layers.Ref{{File: "engine_world/test/TestYarn.flix", Sym: "Yarn.escape"}}, ""},
		{"束でない Mod への参照は数えない", 0, []layers.Ref{{File: "engine_world/src/Flow.flix", Sym: "Timeline.build"}}, ""},
	}
	for _, tc := range tests {
		got := strings.Join(plannedManifest(tc.frozen).CheckPlanned(planIndex(tc.refs...)), "\n")
		if tc.want == "" && got != "" || !strings.Contains(got, tc.want) {
			t.Errorf("%s: %q, want %q", tc.name, got, tc.want)
		}
	}
}

func TestReadDigest(t *testing.T) {
	dir := t.TempDir()
	if err := os.MkdirAll(filepath.Join(dir, "docs", "api-digest"), 0o755); err != nil {
		t.Fatal(err)
	}
	md := "# x\n\n## Hit — `engine/src/scene3d/Hit.flix`\n- 1 点。\n  `pub def at(x: Int32): Int32`\n  `pub enum Kind { case A }`\n- 内部\n  `def hidden(): Int32`\n\n## Rect — `engine/src/render2d/Rect.flix`\n  `pub type alias Rect = { w = Int32 }`\n"
	if err := os.WriteFile(filepath.Join(dir, "docs", "api-digest", "engine.md"), []byte(md), 0o644); err != nil {
		t.Fatal(err)
	}
	got, err := ReadDigest(dir)
	if err != nil || len(got) != 2 {
		t.Fatalf("%v %v", got, err)
	}
	if got[0].Mod != "Hit" || got[0].Path != "engine/src/scene3d/Hit.flix" || strings.Join(got[0].Pubs, ",") != "at,Kind" {
		t.Errorf("Hit = %+v", got[0])
	}
	if strings.Join(got[1].Pubs, ",") != "Rect" {
		t.Errorf("Rect = %+v", got[1])
	}
}

// 実物の表が実物の digest を覆っていること（S1 で表を確定するまでの下書きの門）。
func TestRealManifestCoversDigest(t *testing.T) {
	root := filepath.Join("..", "..", "..")
	m, err := LoadEngine(root)
	if err != nil {
		t.Skipf("scopes.json が無い: %v", err)
	}
	e, err := ReadDigest(root)
	if err != nil {
		t.Skipf("digest が無い: %v", err)
	}
	if p := m.Cover(e); len(p) != 0 {
		t.Errorf("scopes.json が digest を覆っていない:\n%s", strings.Join(p, "\n"))
	}
}
