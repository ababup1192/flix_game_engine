// SoftRaster3d が不透明の写しを作り、写しを読む材質（SceneColor・SceneDepthDifference）を写しの後に塗る道。
// 場面は side × side（倍率 1）。カメラは原点で +Z を向き（画角 90 度）、背景は黒。環境光だけを白にして、材質の色（albedo）がそのまま出るようにする。
mod TestSoftRaster3dOpaqueCopy {
    import java.awt.image.BufferedImage

    def side(): Int32 = 32

    def gray(v: Float64): Color = { r = v, g = v, b = v }

    def fill(shade: ShaderDoc.Shade, alpha: ShaderDoc.Field): Scene3d.Material3d =
        Scene3d.material({ name = "copy", cycleRate = 0.0, bindings = Nil, out = ShaderDoc.Out.Fill({ shade = shade, alpha = alpha }) })
            |> Scene3d.withDoubleSided(true)

    def quad(x0: Float64, x1: Float64, y0: Float64, y1: Float64, z: Float64): Mesh3d.Mesh3d =
        Mesh3d.fromPolygons({ points = Vec3.v3(x0, y1, z) :: Vec3.v3(x1, y1, z) :: Vec3.v3(x1, y0, z) :: Vec3.v3(x0, y0, z) :: Nil, color = gray(1.0) } :: Nil)

    def floorMesh(y: Float64): Mesh3d.Mesh3d =
        Mesh3d.fromPolygons({ points = Vec3.v3(-8.0, y, 2.0) :: Vec3.v3(8.0, y, 2.0) :: Vec3.v3(8.0, y, 12.0) :: Vec3.v3(-8.0, y, 12.0) :: Nil, color = gray(1.0) } :: Nil)

    def placed(mesh: Mesh3d.Mesh3d, m: Scene3d.Material3d): Scene3d.Instance3d =
        Scene3d.meshInstance(mesh, Mat4.identity()) |> Scene3d.withMaterial(m)

    def sceneOf(instances: List[Scene3d.Instance3d]): Scene3d.Scene3dCmd =
        let base = Scene3d.scene({ eye = Vec3.zero(), yaw = 0.0, pitch = 0.0, fovY = 1.5707963267948966, near = 0.1, far = 100.0, lensShift = Vec2.zero(), roll = 0.0 },
                                 { x = Int32.toFloat64(side()), y = Int32.toFloat64(side()) });
        { instances = instances, environment = { ambient = gray(1.0), hemisphere = 0.0 | base#environment } | base }

    def redAt(img: BufferedImage, y: Int32): Int32 \ IO = Int32.bitwiseAnd(Int32.logicalRightShift(dist = 16, img.getRGB(16, y)), 255)

    def greenAt(img: BufferedImage, y: Int32): Int32 \ IO = Int32.bitwiseAnd(Int32.logicalRightShift(dist = 8, img.getRGB(16, y)), 255)

    /// 奥の壁の上半分は赤・下半分は緑。
    def wall(): List[Scene3d.Instance3d] =
        placed(quad(-8.0, 8.0, 0.0, 8.0, 6.0), fill(ShaderDoc.Shade.Solid(Color.rgb(1.0, 0.0, 0.0)), ShaderDoc.Field.Const(1.0))) ::
        placed(quad(-8.0, 8.0, -8.0, 0.0, 6.0), fill(ShaderDoc.Shade.Solid(Color.rgb(0.0, 1.0, 0.0)), ShaderDoc.Field.Const(1.0))) :: Nil

    /// 手前のガラスの板（光を当てず、写しの色をそのまま発光に出す）。
    def glass(): Scene3d.Instance3d =
        let behind = (c: ShaderDoc.TexChan) -> ShaderDoc.Field.SceneColor({ chan = c, refraction = 0.0, dx = ShaderDoc.Field.Const(0.0), dy = ShaderDoc.Field.Const(0.0) });
        placed(quad(-3.0, 3.0, -3.0, 3.0, 3.0),
               fill(ShaderDoc.Shade.Solid(gray(0.0)), ShaderDoc.Field.Const(1.0))
                   |> Scene3d.withEmission(ShaderDoc.Shade.Rgb({ r = behind(ShaderDoc.TexChan.R), g = behind(ShaderDoc.TexChan.G), b = behind(ShaderDoc.TexChan.B) })))

    /// 歪めないガラスは奥の壁をそのまま映す（上が赤・下が緑。写しの行の向きが逆なら入れ替わる）。
    @Test
    def testGlassShowsTheWallBehind(): Unit \ {Assert, IO} =
        let img = TestSoftRaster3dSupport.renderOn(side(), sceneOf(wall() ::: (glass() :: Nil)));
        Assert.assertEq(expected = (true, true), (redAt(img, 12) > 200 and greenAt(img, 12) < 20, greenAt(img, 20) > 200 and redAt(img, 20) < 20))

    /// デカールの板は写しの前に塗るので、ガラス越しにも見える（写しの後に塗ると、ガラスは壁の赤を映す）。
    @Test
    def testDecalIsSeenThroughTheGlass(): Unit \ {Assert, IO} =
        let decal = placed(quad(-4.0, 4.0, 0.5, 4.0, 5.9),
                           Scene3d.Internal.MaterialFlags.withDecal(fill(ShaderDoc.Shade.Solid(Color.rgb(0.0, 0.0, 1.0)), ShaderDoc.Field.Const(1.0)) |> Scene3d.withAlphaBlend(true)));
        let img = TestSoftRaster3dSupport.renderOn(side(), sceneOf(wall() ::: (decal :: glass() :: Nil)));
        let blue = Int32.bitwiseAnd(img.getRGB(16, 12), 255);
        Assert.assertEq(expected = (true, true), (blue > 200, redAt(img, 12) < 20))

    /// 写しを読む不透明の板は深度を書く: 手前の不透明の板が隠した所には、後ろのガラスを塗らない。
    @Test
    def testOpaqueInFrontHidesTheGlass(): Unit \ {Assert, IO} =
        let blocker = placed(quad(-8.0, 8.0, -8.0, 8.0, 2.0), fill(ShaderDoc.Shade.Solid(Color.rgb(0.0, 0.0, 1.0)), ShaderDoc.Field.Const(1.0)));
        let img = TestSoftRaster3dSupport.renderOn(side(), sceneOf(blocker :: glass() :: wall()));
        Assert.assertEq(expected = (true, true), (redAt(img, 12) < 20, greenAt(img, 12) < 20))

    /// 柔らかい粒子: 煙の板は床との距離が近い所ほど薄くなり、床の下に隠れた所は塗られない。
    @Test
    def testSmokeFadesWhereItTouchesTheFloor(): Unit \ {Assert, IO} =
        let smoke = placed(quad(-8.0, 8.0, -1.5, 1.0, 5.0),
                           fill(ShaderDoc.Shade.Solid(gray(0.9)), ShaderDoc.Field.Smoothstep({ lo = 0.0, hi = 3.0, of = ShaderDoc.Field.SceneDepthDifference({ vertical = false }) }))
                               |> Scene3d.withAlphaBlend(true));
        let floor = placed(floorMesh(-1.0), fill(ShaderDoc.Shade.Solid(gray(0.0)), ShaderDoc.Field.Const(1.0)));
        let img = TestSoftRaster3dSupport.renderOn(side(), sceneOf(smoke :: floor :: Nil));
        // 行 14 は床が奥に無い（距離 1000 で全部残る）・行 18 は床まで約 1.4（α は約半分）・行 19 は床の面より下で床に隠れる。
        let (open, touching, hidden) = (redAt(img, 14), redAt(img, 18), redAt(img, 19));
        Assert.assertTrue(open > 200 and touching > 0 and touching < open - 50 and hidden == 0)
}
