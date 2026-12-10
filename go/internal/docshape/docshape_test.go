package docshape

import (
	"strings"
	"testing"

	"github.com/ababup1192/flix_game_engine/go/internal/lintconf"
)

func run(t *testing.T, root string, args ...string) (int, string) {
	t.Helper()
	t.Setenv("ENGINE", "") // 手元の ENGINE で engine の docs/ を拾わない
	var out, errOut strings.Builder
	code, err := Run(&out, &errOut, root, args)
	if err != nil {
		t.Fatal(err)
	}
	return code, out.String() + errOut.String()
}

const goodSchema = `{"version":1,"sections":{"speed":{"kind":"field","type":"float","label":"速さ"},
  "rows":{"kind":"list","label":"行","fields":{"name":{"type":"text","description":"名前"}}}}}`

// 外形の揃った Doc は通り、version・note の欠けをそれぞれ止める。
// Doc を渡しただけではスキーマの label は見ない (Doc の値 1 つでスキーマ全体をそろえさせない)。
func TestShapeFires(t *testing.T) {
	root := lintconf.TestRepo(t, Name, map[string]string{
		"assets/hero.unit.json":   `{"version":1,"note":"速さを上げると走る","speed":1}`,
		"assets/unit.schema.json": goodSchema,
		"assets/bad.enemy.json":   `{"note":"  ","speed":1}`,
		"assets/enemy.schema.json": `{"version":1,"sections":{"speed":{"kind":"field","type":"float"},
		  "rows":{"kind":"list","label":"行","fields":{"hp":{"type":"int"}}}}}`,
	})
	if code, msg := run(t, root, "assets/hero.unit.json"); code != 0 {
		t.Fatalf("通るはず code=%d msg=%s", code, msg)
	}
	code, msg := run(t, root, "assets/bad.enemy.json")
	if code != 1 || strings.Count(msg, "!! ") != 2 || !strings.Contains(msg, "bad.enemy.json [version]") || !strings.Contains(msg, "bad.enemy.json [note]") {
		t.Fatalf("version と note の 2 件だけのはず code=%d msg=%s", code, msg)
	}
}

// skipNames の名前（会話の語彙の標準の命令の表 vocab.std.json）は Doc として数えず、同じ形の別の名前は数える。
func TestSkipNamesAreNotDocs(t *testing.T) {
	root := lintconf.TestRepo(t, Name, map[string]string{
		"assets/talk/vocab.std.json": `{"commands":{}}`,
		"assets/talk/other.std.json": `{"commands":{}}`,
	})
	if code, msg := run(t, root, "assets/talk/vocab.std.json"); code != 0 {
		t.Fatalf("vocab.std.json は見ないはず code=%d msg=%s", code, msg)
	}
	if code, _ := run(t, root, "assets/talk/other.std.json"); code != 1 {
		t.Fatalf("other.std.json は Doc として止まるはず code=%d", code)
	}
}

// スキーマの label はスキーマのファイル自体を渡したときだけ見る。
func TestLabelOnlyWhenSchemaGiven(t *testing.T) {
	root := lintconf.TestRepo(t, Name, map[string]string{
		"assets/a.enemy.json": `{"version":1,"note":"敵"}`,
		"assets/enemy.schema.json": `{"version":1,"sections":{"speed":{"kind":"field","type":"float"},
		  "rows":{"kind":"list","label":"行","fields":{"hp":{"type":"int"}}}}}`,
	})
	if code, msg := run(t, root, "assets/a.enemy.json"); code != 0 {
		t.Fatalf("Doc だけなら通るはず code=%d msg=%s", code, msg)
	}
	code, msg := run(t, root, "assets/enemy.schema.json")
	if code != 1 || !strings.Contains(msg, "enemy.schema.json [label] rows.hp・speed") {
		t.Fatalf("code=%d msg=%s", code, msg)
	}
}

// engine が持つ種類 (fx など) は engine の docs/<種類>.schema.json で足りる。
// engine の場所はゲームなら status.FindEngineDir の決まり（ENGINE → local.mk → …）、engine のリポ自身なら根。
func TestEngineDocsSchema(t *testing.T) {
	t.Setenv("ENGINE", "")
	root := lintconf.TestRepo(t, Name, map[string]string{
		"local.mk":                   "ENGINE ?= engine\n",
		"engine/mk/game.mk":          "",
		"engine/docs/fx.schema.json": `{"type":"object"}`,
		"assets/town.fx.json":        `{"version":1,"note":"煙"}`,
		"assets/town.terrain.json":   `{"version":1,"note":"地形"}`,
	})
	code, msg := run(t, root, "assets/town.fx.json", "assets/town.terrain.json")
	if code != 1 || strings.Count(msg, "!! ") != 1 || !strings.Contains(msg, "town.terrain.json [schema]") {
		t.Fatalf("fx は engine の docs で通り terrain だけ止まるはず code=%d msg=%s", code, msg)
	}
	self := lintconf.TestRepo(t, Name, map[string]string{
		"mk/game.mk":                      "",
		"docs/fx.schema.json":             `{"type":"object"}`,
		"templates/s/assets/town.fx.json": `{"version":1,"note":"煙"}`,
	})
	if code, msg := run(t, self, "templates/s/assets/town.fx.json"); code != 0 {
		t.Fatalf("engine のリポ自身は根の docs を見るはず code=%d msg=%s", code, msg)
	}
}

// スキーマは project.json の editor.resources[] (テンプレートの穴 __W__ があっても読む) →
// 置き場から assets/ まで上った <種類>.schema.json の順で探し、無ければ止める。
// sprite・test の段・名前の段が 2 つの JSON は Doc として数えない。
func TestSchemaLookup(t *testing.T) {
	root := lintconf.TestRepo(t, Name, map[string]string{
		"templates/s/project.json":              `{"w": __W__, "editor":{"resources":[{"pattern":"assets/sample.kind.json","schema":"assets/sample.schema.json"}]}}`,
		"templates/s/assets/sample.kind.json":   `{"version":1,"//":"見本"}`,
		"templates/s/assets/sample.schema.json": goodSchema,
		"assets/music/a.chip.json":              `{"version":1,"note":"曲"}`,
		"assets/chip.schema.json":               goodSchema,
		"assets/town.map.json":                  `{"version":1,"note":"町"}`,
		"assets/hero.sprite.json":               `{}`,
		"assets/card/layout.json":               `{}`,
		"test/assets/x.ui.json":                 `{}`,
	})
	code, msg := run(t, root, "templates/s/assets/sample.kind.json", "assets/music/a.chip.json", "assets/town.map.json",
		"assets/hero.sprite.json", "assets/card/layout.json", "test/assets/x.ui.json")
	if code != 1 || strings.Count(msg, "!! ") != 1 || !strings.Contains(msg, "assets/town.map.json [schema] スキーマ map.schema.json") {
		t.Fatalf("code=%d msg=%s", code, msg)
	}
}

// ゲームの除外で黙る (鍵は "パス::規則")。
func TestLocalExempt(t *testing.T) {
	root := lintconf.TestRepo(t, Name, map[string]string{
		"assets/gen.table.json":               `{"version":1,"note":"生成物"}`,
		"bin/lint-rules/doc-shape.local.json": `{"exempt":{"assets/gen.table.json::schema":"生成物で Studio に出さない"}}`,
	})
	if code, msg := run(t, root, "assets/gen.table.json"); code != 0 {
		t.Fatalf("code=%d msg=%s", code, msg)
	}
}

// project.json の editor.live は未設定なら fail-open、書いたら events の icon/label と objects.doc の存在を検査する。
func TestProjectLiveContract(t *testing.T) {
	root := lintconf.TestRepo(t, Name, map[string]string{
		"ok_none/project.json": `{"editor":{"resources":[{"id":"game","pattern":"assets/g.json"}]}}`,
		"ok_live/project.json": `{"editor":{"resources":[{"id":"game","pattern":"assets/g.json"}],"live":{"events":{"hit":{"icon":"💥","label":"ヒット"}},"objects":{"ball":{"label":"ボール","doc":"game"}}}}}`,
		"bad/project.json":     `{"editor":{"resources":[{"id":"game","pattern":"assets/g.json"}],"live":{"events":{"hit":{"icon":"","label":"ヒット"}},"objects":{"ball":{"label":"ボール","doc":"missing"}}}}}`,
	})
	if code, msg := run(t, root, "ok_none/project.json", "ok_live/project.json"); code != 0 {
		t.Fatalf("正常な project.json は通るはず code=%d msg=%s", code, msg)
	}
	code, msg := run(t, root, "bad/project.json")
	if code != 1 || !strings.Contains(msg, "[live-event]") || !strings.Contains(msg, "[live-object]") {
		t.Fatalf("不正な editor.live は live-event / live-object で止まるはず code=%d msg=%s", code, msg)
	}
}
