// Water3d.Internal.Spec — Water3d.Settings から、水の材質の 2 つの木（光を当てる色と、光を当てない透けた底）を組む。
// ゲームからは呼ばない（入口は Water3d.material）。
//
// 長さは Settings の m を場面の長さへ直して読む（SceneDepthDifference は場面の長さ）。直す所は unitsPerMeter を使う 2 か所だけ。
pub mod Water3d.Internal.Spec {

    use ShaderDoc.{Axis3, BinOp, Field, Shade, Out, TexChan, UnOp}
    use Water3d.Settings

    def k(x: Float64): Field = Field.Const(x)

    def mul(a: Field, b: Field): Field = Field.Bin({ op = BinOp.Mul, a = a, b = b })

    def add(a: Field, b: Field): Field = Field.Bin({ op = BinOp.Add, a = a, b = b })

    def oneMinus(a: Field): Field = Field.Un({ op = UnOp.OneMinus, of = a })

    /// exp(-x) の近似の分割数。
    /// WhyNot: ShaderDoc に指数の葉を足さない — 水 1 つのために葉を 1 つ増やすと GLSL・WGSL・CPU の 3 つの式と鍵を直す。
    /// (1 + x / n)^-n は n = 64 で x = 1 が 0.8%・x = 2 が 3% の差に収まり、深さで色が抜けていく形は同じ。
    def steps(): Float64 = 64.0

    def pick(c: Color, chan: TexChan): Float64 = match chan {
        case TexChan.R => c#r
        case TexChan.G => c#g
        case _         => c#b
    }

    /// 1 つの色の成分が、この画素から奥の面までの水を抜けて残る割合（線形の量）。
    def remaining(s: Settings, chan: TexChan): Field =
        let x = mul(Field.SceneDepthDifference({ vertical = false }), k(pick(s#absorption, chan) / s#unitsPerMeter));
        Field.Pow({ of = add(k(1.0), mul(x, k(1.0 / steps()))), p = 0.0 - steps() })

    /// 岸の泡の濃さ（0..1）。縦の深さが foamWidth（m）に浅くなるほど濃く、世界の位置で読んだ雲状の模様で崩す。
    def foam(s: Settings): Field =
        if (s#foamWidth <= 0.0) k(0.0)
        else {
            let shore = oneMinus(Field.Smoothstep({ lo = 0.0, hi = s#foamWidth, of = mul(Field.SceneDepthDifference({ vertical = true }), k(1.0 / s#unitsPerMeter)) }));
            let drift = Field.Shift({ dx = Field.Time({ scale = 0.03, offset = k(0.0) }), dy = k(0.0), of = Field.Fbm({ octaves = 3, scale = 7.0, seed = 11 }) });
            let pattern = ShaderDoc.atWorld((Axis3.X, Axis3.Z), drift);
            Field.Smoothstep({ lo = 0.35, hi = 0.6, of = mul(shore, add(k(0.5), mul(k(0.8), pattern))) })
        }

    /// 光を当てる色。水そのものの色（深い所ほど deepColor）に岸の泡を重ねる。
    pub def spec(s: Settings): ShaderDoc.Spec =
        let lit = (chan: TexChan) ->
            Field.Blend({ a = mul(k(pick(s#deepColor, chan)), oneMinus(remaining(s, chan))), b = k(pick(s#foamColor, chan)), by = foam(s) });
        { name = "water3d", cycleRate = 0.0, bindings = Nil,
          out = Out.Fill({ shade = Shade.Rgb({ r = lit(TexChan.R), g = lit(TexChan.G), b = lit(TexChan.B) }), alpha = k(1.0) }) }

    /// 光を当てない色。透けた底の色 × 水を抜けて残る割合 × shallowColor を、線形の量で掛けて画面の値へ戻す。
    /// WhyNot: 透けを画面の値の側で掛けない（absorption / 2.2 の近似にしない）— 暗い底で透けが 1.4〜3.5 倍になり 8 bit で ±10 ずれて、夜の運河に当たる。
    pub def emission(s: Settings): Shade =
        let seen = (chan: TexChan) -> {
            let behind = Field.SceneColor({ chan = chan, refraction = s#refraction, dx = k(0.0), dy = k(0.0) });
            let keep = mul(remaining(s, chan), oneMinus(foam(s)));
            PostStack.Internal.Passes.toSrgb(mul(mul(PostStack.Internal.Passes.toLinear(behind), keep), k(Texture3d.srgbToLinear(pick(s#shallowColor, chan)))))
        };
        Shade.Rgb({ r = seen(TexChan.R), g = seen(TexChan.G), b = seen(TexChan.B) })
}
