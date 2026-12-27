// RenderCache.Internal.PassChain.chainKey と HeadlessRender.passKeyInputsOf: pass を塗る前に作る鍵は、
// pass の欄・前の pass の中身・テクスチャのどれか 1 つが違えば別の鍵になる（古い絵がキャッシュから出ない）。
mod TestRenderCachePassChain {
    use RenderCache.Internal.PassChain

    def sprite(texture: String, x: Float64): GameEngine.Drawable =
        DrawCmd.make({
            texture = texture, position = { x = x, y = 20.0 }, scale = { x = 16.0, y = 16.0 },
            rotation = 0.0, color = { r = 1.0, g = 1.0, b = 1.0 }, alpha = 1.0, centered = false,
            uvOffset = { x = 0.0, y = 0.0 }, uvScale = { x = 1.0, y = 1.0 }, zIndex = 0,
            style = None, clip = None, blend = DrawCmd.BlendMode.Normal, mask = Nil, squashY = 1.0
        })

    def polygon(): GameEngine.PolygonRenderCmd =
        { vertices = { x = 0.0, y = 0.0 } :: { x = 10.0, y = 0.0 } :: { x = 0.0, y = 10.0 } :: Nil,
          color = { r = 0.5, g = 0.2, b = 0.1 }, alpha = 1.0, zIndex = 1, clip = None,
          blend = DrawCmd.BlendMode.Normal, grad = None, triangles = None, texture = None }

    def texturedPolygon(texture: String): GameEngine.PolygonRenderCmd =
        { texture = Some(DrawCmd.polyTexture(texture, { x = 0.0, y = 0.0 } :: { x = 1.0, y = 0.0 } :: { x = 0.0, y = 1.0 } :: Nil)) | polygon() }

    def surface(time: Float64): SoftRaster.SurfaceCmd =
        { rect = { position = { x = 0.0, y = 0.0 }, size = { x = 64.0, y = 64.0 } },
          spec = ShaderDoc.waterVeins(), time = time, mask = Nil, zIndex = 2,
          blend = DrawCmd.BlendMode.Normal }

    def scene(): Scene3d.RenderCmd =
        let camera = { eye = Vec3.zero(), yaw = 0.0, pitch = 0.0, fovY = 1.0, near = 0.1, far = 100.0, lensShift = Vec2.zero(), roll = 0.0 };
        let triangle = Mesh3d.fromPolygons(
            { points = Vec3.v3(0.0, 1.0, 0.0) :: Vec3.v3(1.0, 1.0, 0.0) :: Vec3.v3(1.0, 0.0, 0.0) :: Nil,
              color = { r = 1.0, g = 0.0, b = 0.0 } } :: Nil);
        { at = Vec2.zero(), clip = None,
          scene = { instances = Scene3d.meshInstance(triangle, Mat4.identity()) :: Nil | Scene3d.scene(camera, { x = 64.0, y = 64.0 }) } }

    def black(): Color = { r = 0.0, g = 0.0, b = 0.0 }

    /// 先に塗る pass（"bloom"）。
    def first(): HeadlessRender.PassSpec =
        { name = "bloom", clear = RenderTarget.LoadOp.Clear(black()), drawables = sprite("hero", 10.0) :: Nil, polygons = Nil,
          surfaces = Nil, scenes = Nil, target = RenderTarget.defaultDescriptor() }

    /// 後の pass（"post"）。前の pass の絵 "bloom" を貼る。
    def second(): HeadlessRender.PassSpec =
        { name = "post", clear = RenderTarget.LoadOp.Clear(black()), drawables = sprite("bloom", 0.0) :: Nil, polygons = Nil,
          surfaces = surface(0.5) :: Nil, scenes = Nil, target = RenderTarget.defaultDescriptor() }

    /// 本編。最後の pass の絵 "post" を貼る。
    def last(): DrawHash.Frame =
        { req = { drawables = sprite("post", 0.0) :: sprite("hero", 3.0) :: Nil, polygons = Nil,
                  design = { x = 320.0, y = 180.0 }, scale = 2, background = black(),
                  texturePath = Map#{ "hero" => "assets/hero.png" }, fontTtf = "assets/ui.ttf",
                  fontAtlas = { textureName = "font_ui", fontSize = 16.0, textureSize = 256.0, ascent = 12.0, descent = 4.0,
                                lineGap = 0.0, effectRange = 0.0, glyphs = Map.empty() },
                  outPath = "gallery/a.png", shapeAntialias = false, textAntialias = true, scenes = Nil, generated = Nil },
          surfaces = Nil, extraFonts = Map.empty(), fontAntialias = Map.empty() }

    def config(): HeadlessRender.RenderConfig =
        { design = { x = 320.0, y = 180.0 }, texturePath = Map#{ "hero" => "assets/hero.png" },
          fontTtf = "assets/ui.ttf" | HeadlessRender.defaults() }

    def keyOf(cfg: HeadlessRender.RenderConfig, passes: List[HeadlessRender.PassSpec], texture: String): String \ IO =
        let inputs = HeadlessRender.passKeyInputsOf(cfg, Map.empty(), Map.empty(), passes);
        let frameKey = (f, standIns) -> {
            let files = DrawHash.filesOf(f) |> List.map(p -> (p, texture)) |> List.toMap;
            DrawHash.computeKey({ engine = "e1", runtime = "jvm1", files = files, images = standIns }, DrawHash.PngEncoding.Plain, f)
        };
        PassChain.chainKey(inputs, last(), frameKey) |> Option.map(DrawHash.toHex) |> Option.getWithDefault("none")

    def base(): String \ IO = keyOf(config(), first() :: second() :: Nil, "t1")

    def withSecond(p: HeadlessRender.PassSpec): String \ IO = keyOf(config(), first() :: p :: Nil, "t1")

    def withFirst(p: HeadlessRender.PassSpec): String \ IO = keyOf(config(), p :: second() :: Nil, "t1")

    @Test
    def testSameInputsGiveSameKey(): Unit \ {Assert, IO} =
        Assert.assertEq(expected = base(), keyOf(config(), first() :: second() :: Nil, "t1"))

    @Test
    def testKeyIsCreated(): Unit \ {Assert, IO} =
        Assert.assertEq(expected = 64, String.length(base()))

    @Test
    def testPassNameChangesKey(): Unit \ {Assert, IO} =
        Assert.assertNeq(unexpected = base(), withSecond({ name = "post2" | second() }))

    @Test
    def testPassClearColorChangesKey(): Unit \ {Assert, IO} =
        Assert.assertNeq(unexpected = base(), withSecond({ clear = RenderTarget.LoadOp.Clear({ r = 0.1, g = 0.0, b = 0.0 }) | second() }))

    @Test
    def testPassClearModeChangesKey(): Unit \ {Assert, IO} =
        Assert.assertNeq(unexpected = base(), withSecond({ clear = RenderTarget.LoadOp.ClearTransparent | second() }))

    @Test
    def testPassDrawablesChangeKey(): Unit \ {Assert, IO} =
        Assert.assertNeq(unexpected = base(), withSecond({ drawables = sprite("bloom", 5.0) :: Nil | second() }))

    @Test
    def testPassPolygonsChangeKey(): Unit \ {Assert, IO} =
        Assert.assertNeq(unexpected = base(), withSecond({ polygons = polygon() :: Nil | second() }))

    @Test
    def testPassSurfacesChangeKey(): Unit \ {Assert, IO} =
        Assert.assertNeq(unexpected = base(), withSecond({ surfaces = surface(0.75) :: Nil | second() }))

    @Test
    def testPassScenesChangeKey(): Unit \ {Assert, IO} =
        Assert.assertNeq(unexpected = base(), withSecond({ scenes = scene() :: Nil | second() }))

    @Test
    def testPassTargetScaleChangesKey(): Unit \ {Assert, IO} =
        Assert.assertNeq(unexpected = base(), withSecond({ target = { scale = 0.5 | RenderTarget.defaultDescriptor() } | second() }))

    @Test
    def testPassTargetBasisChangesKey(): Unit \ {Assert, IO} =
        Assert.assertNeq(unexpected = base(), withSecond({ target = RenderTarget.windowDescriptor() | second() }))

    @Test
    def testPassTargetFormatChangesKey(): Unit \ {Assert, IO} =
        Assert.assertNeq(unexpected = base(), withSecond({ target = RenderTarget.withHdr(RenderTarget.defaultDescriptor()) | second() }))

    @Test
    def testPassTargetSamplesChangeKey(): Unit \ {Assert, IO} =
        Assert.assertNeq(unexpected = base(), withSecond({ target = { samples = 4 | RenderTarget.defaultDescriptor() } | second() }))

    /// 前の pass の中身が違えば、それを貼る後の pass と本編の鍵も変わる。
    @Test
    def testEarlierPassContentChangesKey(): Unit \ {Assert, IO} =
        Assert.assertNeq(unexpected = base(), withFirst({ drawables = sprite("hero", 99.0) :: Nil | first() }))

    /// 前の pass の絵を貼るのが絵つき多角形だけでも、後の pass の鍵は前の pass の中身に付いてくる。
    @Test
    def testTexturedPolygonReadChainsEarlierPass(): Unit \ {Assert, IO} =
        let reader = { drawables = Nil, surfaces = Nil, polygons = texturedPolygon("bloom") :: Nil | second() };
        let changedFirst = { drawables = sprite("hero", 99.0) :: Nil | first() };
        Assert.assertNeq(unexpected = keyOf(config(), first() :: reader :: Nil, "t1"),
                         keyOf(config(), changedFirst :: reader :: Nil, "t1"))

    /// pass が引くテクスチャの中身が違えば鍵が変わる。
    @Test
    def testTextureContentChangesKey(): Unit \ {Assert, IO} =
        Assert.assertNeq(unexpected = base(), keyOf(config(), first() :: second() :: Nil, "t2"))

    /// 書き出しの倍率は Design 基準の pass の命令に出ないが、履歴の透明な 1 枚の大きさを変えるので鍵に入る。
    @Test
    def testExportScaleChangesKey(): Unit \ {Assert, IO} =
        Assert.assertNeq(unexpected = base(), keyOf({ scale = 3 | config() }, first() :: second() :: Nil, "t1"))

    /// pass の数が違えば鍵が変わる。
    @Test
    def testPassCountChangesKey(): Unit \ {Assert, IO} =
        Assert.assertNeq(unexpected = base(), keyOf(config(), second() :: Nil, "t1"))
}
