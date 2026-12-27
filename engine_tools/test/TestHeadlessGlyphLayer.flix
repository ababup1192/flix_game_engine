// 層を掛けた字を CPU で描いた絵の、色の置き場所を固定する（縁の外・塗りの上下・抜いた中・濃さ）。
mod TestHeadlessGlyphLayer {
    import java.awt.image.BufferedImage
    import java.io.File
    import javax.imageio.ImageIO
    use LayerStyle.{Basis, Direction, Layer, Paint}

    def outDir(): String = "build/test/glyph-layer"

    def ttf(): String = "test/assets/Xolonium-Regular.ttf"

    def red(): Color = { r = 1.0, g = 0.0, b = 0.0 }

    def blue(): Color = { r = 0.0, g = 0.0, b = 1.0 }

    def outline(width: Float64): Layer = Layer.Outline({ width = width, paint = Paint.Solid({ color = red(), alpha = 1.0 }) })

    /// 黒い地の真ん中に、白い "I" を 60px で 1 字置いて描いた画素の (赤, 緑, 青) の列。
    def pixels(name: String, alpha: Float64, layers: List[Layer]): List[(Int32, Int32, Int32)] \ IO =
        let atlas = HeadlessFont.buildUiAtlas(ttf(), ttf());
        let cfg = { design = { x = 64.0, y = 96.0 }, scale = 1, background = { r = 0.0, g = 0.0, b = 0.0 },
                    fontTtf = ttf(), fontAtlas = atlas, outDir = outDir(), frameW = 64, frameH = 96 | HeadlessRender.defaults() };
        let ds = Text.toLayerDrawables({ style = LayerStyle.of(layers), alpha = alpha, rotation = 0.0 },
            Text.make("I", atlas, 60.0) |> Text.mapVisual(Visual.setColor({ r = 1.0, g = 1.0, b = 1.0 })), { x = 22.0, y = 10.0 });
        HeadlessRender.renderPng(cfg, ds, Nil, name);
        let img: BufferedImage = ImageIO.read(new File("${outDir()}/${name}.png"));
        List.range(0, 96) |> List.flatMap(y -> List.range(0, 64) |> List.map(x -> {
            let p = img.getRGB(x, y);
            let channel = shift -> Int32.bitwiseAnd(Int32.rightShift(p, shift), 255);
            (channel(16), channel(8), channel(0))
        }))

    def countOf(color: (Int32, Int32, Int32), px: List[(Int32, Int32, Int32)]): Int32 = List.count(p -> p == color, px)

    /// 塗りだけの字は、飾らない字と同じ数の白い画素を持つ（差は縁の画素の丸めだけ）。
    @Test
    def testOutlineSurroundsUntouchedFill(): Unit \ Assert + IO =
        let plain = countOf((255, 255, 255), pixels("fill", 1.0, Layer.Fill(Paint.Inherit) :: Nil));
        let lined = pixels("outline", 1.0, outline(4.0) :: Layer.Fill(Paint.Inherit) :: Nil);
        Assert.assertEq(expected = (true, plain, true), (plain > 100, countOf((255, 255, 255), lined), countOf((255, 0, 0), lined) > 100))

    /// 塗りの無い縁は中が抜け、地の黒が見える（縁の内側に赤が無い）。
    @Test
    def testOutlineAloneIsHollow(): Unit \ Assert + IO =
        let hollow = countOf((255, 0, 0), pixels("hollow", 1.0, outline(4.0) :: Nil));
        let filled = countOf((255, 0, 0), pixels("solid", 1.0, outline(4.0) :: Layer.Fill(Paint.Solid({ color = red(), alpha = 1.0 })) :: Nil));
        Assert.assertEq(expected = true, hollow + 100 < filled)

    /// 縦の色の段は、上の画素ほど赤く下の画素ほど青い。
    @Test
    def testVerticalRampRunsTopToBottom(): Unit \ Assert + IO =
        let ramp = Paint.Gradient({ stops = (0.0, { color = red(), alpha = 1.0 }) :: (1.0, { color = blue(), alpha = 1.0 }) :: Nil,
                                    direction = Direction.Vertical, basis = Basis.GlyphHeight });
        let ink = pixels("ramp", 1.0, Layer.Fill(ramp) :: Nil) |> List.filter(p -> { let (r, _, b) = p; r + b > 240 });
        let isRedder = p -> { let (r, _, b) = p; r > b };
        Assert.assertEq(expected = (Some(true), Some(false)), (ink |> List.head |> Option.map(isRedder), ink |> List.last |> Option.map(isRedder)))

    /// 薄めた時、縁と塗りの重なる所が濃くならない（赤は半分より明るくならない）。
    @Test
    def testFadedLayersDoNotStack(): Unit \ Assert + IO =
        let px = pixels("faded", 0.5, outline(4.0) :: Layer.Fill(Paint.Solid({ color = red(), alpha = 1.0 })) :: Nil);
        Assert.assertEq(expected = true, px |> List.filter(p -> { let (r, _, _) = p; r > 135 }) |> List.length |> n -> n < 60)

    /// ぼかした影は、濃さが何段かに分かれる。
    @Test
    def testBlurredShadowHasSoftSteps(): Unit \ Assert + IO =
        let shadow = Layer.Shadow({ offset = { x = 0.0, y = 0.0 }, blur = 6.0, spread = 0.0, paint = { color = red(), alpha = 1.0 } });
        Assert.assertEq(expected = true, pixels("shadow", 1.0, shadow :: Nil) |> List.toSet |> Set.size |> n -> n >= 6)

    /// ならさない指定の本は、層の縁と塗りも中間色を出さない（地・縁・塗りの 3 色）。
    @Test
    def testHardFontDrawsLayersInDeclaredColorsOnly(): Unit \ Assert + IO =
        let atlas = HeadlessFont.buildUiAtlas(ttf(), ttf());
        let cfg = { design = { x = 64.0, y = 48.0 }, scale = 1, background = { r = 0.0, g = 0.0, b = 0.0 },
                    fontTtf = ttf(), fontAtlas = atlas, outDir = outDir(), frameW = 64, frameH = 48 | HeadlessRender.defaults() };
        let style = LayerStyle.of(outline(2.0) :: Layer.Fill(Paint.Inherit) :: Nil);
        let ds = Text.toLayerDrawables({ style = style, alpha = 1.0, rotation = 0.0 },
            Text.make("Ag", atlas, 23.0) |> Text.mapVisual(Visual.setColor({ r = 1.0, g = 1.0, b = 1.0 })), { x = 6.0, y = 6.0 });
        HeadlessRender.renderPngFull(cfg, { passes = Nil, drawables = ds, polygons = Nil, surfaces = Nil, scenes = Nil,
            fonts = Map.empty(), fontAntialias = Map#{atlas#textureName => false}, multiMeshCounts = Nil }, "hard");
        let img: BufferedImage = ImageIO.read(new File("${outDir()}/hard.png"));
        let colors = List.range(0, 48) |> List.flatMap(y -> List.range(0, 64) |> List.map(x -> img.getRGB(x, y))) |> List.toSet;
        Assert.assertEq(expected = 3, Set.size(colors))
}
