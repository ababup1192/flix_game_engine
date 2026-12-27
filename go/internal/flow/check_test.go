package flow

import (
	"fmt"
	"os"
	"testing"
)

func TestMouseButtonSetAcceptsKnownNames(t *testing.T) {
	if why := mouseButtonSet("left,right,middle"); why != "" {
		t.Fatalf("left,right,middle should pass: %s", why)
	}
}

func TestMouseButtonSetAcceptsNone(t *testing.T) {
	if why := mouseButtonSet("-"); why != "" {
		t.Fatalf("- should pass: %s", why)
	}
}

func TestSaveLoadPassesWhenTheGameDeclaresRoundTrip(t *testing.T) {
	c := &checker{vocab: Vocab{SaveLoad: true}}
	if _, why := c.line(0, []string{"saveload"}); why != "" {
		t.Fatalf("saveload should pass: %s", why)
	}
}

func TestSaveLoadIsRejectedWithoutRoundTrip(t *testing.T) {
	c := &checker{vocab: Vocab{}}
	if _, why := c.line(0, []string{"saveload"}); why == "" {
		t.Fatal("saveload without saveRoundTrip in the flow table should be rejected")
	}
}

func TestMouseButtonSetRejectsUnknownName(t *testing.T) {
	if why := mouseButtonSet("right,back"); why == "" {
		t.Fatal("back should be rejected")
	}
}

func walkerVocab() Vocab {
	return Vocab{Walker: true, Places: []string{"door", "stairs_top"}, Roles: []string{"forward", "turnRight"}}
}

func TestWalkPassesForAKnownPlace(t *testing.T) {
	c := &checker{vocab: walkerVocab()}
	if _, why := c.line(0, []string{"walk", "door", "max", "20"}); why != "" {
		t.Fatalf("walk door max 20 should pass: %s", why)
	}
}

func TestWalkSuggestsAKnownPlace(t *testing.T) {
	c := &checker{vocab: walkerVocab()}
	_, why := c.line(0, []string{"face", "dor"})
	if why != "場所 'dor' は無い（もしかして: door）" {
		t.Fatalf("got %q", why)
	}
}

func TestWalkIsRejectedWithoutWalker(t *testing.T) {
	c := &checker{vocab: Vocab{}}
	if _, why := c.line(0, []string{"walk", "door"}); why == "" {
		t.Fatal("walk without a walker in the flow table should be rejected")
	}
}

func TestNearComparesWithPlaceNames(t *testing.T) {
	c := &checker{vocab: walkerVocab()}
	if why := c.expr("near=stairs_top"); why != "" {
		t.Fatalf("near=stairs_top should pass: %s", why)
	}
	if why := c.expr("near=-"); why != "" {
		t.Fatalf("near=- should pass: %s", why)
	}
	if why := c.expr("near=stairs"); why == "" {
		t.Fatal("near=stairs is not a place and should be rejected")
	}
}

func TestTimedHoldsInARowLeaveANote(t *testing.T) {
	c := &checker{vocab: walkerVocab()}
	c.lines("a.flow", "hold forward 4.2\nhold turnRight 1.125\nhold forward 1.5\nhold forward 1\n", 0)
	if len(c.notes) != 1 || c.notes[0].Number != 3 {
		t.Fatalf("one note at line 3 expected, got %v", c.notes)
	}
}

func markWhy(name string) string {
	c := &checker{vocab: Vocab{}}
	_, why := c.line(0, []string{"mark", name})
	return why
}

func TestMarkAcceptsInWithSpeed(t *testing.T) {
	if why := markWhy("in_wait@4"); why != "" {
		t.Fatalf("in_wait@4 should pass: %s", why)
	}
}

func TestMarkRejectsSpeedNotANumber(t *testing.T) {
	if why := markWhy("in_wait@x"); why == "" {
		t.Fatal("@x should be rejected")
	}
}

func TestMarkRejectsSpeedOne(t *testing.T) {
	if why := markWhy("in_wait@1"); why == "" {
		t.Fatal("@1 should be rejected")
	}
}

func TestMarkRejectsBareAt(t *testing.T) {
	if why := markWhy("in_wait@"); why == "" {
		t.Fatal("a bare @ should be rejected")
	}
}

func TestMarkRejectsSpeedOnOut(t *testing.T) {
	if why := markWhy("out_wait@4"); why == "" {
		t.Fatal("out_ with @ should be rejected")
	}
}

func lonelyOf(t *testing.T, flow string) []Problem {
	t.Helper()
	path := t.TempDir() + "/a.flow"
	if err := os.WriteFile(path, []byte(flow), 0o644); err != nil {
		t.Fatal(err)
	}
	problems, _, _ := CheckFile(Vocab{}, path)
	return problems
}

func TestOnlyInMarkIsLonely(t *testing.T) {
	if got := lonelyOf(t, "wait 1\nmark in_a\nwait 1\n"); len(got) != 1 {
		t.Fatalf("want 1 problem, got %v", got)
	}
}

func TestOnlyOutMarkIsLonely(t *testing.T) {
	if got := lonelyOf(t, "wait 1\nmark out_a\n"); len(got) != 1 {
		t.Fatalf("want 1 problem, got %v", got)
	}
}

func TestInWithSpeedPairsWithOut(t *testing.T) {
	if got := lonelyOf(t, "mark in_a@4\nwait 1\nmark out_a\n"); len(got) != 0 {
		t.Fatalf("want none, got %v", got)
	}
}

func TestSceneNameMarksAreNotPairs(t *testing.T) {
	if got := lonelyOf(t, "mark title\nwait 1\n"); len(got) != 0 {
		t.Fatalf("want none, got %v", got)
	}
}

// drag の端はキーを指せず、点・ui:名前・表の点だけを通す。
func TestDragEndsArePoints(t *testing.T) {
	c := &checker{vocab: Vocab{Points: []string{"home"}, Keys: []string{"Z"}}}
	got := []bool{c.pointTarget("ui:slot") == "", c.pointTarget("home") == "", c.pointTarget("1,2") == "", c.pointTarget("Z") == ""}
	if fmt.Sprint(got) != "[true true true false]" {
		t.Fatalf("got %v", got)
	}
}

// 表の点の名前は、役・キー・ui: の形・区切りの字とぶつかると止める。
func TestPointNamesThatCannotBePointedAt(t *testing.T) {
	v := Vocab{Roles: []string{"confirm"}, Keys: []string{"Z"}, Points: []string{"home", "confirm", "z", "ui:slot", "a,b", "a b"}}
	got := []string{}
	for _, point := range v.Points {
		if pointNameProblem(v, point) != "" {
			got = append(got, point)
		}
	}
	if fmt.Sprintf("%q", got) != `["confirm" "z" "ui:slot" "a,b" "a b"]` {
		t.Fatalf("got %q", got)
	}
}

// drag の over と speed は一緒に書けない。
func TestDragTakesOverOrSpeed(t *testing.T) {
	c := &checker{vocab: Vocab{}}
	_, why := c.line(0, []string{"drag", "1,1", "to", "2,2", "over", "1", "speed", "2"})
	if why != "over と speed はどちらか一方" {
		t.Fatalf("got %q", why)
	}
}
