package main

import (
	"strings"
	"testing"
)

func TestJudgeEnumCatchAll(t *testing.T) {
	allowed := []enumCatchAllAllowed{
		{Def: "Render.leafOf", Enum: "Render.Item", Reason: "r", Count: 1},
		{Def: "Render.pair", Enum: "Render.Item", Reason: "r", Count: 2},
	}
	site := func(owner, file string, line int) catchAllSite {
		return catchAllSite{File: file, Line: line, Owner: owner}
	}
	cases := []struct {
		name  string
		sites []catchAllSite
		want  string // 空なら問題なし。あれば最初の 1 件に含まれる語
	}{
		{"表どおり", []catchAllSite{site("Render.leafOf", "src/a.flix", 1), site("Render.pair", "src/a.flix", 5), site("Render.pair", "src/a.flix", 9)}, ""},
		{"test は数えない", []catchAllSite{site("Render.leafOf", "src/a.flix", 1), site("Render.pair", "src/a.flix", 5), site("Render.pair", "src/a.flix", 9), site("T.t", "test/T.flix", 3)}, ""},
		{"表に無い def", []catchAllSite{site("Render.leafOf", "src/a.flix", 1), site("Render.pair", "src/a.flix", 5), site("Render.pair", "src/a.flix", 9), site("Render.fresh", "src/b.flix", 7)}, "Render.fresh の catch-all が表に無い（src/b.flix:7）。腕を全部書く"},
		{"count を超えた", []catchAllSite{site("Render.leafOf", "src/a.flix", 1), site("Render.leafOf", "src/a.flix", 2), site("Render.pair", "src/a.flix", 5), site("Render.pair", "src/a.flix", 9)}, "Render.leafOf の catch-all が 2（表は 1"},
		{"count が減った", []catchAllSite{site("Render.leafOf", "src/a.flix", 1), site("Render.pair", "src/a.flix", 5)}, "Render.pair の catch-all が 1 へ減った。表の count を 1 へ下げる"},
		{"表の行の catch-all が消えた", []catchAllSite{site("Render.pair", "src/a.flix", 5), site("Render.pair", "src/a.flix", 9)}, "Render.leafOf の catch-all が無くなった。表（allowed）から消す"},
	}
	for _, c := range cases {
		got := judgeEnumCatchAll("Render.Item", allowed, c.sites)
		if c.want == "" {
			if len(got) != 0 {
				t.Errorf("%s: 止まらないはずが %v", c.name, got)
			}
			continue
		}
		if len(got) == 0 || !strings.Contains(got[0], c.want) {
			t.Errorf("%s: %q を含む理由を期待、実際は %v", c.name, c.want, got)
		}
	}
}

func TestParseEnumCatchAll(t *testing.T) {
	head := `{"enums":[{"enum":"Render.Item"}],"allowed":[`
	cases := []struct {
		name, body, wantErr string
		count               int
	}{
		{"省略の count は 1", `{"def":"A.f","enum":"Render.Item","reason":"x"}`, "", 1},
		{"count 2", `{"def":"A.f","enum":"Render.Item","reason":"x","count":2}`, "", 2},
		{"理由が空", `{"def":"A.f","enum":"Render.Item","reason":" "}`, "reason が無い", 0},
		{"enum が設定に無い", `{"def":"A.f","enum":"Other","reason":"x"}`, "enums に無い", 0},
		{"def の重複", `{"def":"A.f","enum":"Render.Item","reason":"x"},{"def":"A.f","enum":"Render.Item","reason":"y"}`, "2 つある", 0},
		{"count が負", `{"def":"A.f","enum":"Render.Item","reason":"x","count":-1}`, "count が負", 0},
	}
	for _, c := range cases {
		cfg, err := parseEnumCatchAll([]byte(head + c.body + `]}`))
		if c.wantErr == "" {
			if err != nil || cfg.Allowed[0].Count != c.count {
				t.Errorf("%s: err=%v count=%d", c.name, err, cfg.Allowed[0].Count)
			}
			continue
		}
		if err == nil || !strings.Contains(err.Error(), c.wantErr) {
			t.Errorf("%s: %q を含む失敗を期待、実際は %v", c.name, c.wantErr, err)
		}
	}
}
