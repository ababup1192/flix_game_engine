// HeadlessRender の絵の受け渡し（走行中に作った画素 → PNG と寸法）と、GIF 描き出しの配管の煙テスト。
mod TestHeadlessRenderImages {
    import java.util.Objects
    import java.io.File
    import javax.imageio.ImageIO

    def images(): List[{ name = String, width = Int32, height = Int32, pixelAt = (Int32, Int32) -> Int32 }] =
        { name = "atlas", width = 16, height = 8, pixelAt = (_, _) -> 0 }
            :: { name = "empty", width = 0, height = 0, pixelAt = (_, _) -> 0 } :: Nil

    /// 横長の絵（16×8）の幅と高さを別々に返す（UV と表示の大きさは両方の辺で解く）。
    @Test
    def testTextureInfoReportsWidthAndHeight(): Unit \ Assert =
        let info = HeadlessRender.imageTextureInfo(images());
        Assert.assertEq(expected = Some((16.0, 8.0)),
            info("atlas") |> Option.map(t -> (t#width, t#height)))

    @Test
    def testUnknownNameHasNoTexture(): Unit \ Assert =
        let info = HeadlessRender.imageTextureInfo(images());
        Assert.assertEq(expected = true, Option.isEmpty(info("nope")))

    /// PNG を読み戻した (幅, 高)。読めなければ (0, 0)。
    def readDims(path: String): (Int32, Int32) \ IO =
        let img = ImageIO.read(new File(path));
        if (Objects.isNull(img)) (0i32, 0i32) else (img.getWidth(), img.getHeight())

    /// renderGifWith の煙テスト: シェーダー面だけの 3 コマを headless で描き出すと、
    /// GIF が実在し・コマ別 PNG が design どおりの寸法で読み戻せ・Filmstrip 情報も 3 コマになる。
    @Test
    def testRenderGifWithWritesGifAndFrames(): Unit \ IO + Assert =
        let ttf = "test/assets/Xolonium-Regular.ttf";
        let atlas = HeadlessFont.buildUiAtlas(ttf, ttf);
        let cfg: HeadlessRender.RenderConfig =
            { design = { x = 16.0, y = 12.0 }, scale = 1,
              background = { r = 0.0, g = 0.0, b = 0.0 },
              texturePath = Map.empty(), generated = Nil, fontTtf = ttf, fontAtlas = atlas,
              outDir = "build/test/rendergifwith", frameW = 16, frameH = 12,
              gifDelayMs = 66, gifFps = 15, shapeAntialias = true, textAntialias = true };
        let spec: ShaderDoc.Spec = { name = "grad", cycleRate = 0.0, bindings = Nil,
            out = ShaderDoc.Out.Fill({
                shade = ShaderDoc.Shade.Solid({ r = 1.0, g = 0.5, b = 0.2 }),
                alpha = ShaderDoc.Field.Uv({ axis = ShaderDoc.Axis.U }) }) };
        let toCmds = t -> {
            let surf: SoftRaster.SurfaceCmd =
                { rect = { position = { x = 0.0, y = 0.0 }, size = { x = 16.0, y = 12.0 } },
                  spec = spec, time = t, mask = Nil, zIndex = 0,
                  blend = DrawCmd.BlendMode.Normal };
            ((Nil: List[GameEngine.Drawable]), (Nil: List[GameEngine.PolygonRenderCmd]),
             surf :: Nil)
        };
        let strip = HeadlessRender.renderGifWith(cfg, 0.0 :: 0.5 :: 1.0 :: Nil, 1, toCmds, "smoke");
        let gifExists = (new File("build/test/rendergifwith/smoke.gif")).exists();
        Assert.assertEq(expected = (3, true, (16, 12)),
            (strip#frameCount, gifExists, readDims("build/test/rendergifwith/frames/smoke/2.png")))
}
