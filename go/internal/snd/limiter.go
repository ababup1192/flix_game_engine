package snd

import (
	"math"

	"github.com/ababup1192/flix_game_engine/go/internal/crmath"
	"github.com/ababup1192/flix_game_engine/go/internal/opreg"
)

func init() {
	register(&opDef{Name: "limiter", Machine: "無し", Summary: "左右連動の先読みリミッター。短いピークに向けてゲインを下げ、指定した時間で戻す。サンプル間のピークは後段の normalize で制限する",
		Example: `{"limiter":{"ceiling_db":-4,"lookahead_ms":2,"release_ms":32}}`,
		Params: []opreg.Param{
			{Name: "ceiling_db", Summary: "サンプルピークの上限（dBFS）", Type: opreg.Number, Default: -3., Lo: bound(-36), Hi: bound(0)},
			{Name: "lookahead_ms", Summary: "先読み（ms）", Type: opreg.Number, Default: 2., Lo: bound(.1), Hi: bound(20)},
			{Name: "release_ms", Summary: "ゲインの回復（ms）", Type: opreg.Number, Default: 32., Lo: bound(1), Hi: bound(500)},
		}, Mix: mixLimiter})
}

func mixLimiter(c *rctx, x sig, a opreg.Args) (sig, error) {
	ceiling, err := crmath.Pow(10, a.Num("ceiling_db")/20)
	if err != nil {
		return sig{}, err
	}
	// ゲインの急な変化がクリックにならないよう、ピークの前後をそれぞれ異なる勾配でつなぐ。
	attack := 1 / max(1., c.rate*a.Num("lookahead_ms")/1000)
	release := 1 / max(1., c.rate*a.Num("release_ms")/1000)
	gains := make([]float64, x.frames())
	g := 1.
	for i := len(gains) - 1; i >= 0; i-- {
		peak := ceiling
		for _, ch := range x.ch {
			peak = max(peak, math.Abs(ch[i]))
		}
		g = min(g+attack, ceiling/peak)
		gains[i] = g
	}
	g = 1
	for i, v := range gains {
		g = min(g+release, v)
		for _, ch := range x.ch {
			ch[i] *= g
		}
	}
	return x, nil
}
