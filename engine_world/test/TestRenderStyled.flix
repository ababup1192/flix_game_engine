// Render.styled — 文字に層を重ねた物が、ほかの修飾（濃さ・倍率・傾き・切り抜き）を受け、z と文字の欄を保つこと。
mod TestRenderStyled {
    use LayerStyle.{Layer, Paint}

    def black(): Color = { r = 0.0, g = 0.0, b = 0.0 }

    def atlas(): FontAtlas =
        let metrics = ({ xOff = 0.0, yOff = -8.0, glyphW = 10.0, glyphH = 10.0, advance = 10.0, s0 = 0.0, t0 = 0.0, s1 = 0.5, t1 = 0.5 }: TextLayout.GlyphMetrics);
        ({ textureName = "font_test", fontSize = 10.0, textureSize = 20.0, ascent = 8.0, descent = 2.0, lineGap = 0.0, effectRange = 0.3,
           glyphs = Map#{65 => metrics} }: FontAtlas)

    def label(): Render.Item =
        let placed = TextDraw.left({ text = "A", atlas = atlas(), size = 10.0, color = { r = 1.0, g = 1.0, b = 1.0 }, z = 7, x = 0.0, y = 0.0 });
        placed#item

    def outlined(): Render.Item = label() |> Render.styled(LayerStyle.outlined(black(), 2.0))

    def drawnAt(at: Vec2.Vec2, item: Render.Item): List[DrawCmd.DrawableSpec] =
        fst(Render.draw({ at = at, item = item } :: Nil)) |> List.map(DrawCmd.toSpec)

    def drawn(item: Render.Item): List[DrawCmd.DrawableSpec] = drawnAt({ x = 30.0, y = 40.0 }, item)

    /// 縁と塗りの 2 体になり、どちらも元の文字の z に居る。
    @Test
    def testStyledTextDrawsEachLayerAtTextZ(): Unit \ Assert =
        Assert.assertEq(expected = 7 :: 7 :: Nil, drawn(outlined()) |> List.map(d -> d#zIndex))

    /// 2 回掛けると後の物に替わる（足し合わさらない）。
    @Test
    def testStylingTwiceReplaces(): Unit \ Assert =
        Assert.assertEq(expected = 1, drawn(outlined() |> Render.styled(LayerStyle.of(Layer.Fill(Paint.Inherit) :: Nil))) |> List.length)

    /// 文字でない物は素通し。
    @Test
    def testNonTextPassesThrough(): Unit \ Assert =
        let box = RawDraw.box({ x = 10.0, y = 10.0 }, black(), 1);
        Assert.assertEq(expected = drawn(box) |> List.length, drawn(Render.styled(LayerStyle.shadowed(), box)) |> List.length)

    /// fade は全部の層に掛かる。
    @Test
    def testFadeAppliesToEveryLayer(): Unit \ Assert =
        Assert.assertEq(expected = 0.5 :: 0.5 :: Nil, drawn(Render.fade(0.5, outlined())) |> List.map(d -> d#alpha))

    /// 切り抜きは全部の層に刻まれる。
    @Test
    def testClipStampsEveryLayer(): Unit \ Assert =
        let area = { position = { x = 0.0, y = 0.0 }, size = { x = 5.0, y = 5.0 } };
        Assert.assertEq(expected = true, drawn(Render.clipped(area, outlined())) |> List.forAll(d -> not Option.isEmpty(d#clip)))

    /// scaledAllAround は縁の太さも伸ばす（字と縁の比が変わらない）。
    @Test
    def testScalingStretchesOutline(): Unit \ Assert =
        let outsetIn = item -> match item {
            case Render.Item.Styled(s) => LayerStyle.outsetOf(s#style)
            case _                     => 0.0
        };
        let placed = Render.scaledAllAround(3.0, { x = 0.0, y = 0.0 }, { at = { x = 0.0, y = 0.0 }, item = outlined() } :: Nil);
        Assert.assertEq(expected = 6.0 :: Nil, placed |> List.map(p -> outsetIn(p#item)))

    /// アトラスに無い字は、飾っても知らせに出る（描画部が作って足す）。
    @Test
    def testMissingGlyphsSeeStyledText(): Unit \ Assert =
        let placed = TextDraw.left({ text = "AZ", atlas = atlas(), size = 10.0, color = black(), z = 0, x = 0.0, y = 0.0 });
        Assert.assertEq(expected = Map#{"font_test" => Set#{90}},
            Render.missingGlyphs({ item = Render.styled(LayerStyle.shadowed(), placed#item) | placed } :: Nil))

    /// 影絵は全部の層を黒にする。
    @Test
    def testSilhouettePaintsEveryLayerBlack(): Unit \ Assert =
        let white = { r = 1.0, g = 1.0, b = 1.0 };
        let shape = label() |> Render.styled(LayerStyle.outlined(white, 2.0)) |> Render.silhouette;
        Assert.assertEq(expected = Some((0.0, 0.0, 0.0) :: (0.0, 0.0, 0.0) :: Nil),
            Option.map(item -> drawn(item) |> List.map(d -> { let c = d#color; (c#r, c#g, c#b) }), shape))
}
