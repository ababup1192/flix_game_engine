// Water3d.Internal.Spec — Water3d.Settings から、水の材質の 2 つの木（光を当てる色と、光を当てない透けた底）を組む。
// ゲームからは呼ばない（入口は Water3d.material）。
//
// 長さは Settings の m を meters で場面の長さへ直して読む。SceneDepthDifference は場面の長さ。
pub mod Water3d.Internal.Spec {

    use ShaderDoc.{Axis3, BinOp, Field, Shade, Out, TexChan, UnOp}
    use Water3d.Settings

    def k(x: Float64): Field = Field.Const(x)

    def mul(a: Field, b: Field): Field = Field.Bin({ op = BinOp.Mul, a = a, b = b })

    def add(a: Field, b: Field): Field = Field.Bin({ op = BinOp.Add, a = a, b = b })

    def oneMinus(a: Field): Field = Field.Un({ op = UnOp.OneMinus, of = a })

    /// m（メートル）を場面の長さへ。長さの直しはここだけ（1 m あたりの値は meters(s, 1.0) で割る）。
    pub def meters(s: Settings, m: Float64): Float64 = m * s#unitsPerMeter

    /// unitsPerMeter が 1e-6 未満（0 以下）なら 1e-6 にして、知らせる 1 行を添える（0 で割らない。Doc の読みは 0 以下を断るので、コードで書いた値だけがここへ来る）。
    pub def validLength(s: Settings): (Settings, Option[String]) =
        if (s#unitsPerMeter >= 1.0e-6) (s, None)
        else ({ unitsPerMeter = 1.0e-6 | s }, Some("[water] unitsPerMeter が 1e-6 未満（${s#unitsPerMeter}）。1e-6 にして続けます"))

    /// exp(-x) の近似の分割数。
    /// WhyNot: ShaderDoc に指数の葉を足さない — 水 1 つのために葉を 1 つ増やすと GLSL・WGSL・CPU の 3 つの式と鍵を直す。
    /// (1 + x / n)^-n は n = 64 で x = 1 が 0.8%・x = 2 が 3% の差に収まり、深さで色が抜けていく形は同じ。
    def steps(): Float64 = 64.0

    def pick(c: Color, chan: TexChan): Float64 = match chan {
        case TexChan.R => c#r
        case TexChan.G => c#g
        case _         => c#b
    }

    def keepName(chan: TexChan): String = match chan {
        case TexChan.R => "water_keep_r"
        case TexChan.G => "water_keep_g"
        case _         => "water_keep_b"
    }

    /// 1 つの色の成分が、この画素から奥の面までの水を抜けて残る割合（線形の量）。
    pub def remaining(s: Settings, chan: TexChan): Field =
        let x = mul(Field.SceneDepthDifference({ vertical = false }), k(pick(s#absorption, chan) / meters(s, 1.0)));
        Field.Pow({ of = add(k(1.0), mul(x, k(1.0 / steps()))), p = 0.0 - steps() })

    /// 泡の濃さ（0..1）。岸の泡と波の頂の泡を重ねる（どちらか 1 つならそのまま・両方なら a + b × (1 − a)）。
    // WhyNot: 泡の無い方を 0 の木として足さない — 波の頂の泡を使わない水の材質の木（GLSL の字）を、欄を足す前と同じに保つ。
    def foam(s: Settings): Field = match (shoreFoam(s), crestFoam(s)) {
        case (None, None)       => k(0.0)
        case (Some(a), None)    => a
        case (None, Some(b))    => b
        case (Some(a), Some(b)) => add(a, mul(b, oneMinus(a)))
    }

    /// 泡を崩す雲状の模様（世界の位置 x・z で読み、時刻で流す）。
    def foamPattern(s: Settings): Field =
        let drift = Field.Shift({ dx = Field.Time({ scale = meters(s, 0.03), offset = k(0.0) }), dy = k(0.0),
                                  of = Field.Fbm({ octaves = 3, scale = 7.0 / meters(s, 1.0), seed = 11 }) });
        ShaderDoc.atWorld((Axis3.X, Axis3.Z), drift)

    /// 岸の泡（foamWidth が 0 以下なら None）。縦の深さが foamWidth（m）に浅くなるほど濃く、世界の位置で読んだ雲状の模様で崩す。
    def shoreFoam(s: Settings): Option[Field] =
        if (s#foamWidth <= 0.0) None
        else {
            let shore = oneMinus(Field.Smoothstep({ lo = 0.0, hi = meters(s, s#foamWidth), of = Field.SceneDepthDifference({ vertical = true }) }));
            Some(Field.Smoothstep({ lo = 0.35, hi = 0.6, of = mul(shore, add(k(0.5), mul(k(0.8), foamPattern(s)))) }))
        }

    /// 波の頂の泡（crestFoam が 0 以下か、波を揺らさない水なら None）。頂点を動かした高さ（PositionOffset の Y）÷ amplitude が crestStart から
    /// 1 上がるまでの間でなめらかに濃くなり（山の先ほど濃い）、波の幅ほどの雲状の模様で筋に崩して、一番濃い所で crestFoam になる。
    // WhyNot: 岸の泡と同じ smoothstep(0.35, 0.6) で縁を切らない — 4 本が重なる高い山の面がまとめて 1 色の白い塊になる（山の先の細い泡にならない）。
    // WhyNot: 岸の泡の模様（約 0.14 m の目）で崩さない — 遠くの山では細かすぎて灰色の面に見え、筋にならない。
    def crestFoam(s: Settings): Option[Field] =
        if (s#crestFoam <= 0.0 or not isWavy(s)) None
        else Some(s#waves) |> Option.map(w -> {
            let height = mul(Field.PositionOffset({ axis = Axis3.Y }), k(1.0 / Float64.max(meters(s, w#amplitude), 1.0e-6)));
            let crest = Field.Smoothstep({ lo = s#crestStart, hi = s#crestStart + 1.0, of = height });
            let streaks = Field.Smoothstep({ lo = 0.35, hi = 0.75, of = crestPattern(s, w) });
            mul(k(Float64.min(1.0, s#crestFoam)), mul(crest, add(k(0.3), mul(k(0.7), streaks))))
        })

    /// 波の頂の泡を崩す雲状の模様（一番短い波の幅ほどの目・世界の位置 x・z で読み、岸の泡と同じ速さで流す）。
    def crestPattern(s: Settings, w: Scene3d.Waves): Field =
        let cell = Float64.max(meters(s, w#wavelength) * 0.23 * 0.5, 1.0e-3);
        let drift = Field.Shift({ dx = Field.Time({ scale = meters(s, 0.03), offset = k(0.0) }), dy = k(0.0),
                                  of = Field.Fbm({ octaves = 3, scale = 1.0 / cell, seed = 23 }) });
        ShaderDoc.atWorld((Axis3.X, Axis3.Z), drift)

    /// 板の頂点を波で揺らす水か（waves の amplitude が 0 より大きい）。
    pub def isWavy(s: Settings): Bool = s#waves#amplitude > 0.0

    /// 波 w の長さ（wavelength・amplitude の m）を場面の長さへ直し、速さに √unitsPerMeter を掛けた物（Water3d.material が Scene3d.withWaves へ渡す）。
    pub def wavesInScene(s: Settings, w: Scene3d.Waves): Scene3d.Waves =
        { wavelength = meters(s, w#wavelength), amplitude = meters(s, w#amplitude), speed = w#speed * Num.sqrt(s#unitsPerMeter) | w }

    /// 泡と、色ごとの残る割合を 1 回だけ求める名前つきの場（光を当てる木と透けた底の木が Ref で読む）。
    def bindings(s: Settings): List[(String, Field)] =
        ("water_foam", foam(s)) :: (keepName(TexChan.R), remaining(s, TexChan.R)) :: (keepName(TexChan.G), remaining(s, TexChan.G))
            :: (keepName(TexChan.B), remaining(s, TexChan.B)) :: Nil

    /// 光を当てる色。水そのものの色（深い所ほど deepColor）に岸の泡を重ねる。
    // WhyNot: deepColor に線形の割合 (1 − 残る割合) を画面の値のまま掛ける形を直さない — 効きが 2.2 乗になり、浅い所では底の色が勝つ。この見た目を人が見て良しとしたので式を変えない。
    pub def spec(s: Settings): ShaderDoc.Spec =
        let lit = (chan: TexChan) ->
            Field.Blend({ a = mul(k(pick(s#deepColor, chan)), oneMinus(Field.Ref(keepName(chan)))), b = k(pick(s#foamColor, chan)), by = Field.Ref("water_foam") });
        { name = "water3d", cycleRate = 0.0, bindings = bindings(s),
          out = Out.Fill({ shade = Shade.Rgb({ r = lit(TexChan.R), g = lit(TexChan.G), b = lit(TexChan.B) }), alpha = k(1.0) }) }

    /// 光を当てない色。透けた底の色 × 水を抜けて残る割合 × shallowColor を、線形の量で掛けて画面の値へ戻す。
    /// WhyNot: 透けを画面の値の側で掛けない（absorption / 2.2 の近似にしない）— 暗い底で透けが 1.4〜3.5 倍になり 8 bit で ±10 ずれて、夜の運河に当たる。
    pub def emission(s: Settings): Shade =
        let seen = (chan: TexChan) -> {
            let behind = Field.SceneColor({ chan = chan, refraction = s#refraction, dx = k(0.0), dy = k(0.0) });
            let keep = mul(Field.Ref(keepName(chan)), oneMinus(Field.Ref("water_foam")));
            PostStack.Internal.Passes.toSrgb(mul(mul(PostStack.Internal.Passes.toLinear(behind), keep), k(Texture3d.srgbToLinear(pick(s#shallowColor, chan)))))
        };
        Shade.Rgb({ r = seen(TexChan.R), g = seen(TexChan.G), b = seen(TexChan.B) })
}
