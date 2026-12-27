// LayerStyle — 1 つの形に掛ける層（影・光・縁・塗り）の並び。書いた順に下から重なる。
// 形に掛けるのは Render.styled。ここは層の型と、描き手へ渡す数の並び（row）への組み立てだけを持つ。
// row の並びを読むのは 2D の sprite のシェーダー（render_gl の RenderShader・WebGpuShader）と SoftRaster。位置はこのファイルの *At が決める。
// 長さはどれも、形と同じ px。scaledFor で伸ばした分は scale に持ち、row は変えない。
pub mod LayerStyle {

    /// 色と濃さ。
    pub type alias Rgba = { color = Color, alpha = Float64 }

    /// 色の段。stops は (0..1 の位置, 色) を小さい順に 2〜6 個（7 個目からは使わない）。
    pub type alias Ramp = { stops = List[(Float64, Rgba)], direction = Direction, basis = Basis }

    /// 色の段が進む向き。Angle は回転数（1 周 = 1.0・0 = 左から右・0.25 = 上から下）。
    pub enum Direction with Eq, ToString {
        case Vertical
        case Horizontal
        case Angle(Float64)
    }

    /// 色の段の 0 と 1 をどこに置くか。
    pub enum Basis {
        /// 1 行の箱（字の送りの幅 × 行の高さ）。
        case Line
        /// 数字と大文字の見える高さ（横は行の箱）。
        case GlyphHeight
        /// 文字列全体の箱。
        case Bounds
        /// 渡した矩形（置き場所からの相対 px）。
        case Fixed(Rect2.Rect2)
    }

    /// 塗り方。Inherit = 掛ける相手が元から持つ色。
    pub enum Paint {
        case Inherit
        case Solid(Rgba)
        case Gradient(Ramp)
    }

    /// 層 1 つ。Shadow・OuterGlow・Outline は形の外側に出る。Outline の width は、前の縁からでなく形の端から測る。
    pub enum Layer {
        case Shadow({ offset = Vec2.Vec2, blur = Float64, spread = Float64, paint = Rgba })
        case OuterGlow({ size = Float64, paint = Rgba, blend = DrawCmd.BlendMode })
        case Outline({ width = Float64, paint = Paint })
        case Fill(Paint)
    }

    /// 描く 1 回ぶん。offset は回した後の画面の向きのずれ。
    pub type alias Pass = { row = Vector[Float64], offset = Vec2.Vec2, ink = Ink, blend = DrawCmd.BlendMode }

    /// 1 回ぶんの色の出どころ。Ramp = 色は row の段が持つ。
    pub enum Ink {
        case Base
        case Flat(Rgba)
        case Ramp
    }

    enum StyleData { case StyleData({ layers = List[Layer], passes = List[Pass], scale = Float64 }) }

    /// 層の並び（構築子は of・outlined・shadowed だけ）。
    pub type alias LayerStyle = StyleData

    /// 層を下から順に並べて作る。外側の層（影・光・縁）は Fill より前に書く。
    /// Fill を書かないと中の抜けた形になる。同じ種類を何枚書いてもよい。
    pub def of(layers: List[Layer]): LayerStyle =
        StyleData.StyleData({ layers = layers, passes = buildPasses(layers), scale = 1.0 })

    /// 元の色の塗りに、縁を 1 本。
    pub def outlined(line: Color, width: Float64): LayerStyle =
        of(Layer.Outline({ width = width, paint = Paint.Solid({ color = line, alpha = 1.0 }) })
            :: Layer.Fill(Paint.Inherit) :: Nil)

    /// 元の色の塗りに、下へ落ちる影と、形を囲む薄い暗がり。絵や明るい地の上でも字が読めるようにする既定。
    pub def shadowed(): LayerStyle =
        let ink = { r = 0.0, g = 0.0, b = 0.0 };
        of(Layer.OuterGlow({ size = 3.0, paint = { color = ink, alpha = 0.45 }, blend = DrawCmd.BlendMode.Normal })
            :: Layer.Shadow({ offset = { x = 0.0, y = 1.5 }, blur = 1.0, spread = 0.0, paint = { color = ink, alpha = 0.7 } })
            :: Layer.Fill(Paint.Inherit) :: Nil)

    /// 太さ・ぼかし・ずらしを ratio 倍する（字の大きさと一緒に伸ばす時）。
    pub def scaledFor(ratio: Float64, s: LayerStyle): LayerStyle =
        let StyleData.StyleData(r) = s;
        StyleData.StyleData({ scale = r#scale * ratio | r })

    /// 形の外へ出る幅（一番外の層・ずらした分を含む）。
    pub def outsetOf(s: LayerStyle): Float64 =
        let StyleData.StyleData(r) = s;
        r#scale * List.foldLeft((acc, layer) -> Float64.max(acc, layerOutset(layer)), 0.0, r#layers)

    /// 枠に触れてはいけない物が形の外へ出る、辺ごとの幅: 縁と光は全部・影はずらしと広げた分まで（ぼかしの裾は数えない）。
    pub def outsetsOf(s: LayerStyle): { left = Float64, top = Float64, right = Float64, bottom = Float64 } =
        let StyleData.StyleData(r) = s;
        let (l, t, rt, b) = List.foldLeft((acc, layer) -> {
            let (l, t, rt, b) = acc;
            let (l2, t2, r2, b2) = match layer {
                case Layer.Shadow(o) => (o#spread - o#offset#x, o#spread - o#offset#y, o#spread + o#offset#x, o#spread + o#offset#y)
                case Layer.OuterGlow(o) => (o#size, o#size, o#size, o#size)
                case Layer.Outline(o) => (o#width, o#width, o#width, o#width)
                case Layer.Fill(_) => (0.0, 0.0, 0.0, 0.0)
            };
            (Float64.max(l, l2), Float64.max(t, t2), Float64.max(rt, r2), Float64.max(b, b2))
        }, (0.0, 0.0, 0.0, 0.0), r#layers);
        { left = l * r#scale, top = t * r#scale, right = rt * r#scale, bottom = b * r#scale }

    /// 塗りの代表の色（読みやすさの検査が見る）。base は掛ける相手の元の色。色の段は平均。
    pub def fillColorOf(base: Color, s: LayerStyle): Color =
        let StyleData.StyleData(r) = s;
        r#layers |> List.foldLeft((acc, layer) -> match layer {
            case Layer.Fill(Paint.Inherit)     => base
            case Layer.Fill(Paint.Solid(c))    => c#color
            case Layer.Fill(Paint.Gradient(g)) => averageOf(base, g#stops)
            case Layer.Shadow(_)               => acc
            case Layer.OuterGlow(_)            => acc
            case Layer.Outline(_)              => acc
        }, base)

    /// 全部の層の色を f で写す（濃さ・太さはそのまま）。Inherit は掛ける相手の色なので触らない。
    pub def mapColors(f: Color -> Color, s: LayerStyle): LayerStyle =
        let StyleData.StyleData(r) = s;
        let inkOf = (c: Rgba) -> ({ color = f(c#color) | c }: Rgba);
        let paintOf = paint -> match paint {
            case Paint.Inherit     => Paint.Inherit
            case Paint.Solid(c)    => Paint.Solid(inkOf(c))
            case Paint.Gradient(g) => Paint.Gradient({ stops = List.map(stop -> (fst(stop), inkOf(snd(stop))), g#stops) | g })
        };
        let layers = r#layers |> List.map(layer -> match layer {
            case Layer.Shadow(o)    => Layer.Shadow({ paint = inkOf(o#paint) | o })
            case Layer.OuterGlow(o) => Layer.OuterGlow({ paint = inkOf(o#paint) | o })
            case Layer.Outline(o)   => Layer.Outline({ paint = paintOf(o#paint) | o })
            case Layer.Fill(paint)  => Layer.Fill(paintOf(paint))
        });
        StyleData.StyleData({ layers = layers, passes = buildPasses(layers), scale = r#scale })

    /// 塗りを paint に替える（影・光・縁はそのまま）。Fill が何枚あっても 1 枚になる。Fill の無い形（中抜き）は変えない。
    pub def withFill(paint: Paint, s: LayerStyle): LayerStyle =
        let StyleData.StyleData(r) = s;
        let (reversed, _) = r#layers |> List.foldLeft((acc, layer) -> {
            let (kept, isFilled) = acc;
            match layer {
                case Layer.Fill(_)      => if (isFilled) (kept, true) else (Layer.Fill(paint) :: kept, true)
                case Layer.Shadow(_)    => (layer :: kept, isFilled)
                case Layer.OuterGlow(_) => (layer :: kept, isFilled)
                case Layer.Outline(_)   => (layer :: kept, isFilled)
            }
        }, (Nil, false));
        let layers = List.reverse(reversed);
        StyleData.StyleData({ layers = layers, passes = buildPasses(layers), scale = r#scale })

    /// 最初の Fill の手前（影・光・縁）と、そこから上に分ける。何行かの字で、縁を全部の行に敷いてから塗る時に使う。
    /// Fill の無い形（中抜き）は全部 outer に入り、fill は何も描かない。
    // WhyNot: 分けた層から of で作り直さない — 縁は上の縁の太さだけ内側を抜いてあり、作り直すとその抜きが消える。
    pub def splitAtFill(s: LayerStyle): { outer = LayerStyle, fill = LayerStyle } =
        let StyleData.StyleData(r) = s;
        let isOuter = layer -> match layer {
            case Layer.Fill(_)      => false
            case Layer.Shadow(_)    => true
            case Layer.OuterGlow(_) => true
            case Layer.Outline(_)   => true
        };
        let n = List.length(List.takeWhile(isOuter, r#layers));
        { outer = StyleData.StyleData({ layers = List.take(n, r#layers), passes = List.take(n, r#passes) | r }),
          fill = StyleData.StyleData({ layers = List.drop(n, r#layers), passes = List.drop(n, r#passes) | r }) }

    /// 描く順の 1 回ぶんの列（engine の描き手だけが読む）。
    pub def passesOf(s: LayerStyle): List[Pass] =
        let StyleData.StyleData(r) = s;
        r#passes

    /// row の長さ 1.0 が何 px か（engine の描き手だけが読む）。
    pub def scaleOf(s: LayerStyle): Float64 =
        let StyleData.StyleData(r) = s;
        r#scale

    def averageOf(base: Color, stops: List[(Float64, Rgba)]): Color =
        let n = Int32.toFloat64(List.length(stops));
        if (n == 0.0) base
        else stops |> List.foldLeft((acc: Color, stop) -> {
            let c = snd(stop)#color;
            { r = acc#r + c#r / n, g = acc#g + c#g / n, b = acc#b + c#b / n }
        }, { r = 0.0, g = 0.0, b = 0.0 })

    def layerOutset(layer: Layer): Float64 = match layer {
        case Layer.Shadow(o)    => o#blur + o#spread + Float64.max(Float64.abs(o#offset#x), Float64.abs(o#offset#y))
        case Layer.OuterGlow(o) => o#size
        case Layer.Outline(o)   => o#width
        case Layer.Fill(_)      => 0.0
    }

    // ── row の並び ─────────────────────────────────────────────
    // 4 つで 1 texel。texel 0 = (種類, 立ち上がりの始まり, 終わり, 曲がり方)・texel 1 = (抜く端, 色の段の texel, 使わなかった物の印, 空き)・
    // 色の段は texel 2 から rampTexels() 個 = (向き x, 向き y, 基準, 段の数)・固定の矩形・位置 4 つ・位置 2 つと空き・色 6 つ。
    // 距離は形の端が 0・内側が正。

    pub def kindFill(): Float64 = 0.0
    pub def kindOuter(): Float64 = 1.0

    /// 色の段の数の上限。
    pub def maxStops(): Int32 = 6

    /// 1 行の texel の数の上限（描き手の表の幅）。
    pub def rowTexels(): Int32 = 64

    def rampAt(): Float64 = 2.0

    /// 使わなかった物の印（足し合わせる）。色の段が多すぎる・外側の層が Fill の後にある。
    pub def droppedStops(): Int32 = 1
    pub def outerAfterFill(): Int32 = 2

    def buildPasses(layers: List[Layer]): List[Pass] =
        let (passes, _) = List.foldRight((layer, acc) -> {
            let (done, widest) = acc;
            let cut = 0.0 - widest;
            match layer {
                case Layer.Shadow(o) =>
                    (outerPass(0.0 - o#spread - o#blur, 0.0 - o#spread + o#blur, 0.0, cut, o#offset, Paint.Solid(o#paint), DrawCmd.BlendMode.Normal) :: done, widest)
                case Layer.OuterGlow(o) =>
                    (outerPass(0.0 - o#size, 0.0, 1.0, cut, Vec2.zero(), Paint.Solid(o#paint), o#blend) :: done, widest)
                case Layer.Outline(o) =>
                    (outerPass(0.0 - o#width, 0.0 - o#width, 0.0, cut, Vec2.zero(), o#paint, DrawCmd.BlendMode.Normal) :: done, Float64.max(widest, o#width))
                case Layer.Fill(paint) =>
                    let (ink, ramp, dropped) = inkOf(paint);
                    ({ row = Vector#{ kindFill(), 0.0, 0.0, 0.0, 0.0, if (List.isEmpty(ramp)) 0.0 else rampAt(), Int32.toFloat64(dropped), 0.0 }
                               `Vector.append` List.toVector(ramp),
                       offset = Vec2.zero(), ink = ink, blend = DrawCmd.BlendMode.Normal } :: done, widest)
            }
        }, (Nil, 0.0), layers);
        markOuterAfterFill(passes)

    def outerPass(lo: Float64, hi: Float64, curve: Float64, cut: Float64, offset: Vec2.Vec2, paint: Paint, blend: DrawCmd.BlendMode): Pass =
        let (ink, ramp, dropped) = inkOf(paint);
        { row = Vector#{ kindOuter(), lo, hi, curve, cut, if (List.isEmpty(ramp)) 0.0 else rampAt(), Int32.toFloat64(dropped), 0.0 }
                    `Vector.append` List.toVector(ramp),
          offset = offset, ink = ink, blend = blend }

    /// Fill より後にある外側の層の印を立てる（描く順は書いた順のまま）。
    def markOuterAfterFill(passes: List[Pass]): List[Pass] =
        let (_, marked) = passes |> List.foldLeft((acc, pass) -> {
            let (afterFill, done) = acc;
            let outer = Vector.get(0, pass#row) == kindOuter();
            if (outer and afterFill)
                (afterFill, { row = Vector.mapWithIndex((i, v) -> if (i == 6) v + Int32.toFloat64(outerAfterFill()) else v, pass#row) | pass } :: done)
            else (afterFill or not outer, pass :: done)
        }, (false, Nil));
        List.reverse(marked)

    /// 塗り方を (色の出どころ, 色の段の数の並び, 使わなかった物の印) へ。
    def inkOf(paint: Paint): (Ink, List[Float64], Int32) = match paint {
        case Paint.Inherit      => (Ink.Base, Nil, 0)
        case Paint.Solid(c)     => (Ink.Flat(c), Nil, 0)
        case Paint.Gradient(g)  => match g#stops {
            case Nil           => (Ink.Base, Nil, 0)
            case (_, c) :: Nil => (Ink.Flat(c), Nil, 0)
            case stops         =>
                let used = List.take(maxStops(), stops);
                (Ink.Ramp, rampNumbers(used, g), if (List.length(stops) > maxStops()) droppedStops() else 0)
        }
    }

    def rampNumbers(stops: List[(Float64, Rgba)], g: Ramp): List[Float64] =
        let (dx, dy) = match g#direction {
            case Direction.Vertical   => (0.0, 1.0)
            case Direction.Horizontal => (1.0, 0.0)
            case Direction.Angle(t)   => (Num.cos(Num.tau() * t), Num.sin(Num.tau() * t))
        };
        let (basis, fixed) = match g#basis {
            case Basis.Line        => (0.0, 0.0 :: 0.0 :: 0.0 :: 0.0 :: Nil)
            case Basis.GlyphHeight => (1.0, 0.0 :: 0.0 :: 0.0 :: 0.0 :: Nil)
            case Basis.Bounds      => (2.0, 0.0 :: 0.0 :: 0.0 :: 0.0 :: Nil)
            case Basis.Fixed(r)    => (3.0, r#position#x :: r#position#y :: r#size#x :: r#size#y :: Nil)
        };
        let n = List.length(stops);
        let positions = List.append(List.map(fst, stops), List.repeat(8 - n, 1.0));
        let colors = stops |> List.flatMap(stop -> {
            let c = snd(stop);
            c#color#r :: c#color#g :: c#color#b :: c#alpha :: Nil
        });
        List.append(dx :: dy :: basis :: Int32.toFloat64(n) :: Nil, List.append(fixed, List.append(positions, colors)))
}
