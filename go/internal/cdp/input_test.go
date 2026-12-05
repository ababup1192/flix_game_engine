package cdp

import (
	"flag"
	"os"
	"strings"
	"testing"

	"github.com/ababup1192/flix_game_engine/go/internal/cdp/cdptest"
)

var updateGolden = flag.Bool("update", false, "testdata/page_calls.golden を書き直す")

func TestPressKeyRejectsUnknownName(t *testing.T) {
	if _, err := keyFor("F13", 0); err == nil {
		t.Fatal("知らないキーを通した")
	}
}

type pageCase struct {
	name string
	opt  PageOptions
	do   func(t *testing.T, p *Page)
}

func mustDo(t *testing.T, err error) {
	t.Helper()
	if err != nil {
		t.Fatal(err)
	}
}

var pageCases = []pageCase{
	{name: "plain", opt: PageOptions{}},
	{name: "mobileAlone", opt: PageOptions{Width: 820, Height: 1180, Mobile: true}},
	{name: "touchOption", opt: PageOptions{Width: 820, Height: 1180, Mobile: true, Touch: true}},
	{name: "setTouchFalse", opt: PageOptions{Width: 820, Height: 1180, Touch: true}, do: func(t *testing.T, p *Page) {
		mustDo(t, p.SetTouch(false))
	}},
	{name: "setViewport", opt: PageOptions{Width: 375, Height: 667}, do: func(t *testing.T, p *Page) {
		mustDo(t, p.SetViewport(1440, 900, false))
	}},
	{name: "pressKeyMeta", do: func(t *testing.T, p *Page) { mustDo(t, p.PressKey("s", ModMeta)) }},
	{name: "pressKeyShift", do: func(t *testing.T, p *Page) { mustDo(t, p.PressKey("ArrowLeft", ModShift)) }},
	{name: "pressKeyNoText", do: func(t *testing.T, p *Page) { mustDo(t, p.PressKey("Escape", 0)) }},
	{name: "initScriptOption", opt: PageOptions{InitScript: `window.__init = "option"`}},
	{name: "addInitScript", do: func(t *testing.T, p *Page) { mustDo(t, p.AddInitScript(`window.__init = "added"`)) }},
	{name: "cpuThrottle", opt: PageOptions{CPUThrottle: 4}},
	{name: "cpuThrottleOneIsIgnored", opt: PageOptions{CPUThrottle: 1}},
	{name: "moveMouse", opt: PageOptions{Width: 400, Height: 300}, do: func(t *testing.T, p *Page) { mustDo(t, p.MoveMouse(120, 130)) }},
	{name: "touchTwoPoints", opt: PageOptions{Width: 400, Height: 300, Mobile: true, Touch: true}, do: func(t *testing.T, p *Page) {
		mustDo(t, p.Touch("touchStart", [2]float64{100, 100}, [2]float64{200, 100}))
		mustDo(t, p.Touch("touchEnd"))
	}},
}

// 送る命令の並びだけを golden で固定する。Chrome がそれをどう解釈するか（pointer: coarse など）は見ない。
func TestPageOptionsSendTheseCalls(t *testing.T) {
	var got strings.Builder
	for _, c := range pageCases {
		srv := cdptest.NewServer(t, cdptest.Script{})
		cdptest.UseFakeChrome(t, srv, cdptest.ModeNormal)
		p, err := OpenPage(c.opt)
		if err != nil {
			t.Fatalf("%s: %v", c.name, err)
		}
		if c.do != nil {
			c.do(t, p)
		}
		p.Close()
		got.WriteString("## " + c.name + "\n")
		for _, call := range srv.Calls() {
			if strings.HasPrefix(call.Method, "Browser.") {
				continue
			}
			got.WriteString(call.Method + " " + string(call.Params) + "\n")
		}
	}
	const path = "testdata/page_calls.golden"
	if *updateGolden {
		mustDo(t, os.WriteFile(path, []byte(got.String()), 0o644))
	}
	want, err := os.ReadFile(path)
	mustDo(t, err)
	if got.String() != string(want) {
		t.Fatalf("送った命令の並びが %s と違う（意図した変更なら -run TestPageOptionsSendTheseCalls -update）:\n%s", path, got.String())
	}
}
