package flixlintentry

import (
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
