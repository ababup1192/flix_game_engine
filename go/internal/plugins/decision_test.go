package plugins

import (
	"os"
	"path/filepath"
	"strings"
	"testing"
)

func TestDecisionGates(t *testing.T) {
	g := newGame(t)
	engine := "../../.."
	ds, e := Load(engine)
	if e != nil {
		t.Fatal(e)
	}
	check := func(allowed bool) {
		t.Helper()
		if e := VerifySelection(g, engine, ""); (e == nil) != allowed {
			t.Fatalf("allowed %v, error %v", allowed, e)
		}
	}
	check(true)
	if e = StartSelection(g); e != nil {
		t.Fatal(e)
	}
	check(true)
	write(t, filepath.Join(g, "src", "New.flix"), "mod New {}")
	check(false)
	for _, force := range []bool{false, true} {
		if _, err := Add(ds, engine, g, "trade", force); err == nil {
			t.Fatal("unplanned add")
		}
	}
	if _, err := AddWithExample(ds, engine, g, "trade", true); err == nil {
		t.Fatal("example bypass")
	}
	if exists(filepath.Join(g, "src/Plugin")) {
		t.Fatal("wrote files")
	}
	id := CatalogID(ds)
	for _, args := range [][]string{{"bad", "trade=店"}, {id, "bad=店"}, {id, "trade="}, {id, "none=不要", "trade=店"}, {id, "trade=店", "trade=商品"}} {
		if _, e = Plan(g, ds, args); e == nil {
			t.Fatal(args)
		}
	}
	if _, e = Plan(g, ds, []string{id, "none=組み込み描画のみ"}); e != nil {
		t.Fatal(e)
	}
	check(true)
	write(t, filepath.Join(g, "project.json"), gameWithPlugins(`"trade"`))
	check(false)
	write(t, filepath.Join(g, "project.json"), gameJSON)
	msg, e := Plan(g, ds, []string{id, "tactical-rpg-kit=戦闘", "action-input=方向", "platformer-body=足場"})
	if e != nil || !strings.Contains(msg, "先行入力") || !strings.Contains(msg, "turn-gauge") {
		t.Fatal(msg, e)
	}
	if _, e = Add(ds, engine, g, "tactical-rpg-kit", false); e != nil {
		t.Fatal(e)
	}
	check(true)
	if e = os.Remove(filepath.Join(g, baselineFile)); e != nil {
		t.Fatal(e)
	}
	check(false)
}
func TestDecisionAPIAndAudit(t *testing.T) {
	g := newGame(t)
	engine, ds := newEngine(t)
	api, e := API(engine, ds[1], "hurt")
	if e != nil || !strings.Contains(api, "hurt(): Int32") || strings.Contains(api, "= 1") {
		t.Fatal(api, e)
	}
	if _, e = Add(ds, engine, g, "vitals", false); e != nil {
		t.Fatal(e)
	}
	path := filepath.Join(g, "build/refactor/spans-resolved.refs.tsv")
	line := "def-use\t%s\t1\t2\tPlugin.Vitals.hurt\tMain\n"
	refs := strings.Replace(line, "%s", "src/Plugin/Vitals.flix", 1) + strings.Replace(line, "%s", "test/Test.flix", 1)
	write(t, path, refs)
	if msg, e := Audit(g, engine, ds, true); e != nil || !strings.Contains(msg, "直接参照なし") {
		t.Fatal(msg, e)
	}
	write(t, path, refs+strings.Replace(line, "%s", "src/Main.flix", 1))
	if msg, e := Audit(g, engine, ds, true); e != nil || !strings.Contains(msg, "参照シンボル 1") {
		t.Fatal(msg, e)
	}
}
