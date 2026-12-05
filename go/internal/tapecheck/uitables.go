package tapecheck

import "fmt"

// scrollEndCases は 4 つの形のそれぞれで、タイムラインを一番右まで送った所が終わりの秒になることを見る。
func scrollEndCases() []uiCase {
	var cs []uiCase
	for _, f := range []struct {
		form string
		v    view
	}{{"phone", phone}, {"portrait", tablet}, {"two", smallWin}, {"three", desktop}} {
		cs = append(cs, uiCase{name: f.form + " の形で一番右まで送ると終わりの秒", v: f.v, at: 2.5, steps: []step{js(`scroller.scrollLeft = 1e9;`)},
			check: fmt.Sprintf(`form === %q && Math.abs(scroller.scrollLeft / PPS - TAPE.duration) <= .1`, f.form)})
	}
	return cs
}

// fakeViewport は visualViewport を差し替え、高さを変えて resize を出せるようにする（headless ではキーボードが出ない）。
const fakeViewport = `(() => {
  const vv = new EventTarget(); vv.offsetTop = 0; vv.offsetLeft = 0; vv.scale = 1;
  Object.defineProperty(vv, "height", { get: () => window.__vvH ?? innerHeight });
  Object.defineProperty(vv, "width", { get: () => innerWidth });
  Object.defineProperty(window, "visualViewport", { get: () => vv, configurable: true });
})();`

var keyboardCases = []uiCase{
	{name: "キーボードが出るとシートの確定がキーボードの上に見える", v: phone, init: fakeViewport,
		steps: []step{js(`noteHere();`), js(`window.__vvH = innerHeight - 300; visualViewport.dispatchEvent(new Event("resize"));`)},
		check: `(() => { const r = $("noteSave").getBoundingClientRect(); return r.top >= 0 && r.bottom <= innerHeight - 300; })()`},
}

// overlayJS は canvas と、動画の映っている矩形（object-fit: contain）の差が 1px 未満か。
const overlayJS = `(() => {
  const c = canvas.getBoundingClientRect(), v = video.getBoundingClientRect();
  const k = Math.min(v.width / video.videoWidth, v.height / video.videoHeight), w = video.videoWidth * k, h = video.videoHeight * k;
  return Math.max(Math.abs(c.left - (v.left + (v.width - w) / 2)), Math.abs(c.top - (v.top + (v.height - h) / 2)), Math.abs(c.width - w), Math.abs(c.height - h)) < 1;
})()`

var landscapeCases = []uiCase{
	{name: "3 列の左を 216・右を 300 にする", v: desktop, at: 2.5,
		check: `(() => { const c = getComputedStyle(document.querySelector(".app")).gridTemplateColumns.split(" "); return c[0] === "216px" && c[2] === "300px"; })()`},
	{name: "真ん中の枠の比は動画の比", v: desktop, at: 2.5,
		check: `(() => { const f = $("frame").getBoundingClientRect(); return Math.abs(f.width / f.height - 960 / 540) < .01; })()`},
	{name: "canvas が動画の映っている矩形に重なる", v: desktop, at: 2.5, setup: `select({ track: "video" }); setMode("pick"); redraw();`, check: overlayJS},
	{name: "スマホでは wide-video の CSS が効かない", v: phone, at: 2.5,
		check: `(() => { const b = document.body, r = () => JSON.stringify($("frame").getBoundingClientRect()), on = b.classList.contains("wide-video"), a = r();
		  b.classList.remove("wide-video"); const off = r(); b.classList.add("wide-video"); return on && a === off; })()`},
}
