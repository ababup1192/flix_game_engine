// ShadowmaskBake と CPU の描き手のベイクした影: ベイクした JSON と絵を書くこと・読み戻した影で受けた絵が影の地図の絵とほぼ同じこと・
// ベイクした物は地図ではなくベイクした値で受けること（影を落とした物を場面から外しても、ベイクした影は残る）・名前の重なりと 0 以下の設定と書けない道は誤り・
// CPU の描き手が 2 枚目の絵（channel 3〜5）を読むこと。
// 場面は 32×32（design・倍率 1）。2 × 2 の白い床の上に、灯りと床の間に小さな板（上と下の 2 面）を浮かべる。
mod TestShadowmaskBake {
    import java.awt.image.BufferedImage
    import java.io.File
    import java.nio.file.Files
    import javax.imageio.ImageIO

    def black(): Color = { r = 0.0, g = 0.0, b = 0.0 }

    def okOf(r: Result[String, a]): a = match r {
        case Ok(v)  => v
        case Err(e) => bug!(e)
    }

    def material(): Scene3d.Material3d =
        Scene3d.material({ name = "white", cycleRate = 0.0, bindings = Nil,
                           out = ShaderDoc.Out.Fill({ shade = ShaderDoc.Shade.Solid({ r = 1.0, g = 1.0, b = 1.0 }), alpha = ShaderDoc.Field.Const(1.0) }) })

    def camera(): Camera3d.Camera3d =
        { near = 0.1, far = 100.0 | Camera3d.camera(Vec3.v3(1.0, 4.0, -2.0), 0.0, 0.95, 1.0) }

    /// y の高さの、x と z が lo..hi の四角（up = 真なら上を向く・偽なら下を向く）。
    def quad(lo: Float64, hi: Float64, y: Float64, up: Bool): Mesh3d.Polygon =
        let points = Vec3.v3(lo, y, lo) :: Vec3.v3(lo, y, hi) :: Vec3.v3(hi, y, hi) :: Vec3.v3(hi, y, lo) :: Nil;
        { points = if (up) points else List.reverse(points), color = { r = 1.0, g = 1.0, b = 1.0 } }

    def placed(name: String, polygons: List[Mesh3d.Polygon]): Scene3d.Instance3d =
        Scene3d.meshInstance(Mesh3d.fromPolygons(polygons), Mat4.identity()) |> Scene3d.withMaterial(material()) |> Scene3d.withName(name)

    def floor(): Scene3d.Instance3d = placed("floor", quad(0.0, 2.0, 0.0, true) :: Nil)

    def lid(): Scene3d.Instance3d = placed("lid", quad(0.7, 1.3, 1.0, true) :: quad(0.7, 1.3, 1.0, false) :: Nil)

    def sceneOf(instances: List[Scene3d.Instance3d]): Scene3d.Scene3dCmd =
        { pointShadows = Some(Scene3d.pointShadowMap()), instances = instances,
          pointLights = { position = Vec3.v3(1.0, 2.2, 1.0), color = { r = 1.0, g = 1.0, b = 1.0 }, intensity = 2.0, range = 6.0 } :: Nil,
          environment = { ambient = { r = 0.1, g = 0.1, b = 0.1 } | Scene3d.scene(camera(), { x = 32.0, y = 32.0 })#environment }
          | Scene3d.scene(camera(), { x = 32.0, y = 32.0 }) }

    def render(scene: Scene3d.Scene3dCmd): BufferedImage \ IO =
        let req: SoftRaster.RasterReq =
            { drawables = Nil, polygons = Nil,
              design = { x = 32.0, y = 32.0 }, scale = 1, background = black(),
              texturePath = Map.empty(),
              fontTtf = "test/assets/Xolonium-Regular.ttf",
              fontAtlas = { textureName = "font_ui", fontSize = 16.0, textureSize = 256.0,
                            ascent = 12.0, descent = 4.0, lineGap = 0.0, effectRange = 0.0, glyphs = Map.empty() },
              outPath = "", shapeAntialias = true, textAntialias = true,
              scenes = { at = Vec2.zero(), clip = None, scene = scene } :: Nil, generated = Nil };
        SoftRaster.renderToImage(req, SoftRaster.noExtras())

    /// 2 枚の絵で、どれかの成分の差が limit（0..255）を超える画素の数。
    def differing(a: BufferedImage, b: BufferedImage, limit: Int32): Int32 \ IO =
        let channel = (p: Int32, shift: Int32) -> Int32.bitwiseAnd(Int32.logicalRightShift(dist = shift, p), 255);
        List.range(0, 32 * 32) |> List.count(k -> {
            let (pa, pb) = (a.getRGB(Int32.remainder(k, 32), k / 32), b.getRGB(Int32.remainder(k, 32), k / 32));
            List.exists(shift -> Int32.abs(channel(pa, shift) - channel(pb, shift)) > limit, 16 :: 8 :: 0 :: Nil)
        })

    /// 場面 scene をベイクして、書いた JSON と絵から読み戻したベイクした影。
    def bakeAndLoad(scene: Scene3d.Scene3dCmd): Scene3d.BakedShadows \ IO = unsafe { Read[Global], Write[Global] } as IO {
        let dir = Files.createTempDirectory("fge-shadowmask").toString();
        let result = okOf(ShadowmaskBake.bake({ texelSize = 0.1, path = "${dir}/room.json", maxChannels = 6 }, scene));
        let textures = result#images |> List.map(path -> {
            let img = ImageIO.read(new File(path));
            let (w, h) = (img.getWidth(), img.getHeight());
            let argb = Array.empty(Global, w * h);
            discard img.getRGB(0, 0, w, h, argb, 0, w);
            okOf(Texture3d.fromArgb(w, h, Array.toVector(argb)))
        });
        okOf(Scene3d.Internal.Baked.parse(Files.readString(new File(result#json).toPath()), textures))
    }

    @Test
    def testBakeWritesTheJsonAndOneImage(): Unit \ Assert + IO =
        let dir = Files.createTempDirectory("fge-shadowmask").toString();
        let result = okOf(ShadowmaskBake.bake({ texelSize = 0.1, path = "${dir}/room.json", maxChannels = 6 }, sceneOf(floor() :: lid() :: Nil)));
        Assert.assertEq(expected = (true, "${dir}/room_0.png" :: Nil, true),
            (new File(result#json).isFile(), result#images, List.forAll(p -> new File(p).isFile(), result#images)))

    @Test
    def testBakedShadowLooksLikeTheMap(): Unit \ Assert + IO =
        let scene = sceneOf(floor() :: lid() :: Nil);
        let baked = bakeAndLoad(scene);
        Assert.assertTrue(differing(render(scene), render(Scene3d.withBakedShadows(baked, scene)), 24) <= 32)

    @Test
    def testBakedFloorKeepsTheShadowOfARemovedLid(): Unit \ Assert + IO =
        let baked = bakeAndLoad(sceneOf(floor() :: lid() :: Nil));
        let bare = sceneOf(floor() :: Nil);
        Assert.assertTrue(differing(render(bare), render(Scene3d.withBakedShadows(baked, bare)), 24) >= 20)

    @Test
    def testSameNamesAreAnError(): Unit \ Assert + IO =
        let dir = Files.createTempDirectory("fge-shadowmask").toString();
        let twice = placed("floor", quad(3.0, 4.0, 0.0, true) :: Nil);
        Assert.assertTrue(Result.isErr(ShadowmaskBake.bake({ texelSize = 0.1, path = "${dir}/room.json", maxChannels = 6 }, sceneOf(floor() :: twice :: Nil))))

    @Test
    def testZeroTexelSizeIsAnError(): Unit \ Assert + IO =
        let dir = Files.createTempDirectory("fge-shadowmask").toString();
        Assert.assertTrue(Result.isErr(ShadowmaskBake.bake({ texelSize = 0.0, path = "${dir}/room.json", maxChannels = 6 }, sceneOf(floor() :: lid() :: Nil))))

    @Test
    def testUnwritablePathIsAnError(): Unit \ Assert + IO =
        Assert.assertTrue(Result.isErr(ShadowmaskBake.bake({ texelSize = 0.1, path = "/dev/null/fge-shadowmask/room.json", maxChannels = 6 }, sceneOf(floor() :: lid() :: Nil))))
}

// CPU の描き手のベイクした影（SoftRaster3d.PointShadows.litAt）: 2 枚目の絵（channel 3〜5）の成分を読み、灯りの濃さを掛ける。
mod SoftRaster3d.PointShadows.TestBakedPages {

    /// 2 × 2 の絵 1 枚（全部の画素が argb）。
    def page(argb: Int32): ShaderEval.TexData = { width = 2, height = 2, pixels = Vector.repeat(4, argb) }

    /// 灯りの枠の channel が channel の時の、ベイクした物の点の影の割合（1 枚目は白・2 枚目は r = 1・g = 0x80 / 255・b = 0x40 / 255）と、その灯りの濃さ。
    def bakedLitWith(channel: Int32): (Float64, Float64) =
        let camera = { near = 0.1, far = 100.0 | Camera3d.camera(Vec3.v3(1.0, 4.0, -2.0), 0.0, 0.95, 1.0) };
        let floor = Mesh3d.fromPolygons({ points = Vec3.v3(0.0, 0.0, 0.0) :: Vec3.v3(0.0, 0.0, 2.0) :: Vec3.v3(2.0, 0.0, 2.0) :: Vec3.v3(2.0, 0.0, 0.0) :: Nil,
                                          color = { r = 1.0, g = 1.0, b = 1.0 } } :: Nil);
        let scene = { pointShadows = Some(Scene3d.pointShadowMap()), instances = Scene3d.meshInstance(floor, Mat4.identity()) :: Nil,
                      pointLights = { position = Vec3.v3(1.0, 2.2, 1.0), color = { r = 1.0, g = 1.0, b = 1.0 }, intensity = 2.0, range = 6.0 } :: Nil
                      | Scene3d.scene(camera, { x = 32.0, y = 32.0 }) };
        let atlas = match Scene3d.PointShadows.atlasOf(Scene3d.Backend.pickLights(scene)) { case Some(a) => a case None => bug!("atlas が無い") };
        let light = match List.head(atlas#lights) { case Some(l) => l case None => bug!("灯りが無い") };
        let at = (i: Int32) -> i == light#pointIndex;
        let lights = Vector.range(0, Scene3d.maxPointLights()) |> Vector.map(i -> if (at(i)) Some((light, Vector.empty())) else None);
        let slots = Vector.range(0, Scene3d.maxPointLights()) |> Vector.map(i ->
            if (at(i)) { channel = channel, moving = false, readsMap = false, dynamicCasters = Nil } else Scene3d.Internal.Baked.unbakedSlot());
        let maps = SoftRaster3d.PointShadows.PointShadowMaps.PointShadowMaps(atlas, lights, { slots = slots, pages = Vector#{ page(-1), page(-32704) } });
        let lit = SoftRaster3d.PointShadows.litAt(Some(maps), Some((0.5, 0.5)), Vec3.v3(1.0, 0.0, 1.0), Vec3.v3(0.0, 1.0, 0.0), Vec3.v3(0.0, 1.0, 0.0));
        (Vector.get(light#pointIndex, lit), light#strength)

    @Test
    def testCpuReadsGreenOfTheSecondImageForChannelFour(): Unit \ Assert =
        let (lit, strength) = bakedLitWith(4);
        Assert.assertTrue(Float64.abs(lit - (1.0 - strength * (1.0 - 128.0 / 255.0))) < 1.0e-6)

    @Test
    def testCpuReadsBlueOfTheSecondImageForChannelFive(): Unit \ Assert =
        let (lit, strength) = bakedLitWith(5);
        Assert.assertTrue(Float64.abs(lit - (1.0 - strength * (1.0 - 64.0 / 255.0))) < 1.0e-6)
}
