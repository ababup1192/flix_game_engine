package plugins

import (
	"path/filepath"
	"testing"
)

func TestSuggestions(t *testing.T) {
	root := t.TempDir()
	decls := []Decl{{Name: "a", Requires: []string{"b"}}, {Name: "b"}, {Name: "c"}, {Name: "d"}, {Name: "e"}, {Name: "f"}}
	if got, err := Suggestions(root, decls); err != nil || got != nil {
		t.Fatalf("old catalog: %v %v", got, err)
	}
	path := filepath.Join(root, "plugins", "related.json")
	write(t, path, `{"a":[{"name":"c","when":"jump"}],"c":[{"name":"a","when":"land"}]}`)
	if got, err := Suggestions(root, decls); err != nil || len(got["a"]) != 1 || got["a"][0].When != "jump" {
		t.Fatalf("optional pairing: %v %v", got, err)
	}
	for _, bad := range []string{
		`not-json`,
		`{"missing":[]}`,
		`{"a":[{"name":"a","when":"loop"}]}`,
		`{"a":[{"name":"b","when":"required"}]}`,
		`{"a":[{"name":"unknown","when":"bad"}]}`,
		`{"a":[{"name":"c","when":" "}]}`,
		`{"a":[{"name":"c","when":"x"},{"name":"c","when":"y"}]}`,
		`{"a":[{"name":"c","when":"x"},{"name":"d","when":"y"},{"name":"e","when":"z"},{"name":"f","when":"w"}]}`,
	} {
		write(t, path, bad)
		if _, err := Suggestions(root, decls); err == nil {
			t.Errorf("accepted %s", bad)
		}
	}
}
