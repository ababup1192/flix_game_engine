package tapecheck

import (
	"fmt"
	"time"

	"github.com/ababup1192/flix_game_engine/go/internal/cdp"
)

// WhyNot: 頁のどの script より先に流す。後だと起動中の例外を拾えず、頁が壊れていても「エラー無し」になる。
const initScript = `
window.__errs = [];
addEventListener("error", e => window.__errs.push("error: " + e.message));
addEventListener("unhandledrejection", e => window.__errs.push("rejection: " + e.reason));
const __ce = console.error; console.error = (...a) => { window.__errs.push("console: " + a.join(" ")); __ce(...a); };
`

// posterCSS は <video> を隠して同じポスター画像を下に置き、入力欄の caret も消す。
const posterCSS = `(() => { const s = document.createElement("style");
  s.textContent = ".frame video{visibility:hidden}.frame{background:url(poster.png) center/contain no-repeat;border-radius:8px}*{caret-color:transparent!important}";
  document.head.appendChild(s); return true; })()`

// view は頁を開くウィンドウの大きさと機種（mobile は viewport の meta を効かせる・touch は pointer: coarse と hover: none）。
type view struct {
	w, h          int
	mobile, touch bool
}

var (
	phone      = view{375, 667, true, false}
	desktop    = view{1440, 900, false, false}
	laptop     = view{1180, 820, false, false}
	tablet     = view{820, 1180, true, true}
	tabletWide = view{1180, 820, true, true}
	phoneTouch = view{375, 667, true, true}
	phoneWide  = view{844, 390, true, true}
	shortWin   = view{1024, 499, false, false}
	smallWin   = view{900, 700, false, false}
)

// formOf は v の大きさで頁が選ぶ形（template.html の MQ と同じ境目）。
func formOf(v view) string {
	switch {
	case v.w < 720 || v.h < 500:
		return "phone"
	case v.h >= v.w:
		return "portrait"
	case v.w >= 1024:
		return "three"
	}
	return "two"
}

// freshState は開いたばかりの頁で真になる式（注釈も直しも無く、v の形と入力で、シートが開いていない）。
// WhyNot: localStorage.clear だけに任せない。使い回す頁に残る大きさ・機種・マウスは clear では見られない。
// localStorage を仕込む行は、頁を開いた後の Steps で仕込んで Reload する（この確かめは芯が開いた直後の 1 回だけ）。
func freshState(v view) string {
	return fmt.Sprintf(`anns.length === 0 && Object.keys(edits).length === 0 && form === %q && mouse === %t && openId === null`, formOf(v), !v.touch)
}

const (
	openLoad  = ""      // splash が消える・動画が読める・fonts・posterCSS まで待つ
	openPlain = "plain" // Navigate して動画が読めるまで（splash や posterCSS を気にしない行）
	openBare  = "bare"  // tape の頁でない頁（fixture の fingers）。頁が window.fgeFingersReady を立てるまで
)

const loadedPlain = `document.readyState === "complete" && typeof video !== "undefined" && video.readyState >= 1`

// nextFrame は頁が 2 コマ描くまで待つ（resize の listener・保存の await・マウスの移動が頁に届いた後になる）。
const nextFrame = `new Promise(res => requestAnimationFrame(() => requestAnimationFrame(() => res(true))))`

const running = `document.getAnimations().filter(a => a.playState === "running")`

// runner は view ごとに Chrome を 1 つ起こして使い回す。
// WhyNot: 1 本ずつ Chrome を起こさない。起動が 3 秒ほどかかり、本数の分だけ門が延びる。
type runner struct {
	pages map[view]*cdp.Page
}

func newRunner() *runner { return &runner{pages: map[view]*cdp.Page{}} }

func (r *runner) close() {
	for _, p := range r.pages {
		p.Close()
	}
}

// newPage は門の Chrome を常に GPU オフで起こす。
func newPage(v view) (*cdp.Page, error) {
	return cdp.OpenPage(cdp.PageOptions{Width: v.w, Height: v.h, Mobile: v.mobile, Touch: v.touch, InitScript: initScript, ExtraArgs: []string{"--disable-gpu"}})
}

// pageFor は v の頁を返す。使い回す頁は前の 1 行の物（localStorage・大きさ・機種・マウスの位置）を消してから渡す。
func (r *runner) pageFor(v view) (*cdp.Page, error) {
	if p, ok := r.pages[v]; ok {
		err := resetPage(p, v)
		if err == nil {
			return p, nil
		}
		// WhyNot: 掃除の失敗で止めない。頁が落ちた 1 行の後ろで、同じ view の全部が同じ壊れた頁を渡されて落ちる。
		p.Close()
		delete(r.pages, v)
	}
	p, err := newPage(v)
	if err != nil {
		return nil, err
	}
	r.pages[v] = p
	return p, nil
}

// resetPage は使い回す頁から前の 1 行の物を消す。
func resetPage(p *cdp.Page, v view) error {
	// WhyNot: about:blank を挟む。同じ URL を開き直すだけだと、load の合図が前の頁で真になり、新しい頁を待たずに進む。
	for _, do := range []func() error{
		func() error { return p.Eval(`(() => { try { localStorage.clear(); } catch {} return true; })()`, nil) },
		func() error { return p.Navigate("about:blank") },
		func() error { return p.WaitFor(`location.href === "about:blank"`, 10*time.Second) },
		func() error { return p.SetTouch(v.touch) },
		func() error { return p.SetViewport(v.w, v.h, v.mobile) },
		func() error { return p.MoveMouse(2, 2) },
	} {
		if err := do(); err != nil {
			return err
		}
	}
	return nil
}

// row は 1 行が芯に渡す物。
type row struct {
	view view
	url  string // origin 付き
	open string
	init string
}

// run は 1 行を芯の守りで包んで body を流す: 頁の用意（init の行はその行だけ新しい頁）→ 開き方 → freshState → body → window.__errs が配列で空。
func (r *runner) run(w row, body func(p *cdp.Page) error) error {
	var p *cdp.Page
	if w.init != "" {
		// WhyNot: init のある行に使い回しの頁を渡さない。足した script は外せず、後の行にも流れる。
		np, err := newPage(w.view)
		if err != nil {
			return err
		}
		defer np.Close()
		if err := np.AddInitScript(w.init); err != nil {
			return err
		}
		p = np
	} else {
		pp, err := r.pageFor(w.view)
		if err != nil {
			return err
		}
		p = pp
	}
	if err := openPage(p, w.url, w.open); err != nil {
		return err
	}
	// WhyNot: tape の頁でない頁に freshState を当てない。anns・edits・form は tape の頁の変数で、無い頁では必ず落ちる。
	if w.open == openBare {
		if err := body(p); err != nil {
			return err
		}
		return noErrors(p)
	}
	var fresh bool
	if err := p.Eval(freshState(w.view), &fresh); err != nil {
		return fmt.Errorf("始まりの状態を読めない: %w", err)
	}
	if !fresh {
		return fmt.Errorf("始まりの状態でない（前の 1 行の物が残っている）: %s", uiStateOf(p))
	}
	if err := body(p); err != nil {
		return err
	}
	return noErrors(p)
}

func openPage(p *cdp.Page, url, open string) error {
	if err := p.Navigate(url); err != nil {
		return err
	}
	if open == openBare {
		return p.WaitFor(`window.fgeFingersReady === true`, 30*time.Second)
	}
	if open == openPlain {
		return p.WaitFor(loadedPlain, 30*time.Second)
	}
	// WhyNot: 起動画面が消える前に先へ進まない。動画を渡してから 0.2 秒で消えるので、頁にない黒い面が混ざる。
	if err := p.WaitFor(loadedPlain+` && !document.getElementById("splash")`, 30*time.Second); err != nil {
		return err
	}
	if err := p.Eval(`document.fonts.ready.then(() => true)`, nil); err != nil {
		return err
	}
	return p.Eval(posterCSS, nil)
}

// reload は同じ URL を開き直す（localStorage を仕込んだ後の行用）。
func reload(p *cdp.Page, url string) error {
	if err := p.Navigate("about:blank"); err != nil {
		return err
	}
	if err := p.WaitFor(`location.href === "about:blank"`, 10*time.Second); err != nil {
		return err
	}
	return openPage(p, url, openPlain)
}

// noErrors は window.__errs が配列でなければ落とす。
// WhyNot: __errs の無い頁を「エラー無し」にしない。initScript が流れていない頁は、例外が出ていても空に見える。
func noErrors(p *cdp.Page) error {
	var errs any
	if err := p.Eval(`Array.isArray(window.__errs) ? window.__errs : "__errs が無い（initScript が流れていない）"`, &errs); err != nil {
		return err
	}
	list, ok := errs.([]any)
	if !ok {
		return fmt.Errorf("%v", errs)
	}
	if len(list) > 0 {
		return fmt.Errorf("console にエラー: %v", list)
	}
	return nil
}

const uiState = `JSON.stringify({t: video.currentTime, paused: video.paused, rate: video.playbackRate, shut: shut && {dir: shut.dir, speed: shut.speed},
  open: openId, mode, sel: sel && sel.track, anns: anns.length, edits: Object.keys(edits), focus: document.activeElement.id || document.activeElement.tagName,
  toast: $("toast").textContent, form, scrim: $("scrim").classList.contains("on")})`

func uiStateOf(p *cdp.Page) string {
	var s string
	if err := p.Eval(uiState, &s); err != nil {
		return "(状態を読めない: " + err.Error() + ")"
	}
	return s
}

// waitStill は cond が真で、動いている animation・transition が無くなるまで待つ。
// WhyNot: 決めた時間だけ寝ない。遅い機械では動きの途中で進み、速い機械では要らない分だけ延びる。
func waitStill(p *cdp.Page, cond string) error {
	// WhyNot: すぐ覗かない。class を付けた直後は style がまだ計算されておらず、これから始まる動きが並びに無い。
	if err := p.Eval(nextFrame, nil); err != nil {
		return err
	}
	return p.WaitFor("("+cond+") && "+running+".length === 0", 10*time.Second)
}

// seekTo は sec 秒へ送って止まるまで待つ。
func seekTo(p *cdp.Page, sec float64) error {
	if err := p.Eval(fmt.Sprintf("seek(%g), true", sec), nil); err != nil {
		return err
	}
	if err := p.WaitFor(fmt.Sprintf("!video.seeking && Math.abs(video.currentTime - %g) < 0.05", sec), 10*time.Second); err != nil {
		return err
	}
	// WhyNot: 「注釈」ボタンの出る動きが終わる前に先へ進まない。
	return waitStill(p, "true")
}

// resizeTo は開いたままの頁の大きさを変え、形の切り替え（resize の listener）が済むのを待つ。
func resizeTo(p *cdp.Page, w, h int, mobile bool) error {
	if err := p.SetViewport(w, h, mobile); err != nil {
		return err
	}
	if err := p.WaitFor(fmt.Sprintf("innerWidth === %d && innerHeight === %d", w, h), 5*time.Second); err != nil {
		return err
	}
	return p.Eval(nextFrame, nil)
}

// mustEval は文の並びを即時関数で包んで流す（そのまま Eval に渡すと構文の誤りになるか、値の無い行として何もせず通す）。
func mustEval(p *cdp.Page, expr string) error {
	return p.Eval("(() => { "+expr+" })(), true", nil)
}
