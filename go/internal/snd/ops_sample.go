package snd

import (
	"fmt"
	"math"
	"sync"

	"github.com/ababup1192/flix_game_engine/go/internal/crmath"
	"github.com/ababup1192/flix_game_engine/go/internal/opreg"
	"github.com/ababup1192/flix_game_engine/go/internal/soundbank"
)

func init() {
	num := func(name, summary string, def, lo, hi float64) opreg.Param {
		return opreg.Param{Name: name, Summary: summary, Type: opreg.Number, Default: def, Lo: bound(lo), Hi: bound(hi)}
	}
	source := func() []opreg.Param {
		return []opreg.Param{
			{Name: "id", Type: opreg.String, Required: true, Summary: "内蔵素材の ID"},
			num("ms", "出力の長さ（ms）", 500, 1, 10000), ampP,
			num("speed", "再生速度の倍率", 1, .25, 4),
		}
	}
	register(&opDef{Name: "sample", Machine: "無し", Part: partWave,
		Summary: "内蔵素材を速度・開始位置・方向を指定して鳴らす。素材の終端以降は無音",
		Example: `{"sample":{"id":"wood01","ms":300,"speed":0.9}}`,
		Params: append(source(), num("start_ms", "先頭からの位置（逆再生では末尾から、ms）", 0, 0, 600000),
			opreg.Param{Name: "reverse", Type: opreg.Bool, Default: false, Summary: "逆再生"}), Gen: genSample})
	externalParams := source()
	externalParams[0].Summary = "登録済み外部 WAV の ID"
	register(&opDef{Name: "external", Machine: "無し", Part: partWave,
		Summary: "snd library でゲームに登録した外部 WAV。出力先は build/licensed-audio/ 限定",
		Example: `{"external":{"id":"wood01","ms":300,"speed":0.9}}`,
		Params: append(externalParams, num("start_ms", "先頭からの位置（逆再生では末尾から、ms）", 0, 0, 600000),
			opreg.Param{Name: "reverse", Type: opreg.Bool, Default: false, Summary: "逆再生"}), Gen: genExternal})
	seed := num("seed", "シード", 1, 1, 9999)
	seed.Type = opreg.Int
	register(&opDef{Name: "grains", Machine: "無し", Part: partWave,
		Summary: "内蔵素材の小区間を窓関数で滑らかにつなぎ、時間とピッチを変えて重ねる",
		Example: `{"grains":{"id":"wood01","ms":450,"seed":7}}`,
		Params: append(source(), seed, num("grain_ms", "粒の長さ（ms）", 65, 5, 200),
			num("density", "毎秒の粒数", 30, 1, 150), num("spread", "配置と速度のばらつき", .5, 0, 1)), Gen: genGrains})
	register(&opDef{Name: "transient", Machine: "無し",
		Summary: "トランジェントシェイパー。左右の定位を保ち、アタックと持続部分のゲインを分ける",
		Example: `{"transient":{"attack":3,"sustain":-2}}`,
		Params:  []opreg.Param{num("attack", "アタック（dB）", 0, -12, 12), num("sustain", "持続部分（dB）", 0, -12, 12)}, Mix: mixTransient})
}

// 粒ごとに速度が違うため、速度別のテーブルをキャッシュすると際限なく増える。
const sincResolution = 1024

var sampleWindow = sync.OnceValue(func() []float64 {
	y := make([]float64, 8*sincResolution+1)
	y[0] = 1
	for i := 1; i < len(y)-1; i++ {
		x := math.Pi * float64(i) / sincResolution
		y[i] = (crmath.Sin(x) / x) * (crmath.Sin(x/8) / (x / 8))
	}
	return y
})

func readSinc(x, table []float64, pos, step float64) float64 {
	if pos < 0 || pos >= float64(len(x)) {
		return 0
	}
	if step == 1 && pos == math.Floor(pos) {
		return x[int(pos)]
	}
	// 高速再生ではカットオフを下げ、折り返しを避ける。
	scale := max(1., step)
	sum, weights := 0., 0.
	lo, hi := max(0, int(pos-8*scale)), min(len(x), int(pos+8*scale)+1)
	for j := lo; j < hi; j++ {
		u := math.Abs(pos-float64(j)) * (sincResolution / scale)
		k := int(u)
		if k >= len(table)-1 {
			continue
		}
		w := table[k] + float64((table[k+1]-table[k])*(u-float64(k)))
		sum += float64(x[j] * w)
		weights += w
	}
	if weights < .01 {
		return 0
	}
	return sum / weights
}

func sampleClip(a opreg.Args) (Clip, error) {
	raw, err := soundbank.Sample(a.Str("id"))
	if err != nil {
		return Clip{}, err
	}
	c, err := DecodeWAV(raw)
	if err != nil {
		return Clip{}, err
	}
	if len(c.Chans) != 1 || c.Frames() < 2 || c.Rate <= 0 {
		return Clip{}, fmt.Errorf("素材 %q はモノラル PCM を指定してください", a.Str("id"))
	}
	return c, nil
}

func genSample(c *rctx, a opreg.Args) (sourceOut, error) {
	src, err := sampleClip(a)
	if err != nil {
		return sourceOut{}, err
	}
	return renderSample(c, a, src)
}

func renderSample(c *rctx, a opreg.Args, src Clip) (sourceOut, error) {
	y := make([]float64, c.frames(a.Num("ms")))
	step := a.Num("speed") * float64(src.Rate) / c.rate
	start := a.Num("start_ms") * float64(src.Rate) / 1000
	last := float64(src.Frames() - 1)
	if start > last {
		return sourceOut{}, fmt.Errorf("sample: start_ms が素材の長さを超えています")
	}
	n := min(len(y), int((last-start)/step)+1)
	table := sampleWindow()
	rev := a.Bool("reverse")
	amp := a.Num("amp")
	channels := make([][]float64, len(src.Chans))
	for k, ch := range src.Chans {
		if k > 0 {
			y = make([]float64, len(y))
		}
		channels[k] = y
		for i := 0; i < n; i++ {
			p := start + float64(float64(i)*step)
			if rev {
				p = last - p
			}
			g := min(1., float64(i)/(.0005*c.rate), float64(n-1-i)/(.004*c.rate))
			y[i] = amp * g * readSinc(ch, table, p, step)
		}
	}
	return sourceOut{ch: channels, loopStart: -1, parts: []part{partWave}}, nil
}

func genGrains(c *rctx, a opreg.Args) (sourceOut, error) {
	src, err := sampleClip(a)
	if err != nil {
		return sourceOut{}, err
	}
	state := uint32(a.Int("seed")) * 0x9e3779b9
	rand := func() float64 { state = 1664525*state + 1013904223; return float64(state>>8) / 16777216 }
	y := make([]float64, c.frames(a.Num("ms")))
	width := min(len(y), c.frames(a.Num("grain_ms")))
	hop := c.rate / a.Num("density")
	spread := a.Num("spread")
	step := a.Num("speed") * float64(src.Rate) / c.rate
	gain := a.Num("amp") / math.Sqrt(max(1., float64(width)/hop))
	table := sampleWindow()
	for t := 0.; t < float64(len(y)); t += hop {
		at := int(t)
		if t > 0 {
			at += int(float64((rand()-.5)*spread) * hop * .85)
		}
		rate := step * (1 + float64((rand()-.5)*spread*.64))
		n := min(width, len(y)-at, int(float64(src.Frames()-1)/rate)+1)
		if n < 3 {
			continue
		}
		start := rand() * max(0., float64(src.Frames()-1)-float64(float64(n-1)*rate))
		for i := 0; i < n; i++ {
			u := float64(i) / float64(n-1)
			w := 16 * u * u * (1 - u) * (1 - u)
			v := readSinc(src.Chans[0], table, start+float64(float64(i)*rate), rate)
			y[at+i] += float64(gain * w * v)
		}
	}
	return sourceOut{ch: [][]float64{y}, loopStart: -1, parts: []part{partWave}}, nil
}

func mixTransient(c *rctx, x sig, a opreg.Args) (sig, error) {
	attack, err := crmath.Pow(10, a.Num("attack")/20)
	if err != nil {
		return sig{}, err
	}
	sustain, err := crmath.Pow(10, a.Num("sustain")/20)
	if err != nil {
		return sig{}, err
	}
	fast, slow := 0., 0.
	for i := 0; i < x.frames(); i++ {
		peak := 0.
		for _, ch := range x.ch {
			peak = max(peak, math.Abs(ch[i]))
		}
		fast += (peak - fast) / (1 + .001*c.rate)
		slow += (peak - slow) / (1 + .023*c.rate)
		mix := max(0., (fast-slow)/max(fast, 1e-8))
		g := sustain + float64(mix*(attack-sustain))
		for _, ch := range x.ch {
			ch[i] *= g
		}
	}
	return x, nil
}
