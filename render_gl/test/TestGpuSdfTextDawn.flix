// 1 画素より細い字の線が、置く位置の端数で消えたり濃さが変わったりしない事を、PC の Dawn で塗った画素で固定する。
// 組まずに通すのは、WebGPU で開けない機械だけ（`[sdf-text-dawn] SKIP:` の行を出す）。
// WhyNot: GL の側をここで塗らない — テストの糸は窓サーバへ繋げない（GL の式は WebGPU と 1 行ずつ同じで、bench/gl_parity が画素で突き合わせる）。
mod GpuOffscreen.TestGpuSdfTextDawn {
    use GpuOffscreen.SessionData

    def config(): GameEngine.EngineConfig =
        { rootDir = ".", glyphs = "auto", designWidth = 64, designHeight = 24, windowWidth = 64, windowHeight = 24, title = "sdf-text",
          textureManifest = Nil,
          fontManifest = { name = "default", path = "test/assets/fonts/PixelMplus10-Regular.ttf", fontSize = 28.0, effectRange = None, antialias = true } :: Nil,
          soundManifest = Nil, clearColor = Color.rgb(0.0, 0.0, 0.0), maxDeltaTime = 0.1,
          scene3dTextureBudgetMB = GameEngine.defaultScene3dTextureBudgetMB(),
          scene3dTextureBudgetCount = GameEngine.defaultScene3dTextureBudgetCount() }

    /// 「一」の横線の太さは字の大きさの 1/10。7px で描くと 0.7px。
    def fontSize(): Float64 = 7.0

    def offsets(): List[Float64] = 0.0 :: 0.25 :: 0.5 :: 0.75 :: Nil

    /// 端数の違う 4 本を横に並べて 1 コマ塗り、それぞれの字の中央の列の明るさの合計（= 線の太さ px）を返す。
    /// layered = 素の塗りだけの LayerStyle で描く（層の付いた字の道）。WebGPU で開けなければ None。
    def strokeThicknesses(layered: Bool): Option[List[Float64]] \ IO =
        match GpuOffscreen.open(LwjglEnv.Backend.WebGpu, { config = config(), scale = 1 }) {
            case Ok(SessionData.WebGpu(w)) =>
                let session = SessionData.WebGpu(w);
                GpuOffscreen.handle(session, () -> {
                    Platform.GpuResources.ensureGlyphs("font_default", Set#{0x4E00});
                    let atlas = Platform.GpuResources.getFontAtlas("default");
                    let drawables = List.zip(List.range(0, 4), offsets()) |> List.flatMap(match (i, off) -> {
                        let text = Text.make("一", atlas, fontSize());
                        let pos = { x = Int32.toFloat64(4 + i * 16), y = 8.0 + off };
                        if (layered)
                            Text.toLayerDrawables({ style = LayerStyle.of(LayerStyle.Layer.Fill(LayerStyle.Paint.Inherit) :: Nil), alpha = 1.0, rotation = 0.0 }, text, pos)
                        else Text.toDrawables(text, pos)
                    });
                    Platform.Draw2d.renderCommands(drawables, Nil, Nil, Nil)
                });
                let image = GpuOffscreen.readImage(session);
                let sums = List.range(0, 4) |> List.map(i -> {
                    let x = 4 + i * 16 + 3;
                    List.range(0, 24) |> List.foldLeft((acc, y) ->
                        acc + Int32.toFloat64(Int32.bitwiseAnd(image.getRGB(x, y), 255)) / 255.0, 0.0)
                });
                GpuOffscreen.close(session);
                Some(sums)
            case Ok(other) =>
                GpuOffscreen.close(other);
                None
            case Err(_) => None
        }

    def checkThickness(layered: Bool): Unit \ {Assert, IO} =
        match strokeThicknesses(layered) {
            case None =>
                println("[sdf-text-dawn] SKIP: WebGPU で開かない");
                Assert.assertEq(expected = 0, 0)
            case Some(sums) =>
                println("[sdf-text-dawn] layered=${layered} 太さ ${sums}");
                Assert.assertTrue(List.forAll(t -> t > 0.55 and t < 0.85, sums))
        }

    @Test
    def testThinStrokeKeepsItsThicknessAtAnySubpixelPosition(): Unit \ {Assert, IO} = checkThickness(false)

    @Test
    def testThinStrokeOfLayeredGlyphKeepsItsThickness(): Unit \ {Assert, IO} = checkThickness(true)
}
