package flixlintentry

import (
	"os"
	"path/filepath"
	"reflect"
	"testing"
)

func TestParseHead(t *testing.T) {
	cases := []struct {
		name       string
		in         []string
		home, java string
		rest       []string
		bad        bool
	}{
		{"home と java を外す", []string{"--home", "/h", "--java", "/j", "--rules", "r.flix"}, "/h", "/j", []string{"--rules", "r.flix"}, false},
		{"java だけ先でも読む", []string{"--java", "/j", "--home", "/h", "--version"}, "/h", "/j", []string{"--version"}, false},
		{"後ろの --home は食べない", []string{"--home", "/h", "--spans", "--home", "/x"}, "/h", "", []string{"--spans", "--home", "/x"}, false},
		{"home が無い", []string{"--version"}, "", "", nil, true},
		{"値が無い", []string{"--home"}, "", "", nil, true},
	}
	for _, c := range cases {
		home, java, rest, err := parseHead(c.in)
		if (err != nil) != c.bad {
			t.Fatalf("%s: err=%v", c.name, err)
		}
		if c.bad {
			continue
		}
		if home != c.home || java != c.java || !reflect.DeepEqual(rest, c.rest) {
			t.Errorf("%s: got %q %q %q", c.name, home, java, rest)
		}
	}
}

func TestLintSourcesKeepsSharedCache(t *testing.T) {
	home := t.TempDir()
	const rel = "src/Flixlint/Rel.flix"
	const old = `(A -> B \ r) \ r =
Unit \ r =`
	const want = `(A -> B \ { Read[r], Write[r] }) \ Write[r] =
Unit \ { Read[r], Write[r] } =`
	if err := os.MkdirAll(filepath.Dir(filepath.Join(home, rel)), 0755); err != nil {
		t.Fatal(err)
	}
	for name, data := range map[string]string{"flix.toml": "[package]", rel: old, "src/Flixlint.flix": "library"} {
		if err := os.WriteFile(filepath.Join(home, name), []byte(data), 0644); err != nil {
			t.Fatal(err)
		}
	}
	dir, cleanup, err := lintSources(home)
	if err != nil {
		t.Fatal(err)
	}
	defer cleanup()
	for path, expected := range map[string]string{filepath.Join(home, rel): old, filepath.Join(dir, rel): want, filepath.Join(dir, "src/Flixlint.flix"): "library"} {
		got, err := os.ReadFile(path)
		if err != nil || string(got) != expected {
			t.Fatalf("%s: %q (%v)", path, got, err)
		}
	}
}
