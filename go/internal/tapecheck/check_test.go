package tapecheck

import (
	"bytes"
	"os/exec"
	"strings"
	"testing"
)

// engine の root（このパッケージは go/internal/tapecheck）。
const engineRoot = "../../.."

func TestDryBuildsEveryFixtureAndEveryRowPage(t *testing.T) {
	// --dry は Chrome を起こさず、全 fixture を組み、表の全行の頁を http で取って TAPE を含むのを見る。
	if testing.Short() {
		t.Skip("-short では ffmpeg の動画を作らない")
	}
	if _, err := exec.LookPath("ffmpeg"); err != nil {
		t.Skip("ffmpeg が無い")
	}
	var out, errOut bytes.Buffer
	if code := Run(engineRoot, []string{"--dry"}, &out, &errOut); code != 0 {
		t.Fatalf("exit %d\n%s%s", code, out.String(), errOut.String())
	}
	if !strings.Contains(out.String(), "dry: ") {
		t.Fatalf("dry の締めの行が無い:\n%s", out.String())
	}
}

func TestTablesAreValid(t *testing.T) {
	if err := validate(Cases, UISuites); err != nil {
		t.Fatal(err)
	}
}

func TestValidateRejectsBadRows(t *testing.T) {
	ok := Case{Name: "a", Fixture: fixFork, URL: "/light/", View: phone, Expect: Expect{Expr: "1", Op: "eq"}}
	mut := func(f func(c *Case)) []Case {
		c := ok
		f(&c)
		return []Case{c}
	}
	for name, cs := range map[string][]Case{
		"同じ名前":              {ok, ok},
		"未知の fixture":       mut(func(c *Case) { c.Fixture = "nope" }),
		"sample に Page が要る": mut(func(c *Case) { c.Fixture = fixSample }),
		"fork に Page は無い":   mut(func(c *Case) { c.Page = pageTape }),
		"未知の Op":            mut(func(c *Case) { c.Expect.Op = "ne" }),
		"Expr が空":           mut(func(c *Case) { c.Expect.Expr = "" }),
		"URL が / で始まらない":    mut(func(c *Case) { c.URL = "light/" }),
		"Step が空":           mut(func(c *Case) { c.Steps = []Step{{}} }),
		"Step が 2 つ":        mut(func(c *Case) { c.Steps = []Step{{Eval: "1", Wait: "2"}} }),
		"view が 0":          mut(func(c *Case) { c.View = view{} }),
	} {
		if err := validate(cs, nil); err == nil {
			t.Errorf("%s を通した", name)
		}
	}
	if err := validate([]Case{ok}, nil); err != nil {
		t.Errorf("正しい行を落とした: %v", err)
	}
}

func TestValidateRejectsDuplicateUICaseInASuite(t *testing.T) {
	c := uiCase{name: "x", v: phone, check: "true"}
	if err := validate(nil, []uiSuite{{Name: "s", Fixture: fixFork, Cases: []uiCase{c, c}}}); err == nil {
		t.Fatal("suite の中の同じ名前を通した")
	}
	// 別の suite なら同じ名前でよい（scrollEnd は tape と other に同じ表を流す）。
	if err := validate(nil, []uiSuite{{Name: "s", Fixture: fixFork, Cases: []uiCase{c}}, {Name: "t", Fixture: fixFork, Cases: []uiCase{c}}}); err != nil {
		t.Fatal(err)
	}
}

func TestFreshStateFollowsTheViewForm(t *testing.T) {
	for _, c := range []struct {
		v    view
		form string
		mous string
	}{{phone, "phone", "true"}, {desktop, "three", "true"}, {tablet, "portrait", "false"}, {smallWin, "two", "true"}} {
		got := freshState(c.v)
		if !strings.Contains(got, `form === "`+c.form+`"`) || !strings.Contains(got, "mouse === "+c.mous) {
			t.Errorf("%v: %s", c.v, got)
		}
	}
}

func TestParseBuiltFixture(t *testing.T) {
	if b, ok := parseBuilt("built:other:6.2:960x540"); !ok || b.tape != "other" || b.secs != 6.2 || b.size != "960x540" {
		t.Fatalf("%+v %v", b, ok)
	}
	for _, bad := range []string{"built:x:6.2:960x540", "built:other:0:960x540", "built:other:6.2:960", "built:other:6.2"} {
		if validFixture(bad) {
			t.Errorf("%q を通した", bad)
		}
	}
}

func TestCompare(t *testing.T) {
	for _, c := range []struct {
		got any
		e   Expect
		ok  bool
	}{
		{float64(0), Expect{Op: "eq", Want: 0}, true},
		{"a", Expect{Op: "eq", Want: "b"}, false},
		{"abc", Expect{Op: "has", Want: "b"}, true},
		{"abc", Expect{Op: "suffix", Want: "bc"}, true},
		{"abc", Expect{Op: "suffix", Want: "ab"}, false},
		{3.2, Expect{Op: "between", Want: []any{3.15, 3.25}}, true},
		{3.3, Expect{Op: "between", Want: []any{3.15, 3.25}}, false},
	} {
		if err := compare(c.got, c.e); (err == nil) != c.ok {
			t.Errorf("%v %+v: %v", c.got, c.e, err)
		}
	}
}
