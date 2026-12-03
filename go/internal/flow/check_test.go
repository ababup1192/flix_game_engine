package flow

import "testing"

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
