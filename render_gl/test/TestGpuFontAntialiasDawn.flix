// antialias = false の書体は、1.5 倍の大きさでも字と縁が中間色を出さない事を、PC の Dawn で塗った画素で固定する。
// 組まずに通すのは、WebGPU で開けない機械だけ（`[font-aa-dawn] SKIP:` の行を出す）。
mod GpuOffscreen.TestGpuFontAntialiasDawn {
    use GpuOffscreen.SessionData
    use LayerStyle.{Layer, Paint}

    def config(antialias: Bool): GameEngine.EngineConfig =
        { rootDir = ".", glyphs = "auto", designWidth = 96, designHeight = 48, windowWidth = 96, windowHeight = 48, title = "font-aa",
          textureManifest = Nil,
          fontManifest = { name = "default", path = "test/assets/fonts/PixelMplus10-Regular.ttf", fontSize = 30.0, effectRange = Some(0.3),
                           antialias = antialias } :: Nil,
          soundManifest = Nil, clearColor = Color.rgb(0.0, 0.0, 0.0), maxDeltaTime = 0.1,
          scene3dTextureBudgetMB = GameEngine.defaultScene3dTextureBudgetMB(),
          scene3dTextureBudgetCount = GameEngine.defaultScene3dTextureBudgetCount() }

    /// 素の字 1 行と、赤い縁の字 1 行を 1.5 倍で塗り、絵の色の数を返す。WebGPU で開けなければ None。
    def colorCount(antialias: Bool): Option[Int32] \ IO =
        match GpuOffscreen.open(LwjglEnv.Backend.WebGpu, { config = config(antialias), scale = 1 }) {
            case Ok(SessionData.WebGpu(w)) =>
                let session = SessionData.WebGpu(w);
                GpuOffscreen.handle(session, () -> {
                    Platform.GpuResources.ensureGlyphs("font_default", Set#{0x41, 0x67, 0x31, 0x32});
                    let atlas = Platform.GpuResources.getFontAtlas("default");
                    let text = Text.make("Ag12", atlas, 15.0);
                    let lined = LayerStyle.of(Layer.Outline({ width = 1.0, paint = Paint.Solid({ color = Color.rgb(1.0, 0.0, 0.0), alpha = 1.0 }) })
                        :: Layer.Fill(Paint.Inherit) :: Nil);
                    Platform.Draw2d.renderCommands(List.append(Text.toDrawables(text, { x = 4.0, y = 4.0 }),
                        Text.toLayerDrawables({ style = lined, alpha = 1.0, rotation = 0.0 }, text, { x = 4.0, y = 26.0 })), Nil, Nil, Nil)
                });
                let image = GpuOffscreen.readImage(session);
                let colors = List.range(0, 48) |> List.flatMap(y -> List.range(0, 96) |> List.map(x -> image.getRGB(x, y))) |> List.toSet;
                GpuOffscreen.close(session);
                Some(Set.size(colors))
            case Ok(other) =>
                GpuOffscreen.close(other);
                None
            case Err(_) => None
        }

    def check(antialias: Bool, expected: Int32 -> Bool): Unit \ {Assert, IO} =
        match colorCount(antialias) {
            case None =>
                println("[font-aa-dawn] SKIP: WebGPU で開かない");
                Assert.assertEq(expected = 0, 0)
            case Some(n) =>
                println("[font-aa-dawn] antialias=${antialias} 色の数 ${n}");
                Assert.assertTrue(expected(n))
        }

    @Test
    def testHardFontDrawsOnlyDeclaredColors(): Unit \ {Assert, IO} = check(false, n -> n == 3)

    @Test
    def testSmoothFontKeepsIntermediateColors(): Unit \ {Assert, IO} = check(true, n -> n > 3)
}
