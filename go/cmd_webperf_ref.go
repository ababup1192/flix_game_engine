package main

import (
	"encoding/json"
	"fmt"
	"os"
	"path/filepath"
	"strconv"
	"strings"
)

// webPerfRefPage は 1 コマの CPU を「この機械の今の速さ」で割るための基準の頁。毎コマ決まった量の仕事（wasm の浮動小数の鎖・
// 小さな JS の物の作り捨て・WebGL2 の描画 300 回）をする。web-perf --ref と web.frameBudget が、ゲームの前と後にこの頁を測る。
// WhyNot: engine の場面を書き出した物を基準にしない — 書き出しに TeaVM で数分かかり、ゲームのリポには engine の bench が無い。
// 基準に要るのは「機械の速さと混み具合に、ゲームと同じに引きずられる事」で、engine の描き方を真似る事ではない。
const webPerfRefPage = `<!doctype html><meta charset="utf-8"><title>fge frame reference</title>
<style>html,body{margin:0;background:#000;overflow:hidden}canvas{width:100vw;height:100vh;display:block}</style>
<canvas id="c"></canvas><script>
(async () => {
  const bin = Uint8Array.from(atob("AGFzbQEAAAABBgFgAX8BfAMCAQAHCAEEd29yawAACk4BTAIBfwF8RAAAAAAAAPg/IQICQANAIAEgAE4NASACRJvy1xoAAPA/okQAAAAAAADQP6CfRAAAAAAAAPA/oCECIAFBAWohAQwACwsgAgs="), c => c.charCodeAt(0));
  const work = (await WebAssembly.instantiate(bin)).instance.exports.work;
  const cv = document.getElementById("c");
  cv.width = innerWidth; cv.height = innerHeight;
  const gl = cv.getContext("webgl2");
  const sh = (type, src) => { const s = gl.createShader(type); gl.shaderSource(s, src); gl.compileShader(s); return s; };
  const pr = gl.createProgram();
  gl.attachShader(pr, sh(gl.VERTEX_SHADER, "#version 300 es\nin vec2 p;uniform vec2 o;void main(){gl_Position=vec4(p*0.05+o,0.,1.);}"));
  gl.attachShader(pr, sh(gl.FRAGMENT_SHADER, "#version 300 es\nprecision mediump float;uniform vec4 k;out vec4 c;void main(){c=k;}"));
  gl.linkProgram(pr); gl.useProgram(pr);
  const buf = gl.createBuffer(); gl.bindBuffer(gl.ARRAY_BUFFER, buf);
  gl.bufferData(gl.ARRAY_BUFFER, new Float32Array([-1, -1, 1, -1, -1, 1, 1, 1]), gl.STATIC_DRAW);
  const at = gl.getAttribLocation(pr, "p"); gl.enableVertexAttribArray(at); gl.vertexAttribPointer(at, 2, gl.FLOAT, false, 0, 0);
  const uo = gl.getUniformLocation(pr, "o"), uk = gl.getUniformLocation(pr, "k");
  let sink = 0;
  function frame(t) {
    sink += work(%d);
    const xs = [];
    for (let i = 0; i < %d; i++) xs.push({ x: i * 0.5, y: Math.sin(i + t * 0.001) });
    for (const o of xs) sink += o.x * o.y;
    gl.viewport(0, 0, cv.width, cv.height); gl.clearColor(0.05, 0.05, 0.08, 1); gl.clear(gl.COLOR_BUFFER_BIT);
    for (let i = 0; i < %d; i++) {
      gl.uniform2f(uo, Math.sin(i * 0.37 + t * 0.001) * 0.9, Math.cos(i * 0.61) * 0.9);
      gl.uniform4f(uk, (i %% 7) / 7, (i %% 5) / 5, (i %% 3) / 3, 1);
      gl.drawArrays(gl.TRIANGLE_STRIP, 0, 4);
    }
    window.__fgeRefSink = sink;
    requestAnimationFrame(frame);
  }
  requestAnimationFrame(frame);
})();
</script>`

// webPerfRefWork は基準の頁の 1 コマの仕事の量（wasm の鎖の長さ・JS の物の数・描画の回数）。
var webPerfRefWork = [3]int{600000, 6000, 300}

// writeWebPerfRef は基準の頁を一時のフォルダへ書き、そのフォルダを返す（使い終えたら消す）。
func writeWebPerfRef() (string, error) {
	dir, err := os.MkdirTemp("", "fge-frame-ref-")
	if err != nil {
		return "", err
	}
	page := fmt.Sprintf(webPerfRefPage, webPerfRefWork[0], webPerfRefWork[1], webPerfRefWork[2])
	if err := os.WriteFile(filepath.Join(dir, "index.html"), []byte(page), 0o644); err != nil {
		os.RemoveAll(dir)
		return "", err
	}
	return dir, nil
}

// webInputStep は入力の列の 1 歩。Key が空なら Seconds 秒待つだけ・あれば Seconds 秒押したままにする。
type webInputStep struct {
	Key     string  `json:"key,omitempty"`
	Code    string  `json:"code,omitempty"`
	Seconds float64 `json:"s"`
}

// webInputSeq は頁へ流す入力の列。Loop は繰り返しの始まりの歩の番号（-1 なら繰り返さない）。
type webInputSeq struct {
	Steps []webInputStep
	Loop  int
}

const webInputsHelp = `入力の列は空白で区切った歩の並び: 数（その秒だけ待つ）・<キー>:<秒>（その秒だけ押したまま）・| （ここから後を繰り返す）。
  例: "Space:0.5 1.6"（跳んで 1.6 秒待つ、を 1 回）・"2 | Space:0.5 1.6"（2 秒待ってから、跳ぶのを繰り返す）。
  キーは Enter・Space・Escape・矢印（ArrowUp など）・英字 1 字`

// parseWebInputs は入力の列の字を読む（空なら列は無し）。
func parseWebInputs(text string) (webInputSeq, error) {
	seq := webInputSeq{Loop: -1}
	for _, tok := range strings.Fields(text) {
		if tok == "|" {
			if seq.Loop >= 0 {
				return seq, fmt.Errorf("入力の列に | が 2 つある\n  %s", webInputsHelp)
			}
			seq.Loop = len(seq.Steps)
			continue
		}
		key, secText, hold := strings.Cut(tok, ":")
		if !hold {
			key, secText = "", tok
		}
		sec, err := strconv.ParseFloat(secText, 64)
		if err != nil || sec <= 0 || sec > 60 {
			return seq, fmt.Errorf("入力の列の %q の秒が読めない（0 より大きく 60 以下）\n  %s", tok, webInputsHelp)
		}
		step := webInputStep{Seconds: sec}
		if hold {
			k, code, ok := webInputKey(key)
			if !ok {
				return seq, fmt.Errorf("入力の列の %q のキーを知らない\n  %s", tok, webInputsHelp)
			}
			step.Key, step.Code = k, code
		}
		seq.Steps = append(seq.Steps, step)
	}
	if seq.Loop >= 0 && seq.Loop == len(seq.Steps) {
		return seq, fmt.Errorf("入力の列の | の後に歩が無い\n  %s", webInputsHelp)
	}
	return seq, nil
}

// webInputKey は列に書いたキーの名前を KeyboardEvent の key と code へ替える。
func webInputKey(name string) (key, code string, ok bool) {
	switch name {
	case "Space":
		return " ", "Space", true
	case "Enter", "Escape", "ArrowLeft", "ArrowUp", "ArrowRight", "ArrowDown":
		return name, name, true
	}
	if len(name) == 1 && name[0] >= 'a' && name[0] <= 'z' {
		return name, "Key" + strings.ToUpper(name), true
	}
	if len(name) == 1 && name[0] >= 'A' && name[0] <= 'Z' {
		return strings.ToLower(name), "Key" + name, true
	}
	return "", "", false
}

// script は列を流す仕掛け（頁を開く前に入れる）。測り始めに __fgeInputStart が呼ばれてから流す。
// WhyNot: CDP の Input.dispatchKeyEvent で送らない — 外から 1 歩ずつ送ると Go と頁の往復の分だけ押す長さがずれ、
// CPU を絞った頁では 1 コマが 60 ms を超えて、0.5 秒の押しが 1 コマ短くなる。頁の rAF の中で時刻を見て送る。
func (s webInputSeq) script() string {
	if len(s.Steps) == 0 {
		return ""
	}
	steps, _ := json.Marshal(s.Steps)
	return fmt.Sprintf(`(()=>{const S=%s,L=%d;window.__fgeInputStart=function(){const R=window.__fgePerfRaf||requestAnimationFrame.bind(window);
let i=0,until=null,held=null;const ev=(t,s)=>window.dispatchEvent(new KeyboardEvent(t,{key:s.key,code:s.code,bubbles:true}));
function f(now){if(i>=S.length){if(L<0)return;i=L}const st=S[i];if(until===null){until=now+st.s*1000;if(st.key){ev("keydown",st);held=st}}
if(now>=until){if(held){ev("keyup",held);held=null}until=null;i++}R(f)}R(f)}})()`, steps, s.Loop)
}
