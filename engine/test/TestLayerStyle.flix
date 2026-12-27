// LayerStyle の層の並びと、Text.toLayerDrawables が字へ掛けた結果を固定する。
mod TestLayerStyle {
    use LayerStyle.{Basis, Direction, Ink, Layer, Paint}

    /// 小数 n 桁へ丸める（回転の計算の端数を落とす。-0.0 は 0.0 にする）。
    def roundTo(n: Int32, x: Float64): Float64 =
        let k = Float64.pow({base = 10.0}, Int32.toFloat64(n));
        Float64.round(x * k) / k + 0.0

    def black(): Color = { r = 0.0, g = 0.0, b = 0.0 }

    def red(): Color = { r = 1.0, g = 0.0, b = 0.0 }

    def solid(c: Color): Paint = Paint.Solid({ color = c, alpha = 1.0 })

    def outline(width: Float64): Layer = Layer.Outline({ width = width, paint = solid(black()) })

    def shadow(x: Float64, y: Float64): Layer =
        Layer.Shadow({ offset = { x = x, y = y }, blur = 1.0, spread = 2.0, paint = { color = black(), alpha = 0.5 } })

    def ramp(stops: Int32): Paint =
        Paint.Gradient({ stops = List.range(0, stops) |> List.map(i -> (Int32.toFloat64(i) / 10.0, { color = red(), alpha = 1.0 })),
                         direction = Direction.Vertical, basis = Basis.Line })

    def rowsOf(s: LayerStyle.LayerStyle): List[Vector[Float64]] = List.map(p -> p#row, LayerStyle.passesOf(s))

    def cells(i: Int32, s: LayerStyle.LayerStyle): List[Float64] = List.map(Vector.get(i), rowsOf(s))

    // ── 層の並び ──

    /// 描く順は書いた順（影 → 縁 → 塗り）。
    @Test
    def testPassesKeepWrittenOrder(): Unit \ Assert =
        Assert.assertEq(expected = LayerStyle.kindOuter() :: LayerStyle.kindOuter() :: LayerStyle.kindFill() :: Nil,
            cells(0, LayerStyle.of(shadow(0.0, 2.0) :: outline(3.0) :: Layer.Fill(Paint.Inherit) :: Nil)))

    /// 下の層は、自分より上にある一番太い縁の所で抜く（一番上の縁は形の端で抜く）。
    @Test
    def testLowerLayersAreCutAtWidestUpperOutline(): Unit \ Assert =
        Assert.assertEq(expected = -9.0 :: -5.0 :: 0.0 :: 0.0 :: Nil,
            List.map(v -> v + 0.0, cells(4, LayerStyle.of(shadow(0.0, 2.0) :: outline(9.0) :: outline(5.0) :: Layer.Fill(Paint.Inherit) :: Nil))))

    /// 影は広げた幅とぼかしの分だけ外から立ち上がる。
    @Test
    def testShadowSpreadAndBlurSetEdges(): Unit \ Assert =
        let s = LayerStyle.of(shadow(0.0, 2.0) :: Nil);
        Assert.assertEq(expected = (-3.0 :: Nil, -1.0 :: Nil), (cells(1, s), cells(2, s)))

    /// 外へ出る幅は、ずらした影と縁の大きい方で、scaledFor の倍率が掛かる。
    @Test
    def testOutsetCoversShadowAndScales(): Unit \ Assert =
        let s = LayerStyle.of(shadow(0.0, 4.0) :: outline(5.0) :: Nil);
        Assert.assertEq(expected = (7.0, 14.0), (LayerStyle.outsetOf(s), LayerStyle.outsetOf(LayerStyle.scaledFor(2.0, s))))

    /// 大きさを変えても row は同じ（描き手の表の行が増えない）。
    @Test
    def testScalingKeepsRows(): Unit \ Assert =
        let s = LayerStyle.of(outline(5.0) :: Layer.Fill(ramp(3)) :: Nil);
        Assert.assertEq(expected = List.map(Vector.toList, rowsOf(s)), List.map(Vector.toList, rowsOf(LayerStyle.scaledFor(1.7, s))))

    /// 7 つ目からの段は使わず、印を立てる。
    @Test
    def testTooManyStopsAreMarked(): Unit \ Assert =
        Assert.assertEq(expected = (6.0, Int32.toFloat64(LayerStyle.droppedStops())),
            match rowsOf(LayerStyle.of(Layer.Fill(ramp(8)) :: Nil)) {
                case row :: _ => (Vector.get(11, row), Vector.get(6, row))
                case Nil      => (0.0, 0.0)
            })

    /// 塗りの後に縁を書いた時だけ、縁に印を立てる。
    @Test
    def testOuterAfterFillIsMarked(): Unit \ Assert =
        Assert.assertEq(expected = 0.0 :: Int32.toFloat64(LayerStyle.outerAfterFill()) :: Nil,
            cells(6, LayerStyle.of(Layer.Fill(Paint.Inherit) :: outline(2.0) :: Nil)))

    /// 塗りの代表の色は、段なら平均・塗りが無ければ元の色。
    @Test
    def testFillColorFallsBackToBase(): Unit \ Assert =
        let rgb = (c: Color) -> (c#r, c#g, c#b);
        let base = { r = 0.25, g = 0.5, b = 0.75 };
        Assert.assertEq(expected = ((0.25, 0.5, 0.75), (1.0, 0.0, 0.0)),
            (rgb(LayerStyle.fillColorOf(base, LayerStyle.of(outline(2.0) :: Nil))), rgb(LayerStyle.fillColorOf(base, LayerStyle.of(Layer.Fill(ramp(3)) :: Nil)))))

    /// 塗りを替えると、縁と影は同じ段のまま、塗りだけが元の色を継ぐ 1 枚になる。
    @Test
    def testWithFillReplacesEveryFillWithOne(): Unit \ Assert =
        let before = LayerStyle.of(shadow(0.0, 4.0) :: outline(2.0) :: Layer.Fill(ramp(3)) :: Layer.Fill(solid(red())) :: Nil);
        let expected = LayerStyle.of(shadow(0.0, 4.0) :: outline(2.0) :: Layer.Fill(Paint.Inherit) :: Nil);
        Assert.assertEq(expected = rowsOf(expected), rowsOf(LayerStyle.withFill(Paint.Inherit, before)))

    /// 替えた塗りの色が、塗りの代表の色になる。
    @Test
    def testWithFillSetsFillColor(): Unit \ Assert =
        let c = LayerStyle.fillColorOf(black(), LayerStyle.withFill(solid(red()), LayerStyle.shadowed()));
        Assert.assertEq(expected = (1.0, 0.0, 0.0), (c#r, c#g, c#b))

    /// 塗りの無い形（中抜き）は、塗りを替えても中抜きのまま。
    @Test
    def testWithFillKeepsHollow(): Unit \ Assert =
        Assert.assertEq(expected = 1, List.length(LayerStyle.passesOf(LayerStyle.withFill(solid(red()), LayerStyle.of(outline(2.0) :: Nil)))))

    /// 大きさの倍率は塗りを替えても残る。
    @Test
    def testWithFillKeepsScale(): Unit \ Assert =
        Assert.assertEq(expected = 0.5,
            LayerStyle.scaleOf(LayerStyle.withFill(Paint.Inherit, LayerStyle.scaledFor(0.5, LayerStyle.shadowed()))))

    /// 分けた 2 つを続けて描くと、分ける前と同じ段が同じ順に並ぶ（Fill より上の縁が抜く幅も残る）。
    @Test
    def testSplitAtFillKeepsEveryRow(): Unit \ Assert =
        let s = LayerStyle.of(shadow(0.0, 4.0) :: outline(2.0) :: Layer.Fill(Paint.Inherit) :: outline(5.0) :: Nil);
        let parts = LayerStyle.splitAtFill(s);
        Assert.assertEq(expected = rowsOf(s), rowsOf(parts#outer) ::: rowsOf(parts#fill))

    /// 手前の側に塗りは入らない。
    @Test
    def testSplitAtFillPutsOnlyOuterLayersFirst(): Unit \ Assert =
        let parts = LayerStyle.splitAtFill(LayerStyle.of(shadow(0.0, 4.0) :: outline(2.0) :: Layer.Fill(Paint.Inherit) :: Nil));
        Assert.assertEq(expected = LayerStyle.kindOuter() :: LayerStyle.kindOuter() :: Nil, cells(0, parts#outer))

    /// 塗りの無い形（中抜き）は、塗りの側が何も描かない。
    @Test
    def testSplitAtFillOfHollowHasNoFill(): Unit \ Assert =
        Assert.assertEq(expected = 0, List.length(layered(LayerStyle.splitAtFill(LayerStyle.of(outline(2.0) :: Nil))#fill, "A")))

    /// 塗りだけの形は、手前の側が空になる。
    @Test
    def testSplitAtFillOfPlainFillHasNoOuter(): Unit \ Assert =
        Assert.assertEq(expected = 0, List.length(LayerStyle.passesOf(LayerStyle.splitAtFill(LayerStyle.of(Layer.Fill(Paint.Inherit) :: Nil))#outer)))

    /// 大きさの倍率は、分けた両方に残る。
    @Test
    def testSplitAtFillKeepsScale(): Unit \ Assert =
        let parts = LayerStyle.splitAtFill(LayerStyle.scaledFor(0.5, LayerStyle.shadowed()));
        Assert.assertEq(expected = (0.5, 0.5), (LayerStyle.scaleOf(parts#outer), LayerStyle.scaleOf(parts#fill)))

    /// 塗りより上に書いた縁は、塗りを替えても上に残る。
    @Test
    def testWithFillKeepsOutlineAboveFill(): Unit \ Assert =
        let before = LayerStyle.of(Layer.Fill(ramp(3)) :: outline(2.0) :: Nil);
        let expected = LayerStyle.of(Layer.Fill(Paint.Inherit) :: outline(2.0) :: Nil);
        Assert.assertEq(expected = rowsOf(expected), rowsOf(LayerStyle.withFill(Paint.Inherit, before)))

    // ── 字へ掛ける ──

    /// 1 字 20 × 20 px（fontSize 10 で生成した 10 × 10・外側 2 px）の書体。uv は 1 字 0.1 で、アトラスには 4 倍の大きさで載っている。
    def atlas(): FontAtlas =
        let gm = i -> ({ xOff = 0.0, yOff = -8.0, glyphW = 10.0, glyphH = 10.0, advance = 8.0,
                         s0 = 0.1 * i, t0 = 0.0, s1 = 0.1 * i + 0.1, t1 = 0.1 }: TextLayout.GlyphMetrics);
        { textureName = "font_test", fontSize = 10.0, textureSize = 400.0, ascent = 8.0, descent = 2.0, lineGap = 0.0, effectRange = 0.2,
          glyphs = Map#{65 => gm(0.0), 66 => gm(1.0)} }

    def label(text: String): Text =
        Text.make(text, atlas(), 20.0)

    def layered(style: LayerStyle.LayerStyle, text: String): List[DrawCmd.Drawable] =
        Text.toLayerDrawables({ style = style, alpha = 1.0, rotation = 0.0 }, label(text), { x = 100.0, y = 50.0 })

    /// 層ごとに文字列の全部の字を描いてから次の層へ進む（隣の字の縁が塗りに被らない）。
    @Test
    def testLayersCoverWholeStringBeforeNext(): Unit \ Assert =
        let kinds = layered(LayerStyle.outlined(red(), 2.0), "AB")
            |> List.map(d -> match DrawCmd.layerOf(d) {
                case DrawCmd.LayerRef.GlyphLayer(g, x, _) => (Vector.get(0, g#row), x)
                case DrawCmd.LayerRef.NoLayer             => (-1.0, 0.0)
            });
        Assert.assertEq(expected = (1.0, 0.0) :: (1.0, 16.0) :: (0.0, 0.0) :: (0.0, 16.0) :: Nil, kinds)

    /// 塗りだけの字は、飾らない字と同じ場所・同じ大きさ・同じ絵の所。
    @Test
    def testFillSitsOnPlainGlyphs(): Unit \ Assert =
        let placed = ds -> ds |> List.map(d -> {
            let s = DrawCmd.toSpec(d);
            (s#position#x, s#position#y, s#scale#x, s#uvOffset#x)
        });
        Assert.assertEq(expected = placed(Text.toDrawables(label("AB"), { x = 100.0, y = 50.0 })),
            placed(layered(LayerStyle.of(Layer.Fill(Paint.Inherit) :: Nil), "AB")))

    /// uv 1.0 の px は、アトラスの大きさでなく字の四角と uv の比で決まる（字 20px が uv 0.1 → 200px）。
    @Test
    def testPxPerUvFollowsGlyphCell(): Unit \ Assert =
        Assert.assertEq(expected = Some(200.0),
            layered(LayerStyle.of(Layer.Fill(Paint.Inherit) :: Nil), "A") |> List.head |> Option.flatMap(d -> match DrawCmd.layerOf(d) {
                case DrawCmd.LayerRef.GlyphLayer(g, _, _) => Some(roundTo(3, g#pxPerUv))
                case DrawCmd.LayerRef.NoLayer             => None
            }))

    /// 1/4 回した字の影も画面の下へ落ちる。
    @Test
    def testShadowOffsetStaysInScreenSpace(): Unit \ Assert =
        let ds = Text.toLayerDrawables({ style = LayerStyle.of(shadow(0.0, 4.0) :: Layer.Fill(Paint.Inherit) :: Nil), alpha = 1.0, rotation = Num.tau() / 4.0 },
                                       label("A"), { x = 0.0, y = 0.0 });
        let at = ds |> List.map(d -> { let p = DrawCmd.toSpec(d)#position; (p#x, p#y) });
        match at {
            case (sx, sy) :: (fx, fy) :: Nil => Assert.assertEq(expected = (0.0, 4.0), (roundTo(6, sx - fx) + 0.0, roundTo(6, sy - fy)))
            case _                           => Assert.fail("影と塗りの 2 体ではない")
        }

    /// 全体の濃さは層の濃さに掛かる。
    @Test
    def testAlphaMultipliesLayerAlpha(): Unit \ Assert =
        let ds = Text.toLayerDrawables({ style = LayerStyle.of(shadow(0.0, 1.0) :: Layer.Fill(Paint.Inherit) :: Nil), alpha = 0.5, rotation = 0.0 },
                                       label("A"), { x = 0.0, y = 0.0 });
        Assert.assertEq(expected = 0.25 :: 0.5 :: Nil, List.map(d -> DrawCmd.toSpec(d)#alpha, ds))

    /// 大きさ 0 まで縮めた字は何も描かない。
    @Test
    def testZeroScaleDrawsNothing(): Unit \ Assert =
        Assert.assertEq(expected = 0, List.length(layered(LayerStyle.scaledFor(0.0, LayerStyle.shadowed()), "AB")))

    /// 回した字で上の層を抜く位置は、影のずれを字の向きへ戻した物。
    @Test
    def testCutOffsetTurnsBackIntoGlyphSpace(): Unit \ Assert =
        let ds = Text.toLayerDrawables({ style = LayerStyle.of(shadow(0.0, 4.0) :: Nil), alpha = 1.0, rotation = Num.tau() / 4.0 },
                                       label("A"), { x = 0.0, y = 0.0 });
        Assert.assertEq(expected = Some((4.0, 0.0)), List.head(ds) |> Option.flatMap(d -> match DrawCmd.layerOf(d) {
            case DrawCmd.LayerRef.GlyphLayer(g, _, _) => Some((roundTo(6, g#cut#x), roundTo(6, g#cut#y)))
            case DrawCmd.LayerRef.NoLayer             => None
        }))
}
