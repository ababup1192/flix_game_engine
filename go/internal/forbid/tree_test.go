package forbid

import "testing"

func TestCoreTreeRules(t *testing.T) {
	rules, err := LoadRules("../../..")
	if err != nil {
		t.Fatal(err)
	}
	for _, tc := range []struct {
		path, code string
		want       int
	}{
		{"engine/src/core/New.flix", "use RedBlackTree", 1},
		{"render_gl/src/New.flix", "let cache = Map.empty();", 1},
		{"engine_web/src/New.flix", "Set.insert(x, s)", 1},
		{"engine/src/core/New.flix", "// Map.insert(x)\nHashMap.get(x)\n\"RedBlackTree\"", 0},
		{"engine/test/New.flix", "Map.empty()", 0},
		{"game/src/Main.flix", "Set.empty()", 0},
	} {
		n := 0
		for _, h := range rules.TextHits(tc.path, tc.code) {
			if h.Rule.ID == "core-red-black-tree" || h.Rule.ID == "core-tree-collections" {
				n++
			}
		}
		if n != tc.want {
			t.Errorf("%s %q: got %d want %d", tc.path, tc.code, n, tc.want)
		}
	}
}

func TestMaxMatchesCountsOccurrences(t *testing.T) {
	root := writeRepo(t, `{"rules":[{"id":"test","pattern":"Map","hint":"cache","suffixes":[".flix"],"maxMatches":{"a.flix":2}}]}`, "", nil)
	r, e := LoadRules(root)
	if e != nil {
		t.Fatal(e)
	}
	hits := r.TextHits("a.flix", "Map Map\n// Map\nMap")
	if len(hits) != 1 || hits[0].Line != 3 {
		t.Fatalf("%+v", hits)
	}
	if len(r.TextHits("a.flix", "Map Map Map")) != 1 {
		t.Fatal("same line overflow")
	}
}
