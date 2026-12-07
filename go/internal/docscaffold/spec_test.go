package docscaffold

import (
	"strings"
	"testing"
)

func TestParseFieldsAcceptsEveryType(t *testing.T) {
	fs, err := ParseFields([]string{
		`title:text=My Game@題`, `names:textList=a;b`, `n:int=3[0,9]`, `speed:float=3[0,10]`, `on:bool=true`,
		`tint:hex=#88C070`, `gain:rgb=1,0.5,0[0,2]`, `at:vec2=1.5,-2[-5,5]`,
	})
	if err != nil {
		t.Fatal(err)
	}
	want := []string{`"My Game"`, `"a" :: "b" :: Nil`, `3`, `3.0`, `true`, `hex("#88c070")`, `Color.rgb(1.0, 0.5, 0.0)`, `Vec2.v2(1.5, -2.0)`}
	for i, w := range want {
		if fs[i].Default != w {
			t.Errorf("%s: got %s want %s", fs[i].Key, fs[i].Default, w)
		}
	}
	if fs[0].Label != "題" || !fs[2].HasRange || fs[2].Max != 9 {
		t.Errorf("label/range not read: %+v %+v", fs[0], fs[2])
	}
}

func TestParseFieldsOmittedDefaultsAreEmptyValues(t *testing.T) {
	fs, err := ParseFields([]string{"a:text", "b:int", "c:float", "d:bool", "e:hex", "f:rgb", "g:vec2", "h:textList"})
	if err != nil {
		t.Fatal(err)
	}
	want := []string{`""`, `0`, `0.0`, `false`, `hex("#ffffff")`, `Color.rgb(1.0, 1.0, 1.0)`, `Vec2.v2(0.0, 0.0)`, `Nil`}
	for i, w := range want {
		if fs[i].Default != w {
			t.Errorf("%s: got %s want %s", fs[i].Key, fs[i].Default, w)
		}
	}
}

func TestParseFieldsQuotedDefaultMayHoldBracketAndAt(t *testing.T) {
	fs, err := ParseFields([]string{`mail:text="a@b [x]"@宛先`})
	if err != nil || fs[0].Default != `"a@b [x]"` || fs[0].Label != "宛先" {
		t.Fatalf("%+v %v", fs, err)
	}
}

func TestParseFieldsEscapesFlixInterpolation(t *testing.T) {
	fs, err := ParseFields([]string{`price:text="${x} \"q\""`})
	if err != nil || fs[0].Default != `"\${x} \"q\""` {
		t.Fatalf("%+v %v", fs, err)
	}
}

func TestParseFieldsRejects(t *testing.T) {
	cases := map[string]struct {
		args []string
		want string
	}{
		"重複 key":          {[]string{"a:int", "a:text"}, "重複"},
		"int に小数":         {[]string{"a:int=1.5"}, "整数"},
		"float に字":        {[]string{"a:float=abc"}, "数"},
		"bool の値":         {[]string{"a:bool=yes"}, "true か false"},
		"hex の桁":          {[]string{"a:hex=#fff"}, "#rrggbb"},
		"rgb の数":          {[]string{"a:rgb=1,2"}, "3 つ"},
		"vec2 の数":         {[]string{"a:vec2=1"}, "2 つ"},
		"default が範囲外":    {[]string{"a:float=11[0,10]"}, "範囲"},
		"rgb の成分が範囲外":     {[]string{"a:rgb=1,3,1[0,2]"}, "範囲"},
		"min が max より大きい": {[]string{"a:int=1[5,2]"}, "min"},
		"範囲の型違い":          {[]string{"a:text[0,1]"}, "範囲"},
		"範囲が数でない":         {[]string{"a:int[a,b]"}, "数"},
		"知らない型":           {[]string{"a:choice"}, "使えません"},
		"予約語の key":        {[]string{"type:text"}, "予約語"},
		"大文字の key":        {[]string{"Foo:text"}, "lowerCamel"},
		"型が無い":            {[]string{"a"}, "key:型"},
		"default の後の余り":   {[]string{"a:int=1x[0"}, "閉じて"},
		"引用符が閉じない":        {[]string{`a:text="x`}, "閉じて"},
		"欄が無い":            {nil, "1 つもありません"},
	}
	for name, c := range cases {
		_, err := ParseFields(c.args)
		if err == nil || !strings.Contains(err.Error(), c.want) {
			t.Errorf("%s: err=%v want contains %q", name, err, c.want)
		}
	}
}
