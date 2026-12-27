// DrawHash.computeKey: 同じ入力なら同じ鍵・絵に効く入力が 1 つでも違えば別の鍵・絵に効かない
// 入力（書き先のパス）は鍵を変えない・指紋が欠けたら鍵を作らない、を固定する。
mod TestDrawHash {

    def drawable(x: Float64): GameEngine.Drawable = sprite("hero", x)

    def sprite(texture: String, x: Float64): GameEngine.Drawable =
        DrawCmd.make({
            texture = texture, position = { x = x, y = 20.0 }, scale = { x = 16.0, y = 16.0 },
            rotation = 0.0, color = { r = 1.0, g = 1.0, b = 1.0 }, alpha = 1.0, centered = false,
            uvOffset = { x = 0.0, y = 0.0 }, uvScale = { x = 1.0, y = 1.0 }, zIndex = 0,
            style = None, clip = None, blend = DrawCmd.BlendMode.Normal, mask = Nil, squashY = 1.0
        })

    def trailSprite(): GameEngine.Drawable = sprite("trail", 0.0)

    def polygon(grad: Option[List[DrawCmd.VertexTint]]): GameEngine.PolygonRenderCmd =
        { vertices = { x = 0.0, y = 0.0 } :: { x = 10.0, y = 0.0 } :: { x = 0.0, y = 10.0 } :: Nil,
          color = { r = 0.5, g = 0.2, b = 0.1 }, alpha = 1.0, zIndex = 1, clip = None,
          blend = DrawCmd.BlendMode.Normal, grad = grad, triangles = None, texture = None }

    def atlas(advance: Float64): FontAtlas =
        { textureName = "font_ui", fontSize = 16.0, textureSize = 256.0, ascent = 12.0, descent = 4.0,
          lineGap = 0.0, effectRange = 0.0,
          glyphs = Map#{ 65 => { xOff = 0.0, yOff = 0.0, glyphW = 8.0, glyphH = 12.0, advance = advance,
                                 s0 = 0.0, t0 = 0.0, s1 = 8.0, t1 = 12.0 } } }

    def surface(time: Float64): SoftRaster.SurfaceCmd =
        { rect = { position = { x = 0.0, y = 0.0 }, size = { x = 64.0, y = 64.0 } },
          spec = ShaderDoc.waterVeins(), time = time, mask = Nil, zIndex = 2,
          blend = DrawCmd.BlendMode.Normal }

    def frame(): DrawHash.Frame =
        { req = { drawables = drawable(10.0) :: trailSprite() :: Nil, polygons = polygon(None) :: Nil,
                  design = { x = 320.0, y = 180.0 }, scale = 2, background = { r = 0.0, g = 0.0, b = 0.1 },
                  texturePath = Map#{ "hero" => "assets/hero.png" }, fontTtf = "assets/ui.ttf",
                  fontAtlas = atlas(8.0), outPath = "gallery/a.png",
                  shapeAntialias = false, textAntialias = true, scenes = Nil, generated = Nil },
          surfaces = surface(0.5) :: Nil,
          extraFonts = Map#{ "font_girl" => { ttf = "assets/girl.ttf", atlas = atlas(9.0) } }, fontAntialias = Map.empty() }

    def inputs(): DrawHash.Inputs =
        { engine = "e1", runtime = "jvm1",
          files = Map#{ "assets/hero.png" => "h1", "assets/ui.ttf" => "u1", "assets/girl.ttf" => "g1" },
          images = Map#{ "trail" => "t1" } }

    def keyOf(i: DrawHash.Inputs, f: DrawHash.Frame): String =
        DrawHash.computeKey(i, DrawHash.PngEncoding.Plain, f) |> Option.map(DrawHash.toHex) |> Option.getWithDefault("none")

    def base(): String = keyOf(inputs(), frame())

    def differs(i: DrawHash.Inputs, f: DrawHash.Frame): Bool = keyOf(i, f) != base()

    // ── 同じ物は同じ ──

    @Test
    def testSameInputsGiveSameKey(): Unit \ Assert =
        Assert.assertEq(expected = base(), keyOf(inputs(), frame()))

    @Test
    def testKeyIsSha256Hex(): Unit \ Assert =
        Assert.assertEq(expected = 64, String.length(base()))

    @Test
    def testOutPathDoesNotChangeKey(): Unit \ Assert =
        let f = frame();
        Assert.assertFalse(differs(inputs(), { req = { outPath = "debug/video/f0001.png" | f#req } | f }))

    @Test
    def testFilePathDoesNotChangeKeyWhenContentIsSame(): Unit \ Assert =
        let f = frame();
        let i = inputs();
        Assert.assertFalse(differs({ files = Map.insert("/tmp/base/assets/hero.png", "h1", i#files) | i },
                                   { req = { texturePath = Map#{ "hero" => "/tmp/base/assets/hero.png" } | f#req } | f }))

    // ── 作った絵（generated）──

    /// "gen" を引く sprite を足し、作った絵 name を key で持たせた Frame。
    def withGenerated(name: String, key: String): DrawHash.Frame =
        let f = frame();
        { req = { drawables = sprite("gen", 0.0) :: f#req#drawables,
                  generated = { name = name, key = key, image = { width = 1, height = 1, argb = Vector#{ 0 } } } :: Nil | f#req } | f }

    /// 引かれる作った絵の key が変われば別の鍵（headless の cache が外れて塗り直す）。
    @Test
    def testGeneratedKeyChangesKey(): Unit \ Assert =
        Assert.assertTrue(keyOf(inputs(), withGenerated("gen", "k1")) != keyOf(inputs(), withGenerated("gen", "k2")))

    /// key が同じなら同じ鍵（cache が当たる）。
    @Test
    def testGeneratedSameKeySameKey(): Unit \ Assert =
        Assert.assertEq(expected = keyOf(inputs(), withGenerated("gen", "k1")), keyOf(inputs(), withGenerated("gen", "k1")))

    /// 引かれない名前の作った絵は鍵に入らない（使わない絵を替えても塗り直さない）。
    @Test
    def testUnusedGeneratedKeyDoesNotChangeKey(): Unit \ Assert =
        let f = frame();
        Assert.assertEq(expected = base(),
                        keyOf(inputs(), { req = { generated = { name = "other", key = "k9", image = { width = 1, height = 1, argb = Vector#{ 0 } } } :: Nil | f#req } | f }))

    // ── 命令が違えば違う ──

    @Test
    def testDrawableMovedByTinyAmountChangesKey(): Unit \ Assert =
        let f = frame();
        Assert.assertTrue(differs(inputs(), { req = { drawables = drawable(10.0001) :: trailSprite() :: Nil | f#req } | f }))

    @Test
    def testGradNoneAndEmptyAreDifferent(): Unit \ Assert =
        let f = frame();
        Assert.assertTrue(differs(inputs(), { req = { polygons = polygon(Some(Nil)) :: Nil | f#req } | f }))

    @Test
    def testSurfaceTimeChangesKey(): Unit \ Assert =
        Assert.assertTrue(differs(inputs(), { surfaces = surface(0.75) :: Nil | frame() }))

    @Test
    def testSurfaceSpecChangesKey(): Unit \ Assert =
        let s = surface(0.5);
        Assert.assertTrue(differs(inputs(), { surfaces = { spec = ShaderDoc.lavaVeins() | s } :: Nil | frame() }))

    // ── 命令に出ない入力が違えば違う ──

    @Test
    def testTextureContentChangesKey(): Unit \ Assert =
        let i = inputs();
        Assert.assertTrue(differs({ files = Map.insert("assets/hero.png", "h2", i#files) | i }, frame()))

    @Test
    def testUnusedTextureContentDoesNotChangeKey(): Unit \ Assert =
        let f = frame();
        let i = inputs();
        Assert.assertFalse(differs({ files = Map.insert("assets/tree.png", "x2", i#files) | i },
                                   { req = { texturePath = Map.insert("tree", "assets/tree.png", f#req#texturePath) | f#req } | f }))

    @Test
    def testUnusedPassImageDoesNotChangeKey(): Unit \ Assert =
        Assert.assertFalse(differs({ images = Map#{ "trail" => "t1", "other" => "o1" } | inputs() }, frame()))

    @Test
    def testFontTtfContentChangesKey(): Unit \ Assert =
        let i = inputs();
        Assert.assertTrue(differs({ files = Map.insert("assets/ui.ttf", "u2", i#files) | i }, frame()))

    @Test
    def testExtraFontTtfContentChangesKey(): Unit \ Assert =
        let i = inputs();
        Assert.assertTrue(differs({ files = Map.insert("assets/girl.ttf", "g2", i#files) | i }, frame()))

    @Test
    def testFontAtlasChangesKey(): Unit \ Assert =
        let f = frame();
        Assert.assertTrue(differs(inputs(), { req = { fontAtlas = atlas(8.5) | f#req } | f }))

    @Test
    def testExtraFontAtlasChangesKey(): Unit \ Assert =
        let f = frame();
        Assert.assertTrue(differs(inputs(), { extraFonts = Map#{ "font_girl" => { ttf = "assets/girl.ttf", atlas = atlas(9.5) } } | f }))

    @Test
    def testFontAntialiasChangesKey(): Unit \ Assert =
        // 本ごとの字の縁の表を決めると、同じ命令でも別の絵になるので鍵が変わる（空の表は前と同じ鍵）。
        let f = frame();
        Assert.assertTrue(differs(inputs(), { fontAntialias = Map#{ "font_girl" => false } | f }))

    @Test
    def testPassImageChangesKey(): Unit \ Assert =
        Assert.assertTrue(differs({ images = Map#{ "trail" => "t2" } | inputs() }, frame()))

    @Test
    def testScaleChangesKey(): Unit \ Assert =
        let f = frame();
        Assert.assertTrue(differs(inputs(), { req = { scale = 3 | f#req } | f }))

    @Test
    def testBackgroundChangesKey(): Unit \ Assert =
        let f = frame();
        Assert.assertTrue(differs(inputs(), { req = { background = { r = 0.0, g = 0.0, b = 0.2 } | f#req } | f }))

    @Test
    def testShapeAntialiasChangesKey(): Unit \ Assert =
        let f = frame();
        Assert.assertTrue(differs(inputs(), { req = { shapeAntialias = true | f#req } | f }))

    @Test
    def testTextAntialiasChangesKey(): Unit \ Assert =
        let f = frame();
        Assert.assertTrue(differs(inputs(), { req = { textAntialias = false | f#req } | f }))

    @Test
    def testEngineChangesKey(): Unit \ Assert =
        Assert.assertTrue(differs({ engine = "e2" | inputs() }, frame()))

    @Test
    def testRuntimeChangesKey(): Unit \ Assert =
        Assert.assertTrue(differs({ runtime = "jvm2" | inputs() }, frame()))

    @Test
    def testPngEncodingChangesKey(): Unit \ Assert =
        let filmstrip = DrawHash.computeKey(inputs(), DrawHash.PngEncoding.Filmstrip, frame())
            |> Option.map(DrawHash.toHex) |> Option.getWithDefault("none");
        Assert.assertTrue(filmstrip != base())

    // 3D の場面の無いコマの鍵は、場面の欄を足す前の字のまま（キャッシュの PNG を全部塗り直させない）。
    @Test
    def testKeyWithoutScenesIsPinned(): Unit \ Assert =
        Assert.assertEq(expected = "69e2e7ddd32657ca80882e186ab03b1ef450360d116c702457082d795471fef2", base())

    /// 赤い三角 1 枚を world の行列 world で置いた 3D の場面。
    def sceneAt(world: Mat4.Mat4): Scene3d.RenderCmd = sceneWith(Scene3d.meshInstance(redTriangle(), world))

    def redTriangle(): Mesh3d.Mesh3d =
        Mesh3d.fromPolygons(
            { points = Vec3.v3(0.0, 1.0, 0.0) :: Vec3.v3(1.0, 1.0, 0.0) :: Vec3.v3(1.0, 0.0, 0.0) :: Nil,
              color = { r = 1.0, g = 0.0, b = 0.0 } } :: Nil)

    /// 置いた物 i 1 つだけの 3D の場面。
    def sceneWith(i: Scene3d.Instance3d): Scene3d.RenderCmd =
        let camera = { eye = Vec3.zero(), yaw = 0.0, pitch = 0.0, fovY = 1.0, near = 0.1, far = 100.0, lensShift = Vec2.zero(), roll = 0.0 };
        { at = Vec2.zero(), clip = None,
          scene = { instances = i :: Nil | Scene3d.scene(camera, { x = 64.0, y = 64.0 }) } }

    /// 原点に立つジョイント 1 本を rotation へ回した Pose。
    def poseTurnedTo(rotation: Quat.Quat): Pose3d.Pose3d =
        let rest = { translation = Vec3.zero(), rotation = Quat.identity(), scale = Vec3.one() };
        match Skin3d.make({ names = Vector#{ "root" }, parents = Vector#{ -1 }, rest = Vector#{ rest },
                            inverseBinds = None, rootTransform = Mat4.identity() }) {
            case Ok(skin) => Pose3d.compute(skin, Vector#{ { rotation = rotation | rest } })
            case Err(e)   => bug!(e)
        }

    // カメラのレンズシフトが違えば鍵が違う（0 の時は鍵に書かないので、前の場面の鍵は変わらない）。
    @Test
    def testLensShiftChangesKey(): Unit \ Assert =
        let f = frame();
        let base = sceneWith(Scene3d.meshInstance(redTriangle(), Mat4.identity()));
        let shifted = { scene = { camera = { lensShift = Vec2.v2(0.0, -0.3) | base#scene#camera } | base#scene } | base };
        let keyWith = (s: Scene3d.RenderCmd) -> keyOf(inputs(), { req = { scenes = s :: Nil | f#req } | f });
        Assert.assertTrue(keyWith(base) != keyWith(shifted))

    // 同じ板・同じ行列でも、ジョイントの向きが違う pose なら鍵が違う（joint 行列の 16 個 × 本数を鍵に入れている）。
    @Test
    def testScenePoseChangesKey(): Unit \ Assert =
        let f = frame();
        let at = (rotation: Quat.Quat) -> {
            let i = Scene3d.withPose(poseTurnedTo(rotation), Scene3d.meshInstance(redTriangle(), Mat4.identity()));
            keyOf(inputs(), { req = { scenes = sceneWith(i) :: Nil | f#req } | f })
        };
        Assert.assertTrue(at(Quat.identity()) != at(Quat.normalized({ x = 0.0, y = 0.0, z = 1.0, w = 1.0 })))

    // 同じ板でも置く行列が違えば鍵が違う（行列の 16 個を鍵に入れている）。
    @Test
    def testSceneWorldMatrixChangesKey(): Unit \ Assert =
        let f = frame();
        let at = (world: Mat4.Mat4) -> keyOf(inputs(), { req = { scenes = sceneAt(world) :: Nil | f#req } | f });
        Assert.assertTrue(at(Mat4.identity()) != at(Mat4.translate(Vec3.v3(1.0, 0.0, 0.0))))

    /// 白い材質の赤い三角に、2 本目の uv（withUv2 の時だけ）を付けた物。
    def paintedTriangle(withUv2: Bool): Scene3d.Instance3d =
        let mesh = if (withUv2) Mesh3d.withUvs2(Vector#{ 0.0, 0.0, 1.0, 0.0, 1.0, 1.0 }, redTriangle()) |> Result.getWithDefault(redTriangle())
                   else redTriangle();
        let material = Scene3d.material({ name = "lm", cycleRate = 0.0, bindings = Nil,
            out = ShaderDoc.Out.Fill({ shade = ShaderDoc.Shade.Solid({ r = 1.0, g = 1.0, b = 1.0 }), alpha = ShaderDoc.Field.Const(1.0) }) });
        Scene3d.meshInstance(mesh, Mat4.identity()) |> Scene3d.withMaterial(material)

    /// paintedTriangle に lightmap（intensity）を付けた物。
    def bakedTriangle(withUv2: Bool, intensity: Float64): Scene3d.Instance3d =
        paintedTriangle(withUv2) |> Scene3d.withLightmap({ intensity = intensity | Scene3d.lightmap("tex3d:lm") })

    def sceneKeyOf(i: Scene3d.Instance3d): String =
        let f = frame();
        keyOf(inputs(), { req = { scenes = sceneWith(i) :: Nil | f#req } | f })

    // 使える lightmap の intensity だけが違う場面は鍵が違う（lightmapOfFields の欄を鍵に入れている）。
    @Test
    def testLightmapIntensityChangesKey(): Unit \ Assert =
        let f = frame();
        let at = (intensity: Float64) -> keyOf(inputs(), { req = { scenes = sceneWith(bakedTriangle(true, intensity)) :: Nil | f#req } | f });
        Assert.assertTrue(at(1.0) != at(2.0))

    // 使える lightmap の段の上限（maxLevels）だけが違う場面は鍵が違う。
    @Test
    def testLightmapMaxLevelsChangesKey(): Unit \ Assert =
        let at = (levels: Int32) -> sceneKeyOf(paintedTriangle(true) |> Scene3d.withLightmap({ maxLevels = levels | Scene3d.lightmap("tex3d:lm") }));
        Assert.assertTrue(at(4) != at(2))

    // 2 本目の uv の無い形の lightmap は絵に出ないので、鍵は lightmap を付けない同じ三角と同じ。
    @Test
    def testUnusedLightmapKeyEqualsKeyWithoutLightmap(): Unit \ Assert =
        Assert.assertEq(expected = sceneKeyOf(paintedTriangle(false)), sceneKeyOf(bakedTriangle(false, 2.0)))

    // 流れる法線マップは、1 通りを止めた物なら withNormalMap と同じ鍵・流れる物は鍵を変え、2 通り目や流れの速さが違っても鍵が違う。
    @Test
    def testNormalLayersChangeKeyOnlyWhenTheyFlow(): Unit \ Assert =
        let withMaterial = (f: Scene3d.Material3d -> Scene3d.Material3d) -> {
            let i = paintedTriangle(false);
            let m = Scene3d.instanceFieldsOf(i)#material |> Option.map(f);
            sceneKeyOf(m |> Option.map(mm -> Scene3d.withMaterial(mm, i)) |> Option.getWithDefault(i))
        };
        let layer = (tiling: Float64, sy: Float64) -> { strength = 1.0, tiling = tiling, scroll = { x = 0.0, y = sy } };
        let flowing = (second: Option[Scene3d.NormalLayer], sy: Float64) -> withMaterial(Scene3d.withNormalLayers("tex3d:n", layer(1.0, sy), second));
        Assert.assertTrue(withMaterial(Scene3d.withNormalMap({ texture = "tex3d:n", strength = 1.0 })) == flowing(None, 0.0)
                          and flowing(None, 0.0) != flowing(None, 0.1) and flowing(None, 0.1) != flowing(None, 0.2)
                          and flowing(None, 0.1) != flowing(Some(layer(2.7, 0.0)), 0.1))

    // 影を落とさない置いた物は鍵を変え、真に戻せば付ける前と同じ鍵になる。
    @Test
    def testInstanceCastShadowsChangesKeyOnlyWhenOff(): Unit \ Assert =
        let plain = sceneKeyOf(paintedTriangle(false));
        let quiet = sceneKeyOf(paintedTriangle(false) |> Scene3d.withInstanceCastShadows(false));
        let back = sceneKeyOf(paintedTriangle(false) |> Scene3d.withInstanceCastShadows(false) |> Scene3d.withInstanceCastShadows(true));
        Assert.assertTrue(plain != quiet and plain == back)

    // 材質の半透明（blend）と両面（doubleSided）は、それぞれ鍵を変える（偽の時は何も書かない）。
    @Test
    def testMaterialBlendAndDoubleSidedChangeKey(): Unit \ Assert =
        let withMaterial = (f: Scene3d.Material3d -> Scene3d.Material3d) -> {
            let i = paintedTriangle(false);
            let m = Scene3d.instanceFieldsOf(i)#material |> Option.map(f);
            sceneKeyOf(m |> Option.map(mm -> Scene3d.withMaterial(mm, i)) |> Option.getWithDefault(i))
        };
        let plain = withMaterial(m -> m);
        let blended = withMaterial(Scene3d.withAlphaBlend(true));
        let sided = withMaterial(Scene3d.withDoubleSided(true));
        Assert.assertTrue(plain != blended and plain != sided and blended != sided
                          and plain == withMaterial(m -> m |> Scene3d.withAlphaBlend(false) |> Scene3d.withDoubleSided(false)))

    // 画素の模様で残す割合は 1（既定）なら鍵を変えず、0.5 なら変える。
    @Test
    def testComplementChangesKey(): Unit \ Assert =
        Assert.assertTrue(sceneKeyOf(paintedTriangle(false)) != sceneKeyOf(paintedTriangle(false) |> Scene3d.withDitherComplement(0.5)))

    @Test
    def testDitherOpacityChangesKeyOnlyWhenNotOne(): Unit \ Assert =
        let plain = sceneKeyOf(paintedTriangle(false));
        Assert.assertTrue(plain == sceneKeyOf(paintedTriangle(false) |> Scene3d.withDitherOpacity(1.0))
                          and plain != sceneKeyOf(paintedTriangle(false) |> Scene3d.withDitherOpacity(0.5)))

    // 風は外した材質なら風を付ける前と同じ鍵、付けた材質は鍵を変え、幅の違う風どうしも鍵が違う。
    @Test
    def testWindChangesKey(): Unit \ Assert =
        let withMaterial = (f: Scene3d.Material3d -> Scene3d.Material3d) -> {
            let i = paintedTriangle(false);
            let m = Scene3d.instanceFieldsOf(i)#material |> Option.map(f);
            sceneKeyOf(m |> Option.map(mm -> Scene3d.withMaterial(mm, i)) |> Option.getWithDefault(i))
        };
        let plain = withMaterial(m -> m);
        let windy = (strength: Float64) -> withMaterial(Scene3d.withWind({ strength = strength | Scene3d.defaultWind() }));
        Assert.assertTrue(plain == withMaterial(Scene3d.withWind(Scene3d.defaultWind()) >> Scene3d.withoutWorldPositionOffset)
                          and plain != windy(0.1) and windy(0.1) != windy(0.2))

    // cutout のしきい値は既定の 0.5 なら withCutout(true) と同じ鍵、0.3 なら変える。
    @Test
    def testCutoutThresholdChangesKeyOnlyOffDefault(): Unit \ Assert =
        let withMaterial = (f: Scene3d.Material3d -> Scene3d.Material3d) -> {
            let i = paintedTriangle(false);
            let m = Scene3d.instanceFieldsOf(i)#material |> Option.map(f);
            sceneKeyOf(m |> Option.map(mm -> Scene3d.withMaterial(mm, i)) |> Option.getWithDefault(i))
        };
        let cut = withMaterial(Scene3d.withCutout(true));
        Assert.assertTrue(cut == withMaterial(Scene3d.withAlphaCutoff(0.5)) and cut != withMaterial(Scene3d.withAlphaCutoff(0.3)))

    // 空（sky）を付けると鍵が変わり、曲がりだけが違っても鍵が変わる。
    @Test
    def testSkyChangesKey(): Unit \ Assert =
        let f = frame();
        let base = sceneAt(Mat4.identity());
        let sky = Scene3d.gradientSky({ r = 0.0, g = 0.0, b = 1.0 }, { r = 1.0, g = 1.0, b = 1.0 }, { r = 0.3, g = 0.2, b = 0.1 });
        let at = (s: Option[Scene3d.Sky3d]) -> keyOf(inputs(), { req = { scenes = { scene = { sky = s | base#scene } | base } :: Nil | f#req } | f });
        Assert.assertTrue(at(None) != at(Some(sky)) and at(Some(sky)) != at(Some(Scene3d.withSkyCurve(2.0, sky))))

    // MultiMesh の体の行列が 1 つ違えば鍵が変わり、同じ並びなら作り直しても同じ鍵になる。
    @Test
    def testMultiMeshTransformsChangeKey(): Unit \ Assert =
        let f = frame();
        let base = sceneAt(Mat4.identity());
        let crowd = (x: Float64) -> MultiMesh3d.build(redTriangle(), 3, i -> Mat4.translate(Vec3.v3(Int32.toFloat64(i) + x, 0.0, 2.0)));
        let at = (mm: MultiMesh3d.MultiMesh3d) -> keyOf(inputs(), { req = { scenes = { scene = { multiMeshes = mm :: Nil | base#scene } | base } :: Nil | f#req } | f });
        Assert.assertEq(expected = (true, false), (at(crowd(0.0)) == at(crowd(0.0)), at(crowd(0.0)) == at(crowd(0.5))))

    // 影を落とさない群れは鍵を変え、真に戻せば付ける前と同じ鍵になる。
    @Test
    def testMultiMeshCastShadowsChangesKeyOnlyWhenOff(): Unit \ Assert =
        let f = frame();
        let base = sceneAt(Mat4.identity());
        let crowd = MultiMesh3d.build(redTriangle(), 3, i -> Mat4.translate(Vec3.v3(Int32.toFloat64(i), 0.0, 2.0)));
        let at = (mm: MultiMesh3d.MultiMesh3d) -> keyOf(inputs(), { req = { scenes = { scene = { multiMeshes = mm :: Nil | base#scene } | base } :: Nil | f#req } | f });
        Assert.assertTrue(at(crowd) != at(MultiMesh3d.withCastShadows(false, crowd)) and at(crowd) == at(crowd |> MultiMesh3d.withCastShadows(false) |> MultiMesh3d.withCastShadows(true)))

    // 環境マップを付けると鍵が変わり、強さ・箱・絵が違っても鍵が変わる。None の鍵が付ける前と同じ字のままなのは、下の固定の鍵の比べ（Pinned）が守る。
    @Test
    def testEnvironmentMapChangesKey(): Unit \ Assert =
        let f = frame();
        let base = sceneAt(Mat4.identity());
        let panorama = (c: Int32) -> match Texture3d.fromArgb(2, 1, Vector#{ c, c }) {
            case Ok(t)  => t
            case Err(_) => bug!("TestDrawHash: 絵が作れない")
        };
        let env = Scene3d.environmentMap(panorama(-16777216));
        let at = (e: Option[Scene3d.EnvironmentMap]) -> keyOf(inputs(), { req = { scenes = { scene = { environmentMap = e | base#scene } | base } :: Nil | f#req } | f });
        let box = { min = Vec3.v3(-1.0, 0.0, -1.0), max = Vec3.v3(1.0, 2.0, 1.0), center = Vec3.zero() };
        Assert.assertTrue(at(None) != at(Some(env)) and at(Some(env)) != at(Some(Scene3d.withEnvironmentIntensity(0.5, env)))
                          and at(Some(env)) != at(Some(Scene3d.withEnvironmentBox(box, env)))
                          and at(Some(env)) != at(Some(Scene3d.environmentMap(panorama(-1)))))

    // 太陽を付けると鍵が変わり、向き・強さ・影の設定が違っても変わる。使わない太陽（intensity 0）は付けない時と同じ鍵（太陽なしと同じ絵なので使い回す）。
    @Test
    def testDirectionalLightChangesKey(): Unit \ Assert =
        let f = frame();
        let base = sceneAt(Mat4.identity());
        let at = (sun: Option[Scene3d.DirectionalLight]) ->
            keyOf(inputs(), { req = { scenes = { scene = { directionalLight = sun | base#scene } | base } :: Nil | f#req } | f });
        let sun = Scene3d.directionalLight(Vec3.v3(0.0, -1.0, 0.0));
        let shadowed = { shadow = Some(Scene3d.directionalShadow()) | sun };
        Assert.assertTrue(at(None) != at(Some(sun)) and at(Some(sun)) != at(Some({ intensity = 2.0 | sun }))
                          and at(Some(sun)) != at(Some(Scene3d.directionalLight(Vec3.v3(1.0, -1.0, 0.0))))
                          and at(Some(sun)) != at(Some(shadowed))
                          and at(Some(shadowed)) != at(Some({ shadow = Some({ mapSize = 512 | Scene3d.directionalShadow() }) | sun }))
                          and at(None) == at(Some({ intensity = 0.0 | sun })))

    // 点光源の影と Physical の光を付けると鍵が変わる（設定の違いでも変わる）。Physical では unitsPerMeter も鍵に入り、Legacy では入らない。
    /// 点光源の上限が同じなら、未指定、明示、範囲外の指定でハッシュは変わらない。
    @Test
    def testPointLightLimitUsesEffectiveValue(): Unit \ Assert =
        let f = frame();
        let base = sceneAt(Mat4.identity());
        let at = (limit: Option[Int32]) ->
            keyOf(inputs(), { req = { scenes = { scene = { maxPointLights = limit | base#scene } | base } :: Nil | f#req } | f });
        Assert.assertTrue(at(None) == at(Some(Scene3d.maxPointLights())) and at(None) == at(Some(99))
            and at(Some(0)) == at(Some(1)) and at(Some(1)) != at(Some(2)) and at(Some(2)) != at(None))

    @Test
    def testPointShadowsAndLightUnitsChangeKey(): Unit \ Assert =
        let f = frame();
        let base = sceneAt(Mat4.identity());
        let at = (s: Scene3d.Scene3dCmd -> Scene3d.Scene3dCmd) ->
            keyOf(inputs(), { req = { scenes = { scene = s(base#scene) | base } :: Nil | f#req } | f });
        let shadows = (m: Scene3d.PointShadowMap) -> (s: Scene3d.Scene3dCmd) -> { pointShadows = Some(m) | s };
        let physical = (upm: Float64) -> (s: Scene3d.Scene3dCmd) -> { unitsPerMeter = upm, lightUnits = Scene3d.LightUnits.Physical | s };
        let legacyUpm = (s: Scene3d.Scene3dCmd) -> { unitsPerMeter = 16.0 | s };
        let same = (s: Scene3d.Scene3dCmd) -> s;
        Assert.assertTrue(at(same) != at(shadows(Scene3d.pointShadowMap()))
                          and at(shadows(Scene3d.pointShadowMap())) != at(shadows({ mapSize = 256 | Scene3d.pointShadowMap() }))
                          and at(same) != at(physical(1.0)) and at(physical(1.0)) != at(physical(16.0))
                          and at(same) == at(legacyUpm))

    /// 場面を look の PS1 風の描き方にした時の鍵（None なら withPsx を通さない）。
    def psxKeyOf(look: Option[Scene3d.PsxLook]): String =
        let f = frame();
        let base = sceneAt(Mat4.identity());
        let scene = look |> Option.map(l -> { psx = l | base#scene }) |> Option.getWithDefault(base#scene);
        keyOf(inputs(), { req = { scenes = { scene = scene | base } :: Nil | f#req } | f })

    // PS1 風を切った場面の鍵は欄を足す前のまま（切った値の中身が違っても同じ）。
    @Test
    def testPsxOffKeepsTheKey(): Unit \ Assert =
        Assert.assertEq(expected = psxKeyOf(None), psxKeyOf(Some({ dither = Scene3d.DitherPattern.Bayer4x4 | Scene3d.psxOff() })))

    /// 場面の共通の値を values にした時の鍵。
    def sharedKeyOf(values: Map[String, Float64]): String =
        let f = frame();
        let base = sceneAt(Mat4.identity());
        keyOf(inputs(), { req = { scenes = { scene = Scene3d.withShaderParams(values, base#scene) | base } :: Nil | f#req } | f })

    // 共通の値が空の場面の鍵は欄を足す前のまま。
    @Test
    def testEmptyShaderParamsKeepTheKey(): Unit \ Assert =
        Assert.assertEq(expected = psxKeyOf(None), sharedKeyOf(Map.empty()))

    @Test
    def testShaderParamsChangeTheKey(): Unit \ Assert =
        let keys = List.map(sharedKeyOf, Map.empty() :: Map#{ "a" => 1.0 } :: Map#{ "a" => 2.0 } :: Map#{ "b" => 1.0 } :: Nil);
        Assert.assertEq(expected = 4, List.toSet(keys) |> Set.size)

    @Test
    def testPsxOnChangesTheKey(): Unit \ Assert =
        Assert.assertFalse(psxKeyOf(None) == psxKeyOf(Some(Scene3d.psxPreset())))

    @Test
    def testPsxValuesChangeTheKey(): Unit \ Assert =
        Assert.assertFalse(psxKeyOf(Some(Scene3d.psxPreset())) == psxKeyOf(Some({ vertexSnap = 2.0 | Scene3d.psxPreset() })))

    // pose の無い置いた物の鍵は、pose の欄を足す前の字のまま（3D の場面のキャッシュの PNG を塗り直させない）。
    @Test
    def testSceneKeyWithoutPoseIsPinned(): Unit \ Assert =
        let f = frame();
        Assert.assertEq(expected = "151fbef55535a0c492a4d7270203c209cda170eee7690866a677e08103ae9c9f", keyOf(inputs(), { req = { scenes = sceneAt(Mat4.identity()) :: Nil | f#req } | f }))

    // ビルボードの castShadows は鍵を変え、lit でない板の receiveShadows（効かない値）は鍵を変えない。
    @Test
    def testBillboardShadowFlagsInKey(): Unit \ Assert =
        let f = frame();
        let base = sceneAt(Mat4.identity());
        let board = Scene3d.billboard("chars", { position = Vec2.zero(), size = { x = 8.0, y = 8.0 } }, Vec3.v3(0.0, 0.0, 3.0), { x = 1.0, y = 1.0 });
        let at = (b: Scene3d.Billboard3d) -> keyOf(inputs(), { req = { scenes = { scene = { billboards = b :: Nil | base#scene } | base } :: Nil | f#req } | f });
        Assert.assertTrue(at(board) != at(board |> Scene3d.withCastShadows(true))
                          and at(Scene3d.unlit(board)) == at(Scene3d.unlit(board) |> Scene3d.withReceiveShadows(true)))

    // スポットの影の濃さ（strength）だけが違う場面は鍵が違う（shadow の欄を鍵に入れている）。
    @Test
    def testSpotShadowStrengthChangesKey(): Unit \ Assert =
        let f = frame();
        let base = sceneAt(Mat4.identity());
        let at = (strength: Float64) -> {
            let spot = { range = 8.0, shadow = Some({ mapSize = 64, bias = 0.005, pcfRadius = 1, strength = strength })
                       | Scene3d.spotLight(Vec3.v3(0.0, 4.0, 0.0), Vec3.zero(), 1.0) };
            keyOf(inputs(), { req = { scenes = { scene = { spotLights = spot :: Nil | base#scene } | base } :: Nil | f#req } | f })
        };
        Assert.assertTrue(at(0.5) != at(1.0))

    /// 影なしのスポット 1 本（innerFovY = None）を置いた場面の鍵。innerFovY の欄を足す前の字のまま（None は何も書かない）。
    def keyWithSpot(innerFovY: Option[Float64]): String =
        let f = frame();
        let base = sceneAt(Mat4.identity());
        let spot = { range = 8.0, innerFovY = innerFovY | Scene3d.spotLight(Vec3.v3(0.0, 4.0, 0.0), Vec3.zero(), 1.0) };
        keyOf(inputs(), { req = { scenes = { scene = { spotLights = spot :: Nil | base#scene } | base } :: Nil | f#req } | f })

    // innerFovY が None のスポットの場面の鍵は、欄を足す前の字のまま（使わない場面のキャッシュの PNG を塗り直させない）。
    @Test
    def testSceneKeyWithSpotWithoutInnerIsPinned(): Unit \ Assert =
        Assert.assertEq(expected = "05ce2e7a51dcf4839414376b526662f2e60d1e5358ccaa10aaad1ed07491a20f", keyWithSpot(None))

    /// engine のテストの資材 textured_two_materials.glb（emissive の無い 2 つの材質）を絵つきで読んで並べた場面の鍵。
    /// テストは .layers/engine_tools で流れる。
    def keyWithTexturedGlb(): String \ IO =
        let path = "../../engine/test/data/textured_two_materials.glb";
        let loaded = run Fs.FileRead.readBytes(path) |> Result.mapErr(e -> "${path}: 読めない（${e}）") |> Result.flatMap(Gltf.decodeWith(HeadlessLoad.stbDecoder(), Gltf.defaultLoadOptions(), None)) with Fs.FileRead.runWithIO;
        let model = match loaded {
            case Ok(m)  => m
            case Err(e) => bug!(e)
        };
        let instances = model#parts |> List.map(part -> {
            let placed = Scene3d.meshInstance(part#mesh, Mat4.translate(Vec3.v3(0.0, 0.0, 3.0)));
            part#material |> Option.map(m -> Scene3d.withMaterial(m, placed)) |> Option.getWithDefault(placed)
        });
        let base = sceneAt(Mat4.identity());
        let f = frame();
        keyOf(inputs(), { req = { scenes = { scene = { instances = instances, textures = model#textures | base#scene } | base } :: Nil | f#req } | f })

    // emissive の無い glb を loadTextured で読んだ場面の鍵は、glb の emissive を読む前の字のまま（spec 名が変わらない。metallic・roughness は既存の口では読まない。doubleSided は glb の値のまま材質に当たる）。
    @Test
    def testSceneKeyWithGlbWithoutEmissiveIsPinned(): Unit \ IO + Assert =
        Assert.assertEq(expected = "513056d8877c36c3e8f03c1341f3fb37e6cfb3c1d95371bc30f4c6a75bfebeed", keyWithTexturedGlb())

    /// 材質 m を付けた赤い三角形 1 つの場面の鍵。
    def keyWithMaterial(m: Scene3d.Material3d): String =
        let f = frame();
        keyOf(inputs(), { req = { scenes = sceneWith(Scene3d.meshInstance(redTriangle(), Mat4.identity()) |> Scene3d.withMaterial(m)) :: Nil | f#req } | f })

    // metallic・roughness の値・絵の有無・付けるかどうかが、描き出しの鍵に入る（入らないと、付けた物の古い絵が出る）。
    @Test
    def testMetallicRoughnessChangesKey(): Unit \ Assert =
        let plain = Scene3d.material(ShaderDoc.demoSurface());
        let glossy = Scene3d.withMetallicRoughness(0.5, 0.25, plain);
        Assert.assertEq(expected = (false, false, false, true),
            (keyWithMaterial(plain) == keyWithMaterial(glossy),
             keyWithMaterial(glossy) == keyWithMaterial(Scene3d.withMetallicRoughness(0.5, 0.75, plain)),
             keyWithMaterial(glossy) == keyWithMaterial(Scene3d.withMetallicRoughnessTexture("orm", glossy)),
             keyWithMaterial(plain) == keyWithMaterial(Scene3d.withoutMetallicRoughness(glossy))))

    // innerFovY を付けると鍵が変わる（縁のぼけ方が絵に出る）。
    @Test
    def testSpotInnerFovYChangesKey(): Unit \ Assert =
        Assert.assertTrue(keyWithSpot(None) != keyWithSpot(Some(0.3)))

    // ビルボードの絵の中身は鍵に入る（usedTextures にビルボードの名前が入る）。
    @Test
    def testBillboardTextureContentChangesKey(): Unit \ Assert =
        let f = frame();
        let base = sceneAt(Mat4.identity());
        let board = Scene3d.billboard("tree", { position = Vec2.zero(), size = { x = 8.0, y = 8.0 } }, Vec3.v3(0.0, 0.0, 2.0), { x = 1.0, y = 1.0 });
        let withBoard = { req = { scenes = { scene = { billboards = board :: Nil | base#scene } | base } :: Nil,
                                  texturePath = Map.insert("tree", "assets/tree.png", f#req#texturePath) | f#req } | f };
        let i = inputs();
        let filesWith = (sha: String) -> { files = Map.insert("assets/tree.png", sha, i#files) | i };
        Assert.assertTrue(keyOf(filesWith("x1"), withBoard) != keyOf(filesWith("x2"), withBoard))

    // 場面の絵と形の鍵は中身の SHA-256 で畳む: 1 画素違う絵・1 頂点違う形は鍵を変え、中身の同じ別の値は同じ鍵（64 bit の contentHash は書かない）。
    @Test
    def testSceneTextureAndMeshKeysFollowSha256(): Unit \ Assert =
        let f = frame();
        let base = sceneAt(Mat4.identity());
        let texture = (argb: Int32) -> match Texture3d.fromArgb(1, 1, Vector#{ argb }) {
            case Ok(t)  => t
            case Err(e) => bug!(e)
        };
        let withTexture = (t: Texture3d.Texture3d) -> keyOf(inputs(), { req = { scenes = { scene = { textures = t :: Nil | base#scene } | base } :: Nil | f#req } | f });
        let moved = Mesh3d.fromPolygons({ points = Vec3.v3(0.0, 1.0, 0.0) :: Vec3.v3(1.0, 1.0, 0.0) :: Vec3.v3(1.0, 0.5, 0.0) :: Nil,
                                          color = { r = 1.0, g = 0.0, b = 0.0 } } :: Nil);
        let withMesh = (m: Mesh3d.Mesh3d) -> keyOf(inputs(), { req = { scenes = sceneWith(Scene3d.meshInstance(m, Mat4.identity())) :: Nil | f#req } | f });
        Assert.assertEq(expected = (true, false, true, false),
            (withTexture(texture(1)) == withTexture(texture(1)), withTexture(texture(1)) == withTexture(texture(2)),
             withMesh(redTriangle()) == withMesh(redTriangle()), withMesh(redTriangle()) == withMesh(moved)))

    // ── 指紋が欠けたら鍵を作らない ──

    @Test
    def testMissingFileDigestGivesNoKey(): Unit \ Assert =
        let i = inputs();
        Assert.assertEq(expected = "none", keyOf({ files = Map.remove("assets/hero.png", i#files) | i }, frame()))

    @Test
    def testEmptyEngineGivesNoKey(): Unit \ Assert =
        Assert.assertEq(expected = "none", keyOf({ engine = "" | inputs() }, frame()))

    // ── アトラスの覚え（computeKeyCached）は computeKey と同じ鍵 ──

    def cachedKeyOf(cache: DrawHash.AtlasCache, f: DrawHash.Frame): String \ IO =
        DrawHash.computeKeyCached(cache, inputs(), DrawHash.PngEncoding.Plain, f)
            |> Option.map(DrawHash.toHex) |> Option.getWithDefault("none")

    @Test
    def testCachedKeyEqualsKey(): Unit \ IO + Assert =
        Assert.assertEq(expected = base(), cachedKeyOf(DrawHash.freshAtlasCache(), frame()))

    @Test
    def testCachedKeyFromRememberedAtlasEqualsKey(): Unit \ IO + Assert =
        let cache = DrawHash.freshAtlasCache();
        let f = frame();
        discard cachedKeyOf(cache, f);
        Assert.assertEq(expected = base(), cachedKeyOf(cache, f))

    @Test
    def testCachedKeyFollowsChangedAtlas(): Unit \ IO + Assert =
        let cache = DrawHash.freshAtlasCache();
        discard cachedKeyOf(cache, frame());
        let f = frame();
        let changed = { req = { fontAtlas = atlas(9.5) | f#req } | f };
        Assert.assertEq(expected = keyOf(inputs(), changed), cachedKeyOf(cache, changed))

    // ── 字の層 ──

    def styledFrame(width: Float64): DrawHash.Frame =
        let f = frame();
        let style = LayerStyle.outlined({ r = 0.0, g = 0.0, b = 0.0 }, width);
        let glyphs = Text.toLayerDrawables({ style = style, alpha = 1.0, rotation = 0.0 }, Text.make("A", atlas(8.0), 16.0), { x = 0.0, y = 0.0 });
        { req = { drawables = glyphs | f#req } | f }

    @Test
    def testLayerWidthChangesKey(): Unit \ Assert =
        Assert.assertEq(expected = (true, true),
            (keyOf(inputs(), styledFrame(2.0)) == keyOf(inputs(), styledFrame(2.0)), keyOf(inputs(), styledFrame(2.0)) != keyOf(inputs(), styledFrame(3.0))))
}
