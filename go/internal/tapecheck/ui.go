package tapecheck

import (
	"fmt"
	"time"

	"github.com/ababup1192/flix_game_engine/go/internal/cdp"
)

// 広い画面のキー・シートのボタン・保存・キーボード・横長の動画を、本物の頁で 1 つずつ確かめる行（internal/tape の keys_test.go の uiCase と同じ意味）。
// tap・swipe・pinch の手（touch）は持たない（計画の決め 2 で手放した）。

// step は 1 手。key があれば trusted なキーを押し、js があれば頁で流し、to があればウィンドウの大きさを変え、hover があればその selector の物の真ん中へマウスを動かす。
type step struct {
	key   string
	mods  int
	js    string
	to    *view
	hover string
}

func key(k string) step              { return step{key: k} }
func keyMod(k string, mods int) step { return step{key: k, mods: mods} }
func js(s string) step               { return step{js: s} }
func resize(v view) step             { return step{to: &v} }
func hover(sel string) step          { return step{hover: sel} }

// uiCase は 1 つの確かめ。v の大きさで開き、at 秒へ送って setup を流し、steps の後で check が true になる。
type uiCase struct {
	name  string
	v     view
	init  string
	at    float64
	setup string
	steps []step
	check string
}

// uiSuite は uiCase の表を、置き場（Fixture と Page）と URL で包む。uiCase は fixture の欄を持たない。
type uiSuite struct {
	Name    string
	Fixture string
	Page    string
	URL     string // 空なら "/"
	Cases   []uiCase
}

func (s uiSuite) url() string {
	if s.URL == "" {
		return "/"
	}
	return s.URL
}

// draftFocused は、注釈・直しのシートが開いているなら、その入力欄に focus が来ている時に真。
// WhyNot: 開いてからの時間で推さない。focus を移す setTimeout は遅い機械で後ろへずれ、時計が先に真になる。
const draftFocused = `(!["noteSheet", "editSheet"].includes(openId) || document.activeElement === $(openId).querySelector("textarea"))`

// runUICase は c を芯（run）の中で流す。表を 1 字も変えずに行の意味が変わらないよう、keys_test の runUICases と doStep の守りを写している:
// seekTo（at が 0 なら 8 秒）を setup より前・setup と js の手は mustEval・手ごとに nextFrame と draftFocused・check は 2 秒の WaitFor。
func (r *runner) runUICase(origin, url string, c uiCase) error {
	return r.run(row{view: c.v, url: origin + url, open: openLoad, init: c.init}, func(p *cdp.Page) error {
		at := c.at
		if at == 0 {
			at = 8.0
		}
		if err := seekTo(p, at); err != nil {
			return err
		}
		if c.setup != "" {
			if err := mustEval(p, c.setup); err != nil {
				return err
			}
		}
		for _, s := range c.steps {
			if err := doStep(p, s); err != nil {
				return err
			}
		}
		if err := p.WaitFor(c.check, 2*time.Second); err != nil {
			return fmt.Errorf("%s が偽: %s", c.check, uiStateOf(p))
		}
		return nil
	})
}

func doStep(p *cdp.Page, s step) error {
	switch {
	case s.key != "":
		if err := p.PressKey(s.key, s.mods); err != nil {
			return err
		}
	case s.js != "":
		if err := mustEval(p, s.js); err != nil {
			return err
		}
	case s.to != nil:
		if err := p.SetTouch(s.to.touch); err != nil {
			return err
		}
		if err := resizeTo(p, s.to.w, s.to.h, s.to.mobile); err != nil {
			return err
		}
	case s.hover != "":
		var at struct{ X, Y float64 }
		if err := p.Eval(fmt.Sprintf(`(() => { const r = document.querySelector(%q).getBoundingClientRect(); return {X: r.left + r.width / 2, Y: r.top + r.height / 2}; })()`, s.hover), &at); err != nil {
			return err
		}
		if err := p.MoveMouse(at.X, at.Y); err != nil {
			return err
		}
	}
	// WhyNot: すぐ次の手を打たない。シートを開くと入力欄の focus は少し後に移り、その前のキーは body に届く。
	if err := p.Eval(nextFrame, nil); err != nil {
		return err
	}
	if err := p.WaitFor(draftFocused, 5*time.Second); err != nil {
		return fmt.Errorf("書きかけのシートの入力欄に focus が無い: %s", uiStateOf(p))
	}
	return nil
}
