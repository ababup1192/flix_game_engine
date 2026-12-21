package snd

import (
	"fmt"
	"math"
	"sort"

	"github.com/ababup1192/flix_game_engine/go/internal/crmath"
	"github.com/ababup1192/flix_game_engine/go/internal/opreg"
)

func init() {
	num := func(name, summary string, def, lo, hi float64) opreg.Param {
		return opreg.Param{Name: name, Summary: summary, Type: opreg.Number, Default: def, Lo: bound(lo), Hi: bound(hi)}
	}
	choice := func(name, summary string, values ...string) opreg.Param {
		return opreg.Param{Name: name, Summary: summary, Type: opreg.Choice, Default: values[0], Choices: values}
	}
	hz := num("hz", "周波数（Hz）", 440, 1, 20000)
	ms := msP("長さ（ミリ秒）")
	seed := num("seed", "乱数シード", 1, 0, 2147483647)
	seed.Type = opreg.Int
	register(&opDef{Name: "osc", Machine: "無し（自由合成）", Part: partSine,
		Summary: "正弦波・三角波・ノコギリ波・矩形波・FM。to_hz まで指数で滑る。FM は高域で変調を抑える",
		Example: `{"osc":{"wave":"fm","hz":520,"ms":220,"ratio":2.4,"index":1.8}}`,
		Params: []opreg.Param{ms, ampP, hz, choice("wave", "波形", "sine", "triangle", "saw", "square", "fm"),
			{Name: "to_hz", Summary: "終了周波数（Hz）", Type: opreg.Number, Lo: bound(1), Hi: bound(20000)},
			num("ratio", "FM の変調周波数比", 2, .01, 16), num("index", "FM の変調指数", 1, 0, 16)}, Gen: genOsc})
	register(&opDef{Name: "modal", Machine: "無し（自由合成）", Part: partSine,
		Summary: "材質ごとの共振周波数と減衰で打撃音を合成。hz は基本周波数",
		Example: `{"modal":{"material":"glass","hz":760,"ms":560}}`,
		Params:  []opreg.Param{ms, ampP, hz, choice("material", "材質", "wood", "steel", "glass", "stone", "ceramic", "rubber")}, Gen: genModal})
	register(&opDef{Name: "colored", Machine: "無し（自由合成）", Part: partNoise,
		Summary: "シードを指定できるピンク・ブラウン・ホワイトノイズ",
		Example: `{"colored":{"kind":"pink","ms":120,"seed":42}}`,
		Params:  []opreg.Param{ms, ampP, seed, choice("kind", "スペクトル", "pink", "brown", "white")}, Gen: genColored})
	register(&opDef{Name: "adsr", Machine: "無し", Summary: "音源の長さに収まる ADSR。短い音では各区間を同比率で短縮",
		Example: `{"adsr":{"attack_ms":3,"decay_ms":20,"sustain":0.4,"release_ms":12}}`,
		Params:  []opreg.Param{num("attack_ms", "立ち上がり（ms）", 3, 0, 60000), num("decay_ms", "減衰（ms）", 30, 0, 60000), num("sustain", "持続レベル", .6, 0, 1), num("release_ms", "余韻（ms）", 40, 0, 60000)}, Fx: fxADSR})
	register(&opDef{Name: "eq", Machine: "無し", Summary: "ピーキング EQ。中心周波数を指定した dB だけ増減",
		Example: `{"eq":{"hz":3200,"db":-3,"q":1.2}}`,
		Params:  []opreg.Param{hz, num("q", "大きいほど狭い帯域", 1, .05, 32), num("db", "ゲイン（dB）", 0, -24, 24)}, Fx: fxEQ})
	register(&opDef{Name: "compressor", Machine: "無し", Summary: "左右共通のピークで動作するコンプレッサー。自動ゲインなし",
		Example: `{"compressor":{"threshold_db":-16,"ratio":3}}`,
		Params:  []opreg.Param{num("threshold_db", "圧縮開始レベル（dBFS）", -18, -96, 0), num("ratio", "圧縮比", 4, 1, 100), num("attack_ms", "反応時間（ms）", 3, .01, 2000), num("release_ms", "復帰時間（ms）", 80, .01, 10000)}, Mix: mixCompressor})
}

func genOsc(c *rctx, a opreg.Args) (sourceOut, error) {
	x := make([]float64, c.frames(a.Num("ms")))
	hz, to := a.Num("hz"), a.Num("hz")
	if a.Has("to_hz") {
		to = a.Num("to_hz")
	}
	if math.Max(hz, to) >= c.rate/2 {
		return sourceOut{}, fmt.Errorf("osc: 周波数は %g Hz 未満", c.rate/2)
	}
	step, err := crmath.Pow(to/hz, 1/float64(max(1, len(x)-1)))
	if err != nil {
		return sourceOut{}, err
	}
	p, m := 0., 0.
	ratio, index, amp := a.Num("ratio"), a.Num("index"), a.Num("amp")
	wave := a.Str("wave")
	partID := partSine
	for i := range x {
		d := hz / c.rate
		q := p + .5
		if q >= 1 {
			q--
		}
		var v float64
		switch wave {
		case "sine":
			v = crmath.Sin(tau * p)
		case "triangle":
			partID = partTriangle
			// 角の両側を三次曲線でつなぎ、位相積分の DC ドリフトを避ける。
			round := func(t float64) float64 { z := max(0., 1-min(t, 1-t)/d); return 4 * d / 3 * z * z * z }
			v = 1 - 4*math.Abs(p-.5) + round(p) - round(q)
		case "saw":
			partID = partSaw
			v = sawAt(p, d)
		case "square":
			partID = partPulse
			v = 1
			if p >= .5 {
				v = -1
			}
			v += polyBLEP(p, d) - polyBLEP(q, d)
		case "fm":
			depth := min(index, max(0., (.48-d)/(d*ratio)-1))
			v = crmath.Sin(tau*p + float64(depth*crmath.Sin(tau*m)))
			m += d * ratio
			m -= math.Floor(m)
		}
		x[i] = amp * v
		p += d
		p -= math.Floor(p)
		hz *= step
	}
	return sourceOut{ch: [][]float64{x}, loopStart: -1, parts: []part{partID}}, nil
}

type resonances struct {
	ratios  [5]float64
	decayMS float64
}

var materials = map[string]resonances{
	"wood":    {[5]float64{1, 2.72, 5.18, 8.31, 12.1}, 64},
	"steel":   {[5]float64{1, 1.52, 2.93, 4.11, 6.34}, 430},
	"glass":   {[5]float64{1, 2.32, 4.26, 6.63, 9.52}, 310},
	"stone":   {[5]float64{1, 1.37, 1.96, 3.51, 4.97}, 39},
	"ceramic": {[5]float64{1, 1.76, 3.08, 4.92, 7.44}, 155},
	"rubber":  {[5]float64{1, 1.99, 3.02, 4.11, 5.27}, 28},
}

func genModal(c *rctx, a opreg.Args) (sourceOut, error) {
	x := make([]float64, c.frames(a.Num("ms")))
	mat := materials[a.Str("material")]
	if a.Num("hz") >= c.rate/2 {
		return sourceOut{}, fmt.Errorf("modal: 基本周波数は %g Hz 未満", c.rate/2)
	}
	for j, r := range mat.ratios {
		f := r * a.Num("hz")
		if f >= c.rate/2 {
			break
		}
		decay, err := crmath.Exp(-1000 * (1 + float64(j)*.58) / (c.rate * mat.decayMS))
		if err != nil {
			return sourceOut{}, err
		}
		gain := a.Num("amp") * []float64{.46, .23, .16, .1, .05}[j]
		angle := tau * f / c.rate
		for i := range x {
			x[i] += float64(gain * crmath.Sin(angle*float64(i)))
			gain *= decay
		}
	}
	fade := min(len(x), int(.02*c.rate))
	for i := 0; i < fade; i++ {
		x[len(x)-1-i] *= float64(i) / float64(fade)
	}
	return sourceOut{ch: [][]float64{x}, loopStart: -1, parts: []part{partSine}}, nil
}

func genColored(c *rctx, a opreg.Args) (sourceOut, error) {
	x := make([]float64, c.frames(a.Num("ms")))
	seed := uint32(a.Int("seed")) + 1
	var low, mid, high, brown float64
	for i := range x {
		seed ^= seed << 13
		seed ^= seed >> 17
		seed ^= seed << 5
		v := float64(seed)/2147483648 - 1
		switch a.Str("kind") {
		case "pink":
			low = float64(.99765*low) + float64(.099046*v)
			mid = float64(.963*mid) + float64(.2965164*v)
			high = float64(.57*high) + float64(1.0526913*v)
			v = .38 * (low + mid + high + float64(.1848*v))
		case "brown":
			brown = float64(.997*brown) + float64(.067*v)
			v = brown
		}
		x[i] = a.Num("amp") * v
	}
	return sourceOut{ch: [][]float64{x}, loopStart: -1, parts: []part{partNoise}}, nil
}

func fxADSR(c *rctx, x []float64, a opreg.Args) ([]float64, error) {
	attack, decay, release := a.Num("attack_ms"), a.Num("decay_ms"), a.Num("release_ms")
	sustain := a.Num("sustain")
	scale := c.rate / 1000
	if total := attack + decay + release; total > 0 {
		scale = min(scale, float64(len(x)-1)/total)
	}
	attack *= scale
	decay *= scale
	release *= scale
	for i := range x {
		t := float64(i)
		v := sustain
		switch {
		case t < attack:
			v = t / attack
		case t < attack+decay:
			v = 1 - float64((1-sustain)*((t-attack)/decay))
		}
		if release > 0 {
			v *= min(1., float64(len(x)-1-i)/release)
		}
		x[i] *= v
	}
	return x, nil
}

func fxEQ(c *rctx, x []float64, a opreg.Args) ([]float64, error) {
	if a.Num("hz") >= c.rate/2 {
		return nil, fmt.Errorf("eq: 中心周波数は %g Hz 未満", c.rate/2)
	}
	if a.Num("db") == 0 {
		return x, nil
	}
	gain, err := crmath.Pow(10, a.Num("db")/40)
	if err != nil {
		return nil, err
	}
	w := tau * a.Num("hz") / c.rate
	alpha := crmath.Sin(w) / (2 * a.Num("q"))
	a0 := 1 + alpha/gain
	b0, b1, b2 := (1+float64(alpha*gain))/a0, -2*crmath.Cos(w)/a0, (1-float64(alpha*gain))/a0
	a2 := (1 - alpha/gain) / a0
	var u, v float64
	for i, s := range x {
		y := float64(b0*s) + u
		u = float64(b1*(s-y)) + v
		v = float64(b2*s) - float64(a2*y)
		x[i] = y
	}
	return x, nil
}

func mixCompressor(c *rctx, x sig, a opreg.Args) (sig, error) {
	if a.Num("ratio") == 1 {
		return x, nil
	}
	threshold, err := crmath.Pow(10, a.Num("threshold_db")/20)
	if err != nil {
		return sig{}, err
	}
	attack, err := crmath.Exp(-1000 / (c.rate * a.Num("attack_ms")))
	if err != nil {
		return sig{}, err
	}
	release, err := crmath.Exp(-1000 / (c.rate * a.Num("release_ms")))
	if err != nil {
		return sig{}, err
	}
	exponent := 1 - 1/a.Num("ratio")
	// サンプルごとの多倍長のべき乗を避ける。1 オクターブを 128 分割して補間する。
	const step = 1.0054299011128027
	factor, err := crmath.Pow(1/step, exponent)
	if err != nil {
		return sig{}, err
	}
	var levels, gains [4097]float64
	levels[0], gains[0] = threshold, 1
	for i := 1; i < len(levels); i++ {
		levels[i] = levels[i-1] * step
		gains[i] = gains[i-1] * factor
	}
	gain := 1.
	// 左右を別々に圧縮すると、片側のピークで定位が動く。
	for i := 0; i < x.frames(); i++ {
		peak := 0.
		for _, ch := range x.ch {
			peak = max(peak, math.Abs(ch[i]))
		}
		target := 1.
		if peak > threshold {
			j := sort.SearchFloat64s(levels[:], peak)
			if j == len(levels) {
				target = gains[j-1]
			} else {
				t := (peak - levels[j-1]) / (levels[j] - levels[j-1])
				target = gains[j-1] + float64(t*(gains[j]-gains[j-1]))
			}
		}
		coeff := release
		if target < gain {
			coeff = attack
		}
		gain = target + float64(coeff*(gain-target))
		for _, ch := range x.ch {
			ch[i] *= gain
		}
	}
	return x, nil
}
