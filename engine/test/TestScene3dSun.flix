// TestScene3dSun — 太陽の光（平行光源）の純粋な部品（Scene3d.Backend.directionalLightOf・directionalShadowOf）。
// 描き手が読む値の約束（使える太陽の決め方・影の地図の箱の決め方と丸め）を、GL と CPU の描き手に依らずに確かめる。

def sunCamera(eye: Vec3.Vec3, yaw: Float64, pitch: Float64): Camera3d.Camera3d =
    { eye = eye, yaw = yaw, pitch = pitch, fovY = 1.0, near = 0.5, far = 100.0, lensShift = Vec2.zero(), roll = 0.0 }

def sunShadowSettings(): Scene3d.DirectionalShadow =
    { mapSize = 256, bias = 0.05, normalBias = 1.0, pcfRadius = 1, strength = 0.8, distance = 40.0, casterReach = 20.0, snapCells = 0, softness = 0.0 }

def sunLightOf(shadow: Option[Scene3d.DirectionalShadow]): Scene3d.DirectionalLight =
    { shadow = shadow | Scene3d.directionalLight(Vec3.v3(0.3, -1.0, 0.4)) }

def sunTriangle(): Scene3d.Instance3d =
    Scene3d.meshInstance(Mesh3d.fromPolygons({ points = Vec3.v3(0.0, 0.0, 1.0) :: Vec3.v3(1.0, 0.0, 1.0) :: Vec3.v3(0.0, 1.0, 1.0) :: Nil,
                                               color = Color.rgb(1.0, 1.0, 1.0) } :: Nil), Mat4.identity())

def sunSceneWith(camera: Camera3d.Camera3d, light: Option[Scene3d.DirectionalLight]): Scene3d.Scene3dCmd =
    { instances = sunTriangle() :: Nil, directionalLight = light | Scene3d.scene(camera, { x = 160.0, y = 90.0 }) }

def sunSetupOf(scene: Scene3d.Scene3dCmd): Scene3d.SunShadowSetup =
    match Scene3d.Backend.directionalShadowOf(scene) {
        case Some(s) => s
        case None    => bug!("TestScene3dSun: 影の設定が作れない")
    }

def sunShadowScene(camera: Camera3d.Camera3d): Scene3d.Scene3dCmd =
    sunSceneWith(camera, Some(sunLightOf(Some(sunShadowSettings()))))

/// 向きの長さは問わず、使える太陽は長さ 1 の向きで返る。
@Test
def testSunDirectionIsNormalized(): Unit \ Assert =
    let scene = sunSceneWith(sunCamera(Vec3.zero(), 0.0, 0.0), Some({ direction = Vec3.v3(0.0, -3.0, 0.0) | sunLightOf(None) }));
    Assert.assertEq(expected = Some((0.0, -1.0, 0.0)), Scene3d.Backend.directionalLightOf(scene) |> Option.map(l -> (l#direction#x, l#direction#y, l#direction#z)))

/// 向きの長さが 0・NaN・有限でない物は太陽なし。
@Test
def testSunWithoutDirectionIsNone(): Unit \ Assert =
    let at = (d: Vec3.Vec3) -> Option.isEmpty(Scene3d.Backend.directionalLightOf(sunSceneWith(sunCamera(Vec3.zero(), 0.0, 0.0), Some({ direction = d | sunLightOf(None) }))));
    Assert.assertTrue(at(Vec3.zero()) and at(Vec3.v3(Float64.nan(), -1.0, 0.0)) and at(Vec3.v3(Float64.positiveInfinity(), -1.0, 0.0)))

/// intensity が 0 以下・NaN の太陽と、黒い太陽は太陽なし。
@Test
def testSunWithoutLightIsNone(): Unit \ Assert =
    let at = (l: Scene3d.DirectionalLight) -> Option.isEmpty(Scene3d.Backend.directionalLightOf(sunSceneWith(sunCamera(Vec3.zero(), 0.0, 0.0), Some(l))));
    Assert.assertTrue(at({ intensity = 0.0 | sunLightOf(None) }) and at({ intensity = -1.0 | sunLightOf(None) })
                      and at({ intensity = Float64.nan() | sunLightOf(None) }) and at({ color = Color.rgb(0.0, 0.0, 0.0) | sunLightOf(None) }))

/// 使わない太陽は理由を 1 行返し、使える太陽と太陽の無い場面は返さない。
@Test
def testSunWarningNamesWhyUnused(): Unit \ Assert =
    let warn = (l: Option[Scene3d.DirectionalLight]) -> Scene3d.Backend.directionalLightWarning(sunSceneWith(sunCamera(Vec3.zero(), 0.0, 0.0), l));
    Assert.assertTrue(Option.nonEmpty(warn(Some({ intensity = 0.0 | sunLightOf(None) }))) and Option.nonEmpty(warn(Some({ direction = Vec3.zero() | sunLightOf(None) })))
                      and Option.isEmpty(warn(Some(sunLightOf(None)))) and Option.isEmpty(warn(None)))

/// 影の地図は、Output.Depth・置いた物の無い場面・mapSize 0 以下・太陽なし・distance が near 以下では作らない。
@Test
def testNoShadowMapWhenUnused(): Unit \ Assert =
    let camera = sunCamera(Vec3.zero(), 0.0, 0.0);
    let base = sunShadowScene(camera);
    let none = (s: Scene3d.Scene3dCmd) -> Option.isEmpty(Scene3d.Backend.directionalShadowOf(s));
    Assert.assertTrue(none({ output = Scene3d.Output.Depth({ near = 0.0, range = 10.0 }) | base }) and none({ instances = Nil | base })
                      and none(sunSceneWith(camera, Some(sunLightOf(Some({ mapSize = 0 | sunShadowSettings() })))))
                      and none(sunSceneWith(camera, None)) and none(sunSceneWith(camera, Some(sunLightOf(None))))
                      and none(sunSceneWith(camera, Some(sunLightOf(Some({ distance = 0.5 | sunShadowSettings() })))))
                      and Option.nonEmpty(Scene3d.Backend.directionalShadowOf(base)))

/// distance はカメラの far で頭打ち（min(distance, far)）になり、薄める幅はその 1 割。
@Test
def testShadowDistanceIsCappedByFar(): Unit \ Assert =
    let at = (d: Float64) -> sunSetupOf(sunSceneWith(sunCamera(Vec3.zero(), 0.0, 0.0), Some(sunLightOf(Some({ distance = d | sunShadowSettings() })))));
    Assert.assertEq(expected = (100.0, 10.0, 30.0, 3.0), (at(500.0)#distance, at(500.0)#fadeWidth, at(30.0)#distance, at(30.0)#fadeWidth))

/// 箱は、カメラの視錐台の near..distance の部分の 8 つの角を全部入れる（x・y・z とも NDC の −1..1 の中）。向き・位置を替えても同じ。
@Test
def testShadowBoxHoldsTheFrustumSlice(): Unit \ Assert =
    let holds = (camera: Camera3d.Camera3d) -> {
        let scene = sunShadowScene(camera);
        let setup = sunSetupOf(scene);
        let tanHalf = Num.sin(camera#fovY / 2.0) / Num.cos(camera#fovY / 2.0);
        let aspect = Scene3d.aspectOf(scene);
        let corners = (camera#near :: setup#distance :: Nil) |> List.flatMap(d -> {
            let center = Vec3.add(camera#eye, Vec3.mul(Camera3d.forward(camera), d));
            let right = Vec3.mul(Camera3d.right(camera), d * tanHalf * aspect);
            let upward = Vec3.mul(Camera3d.up(camera), d * tanHalf);
            (1.0 :: -1.0 :: Nil) |> List.flatMap(sx -> (1.0 :: -1.0 :: Nil) |> List.map(sy -> Vec3.add(center, Vec3.add(Vec3.mul(right, sx), Vec3.mul(upward, sy)))))
        });
        corners |> List.forAll(c -> {
            let p = Mat4.apply(setup#matrix, c);
            Float64.abs(p#x) <= 1.0 + 1.0e-9 and Float64.abs(p#y) <= 1.0 + 1.0e-9 and Float64.abs(p#z) <= 1.0 + 1.0e-9
        })
    };
    Assert.assertTrue(holds(sunCamera(Vec3.v3(3.0, 2.0, -5.0), 0.0, 0.0)) and holds(sunCamera(Vec3.v3(-40.0, 8.0, 12.0), 2.1, 0.6))
                      and holds(sunCamera(Vec3.v3(0.0, 30.0, 0.0), -1.3, -0.4)))

/// 箱の横の半径 r は、カメラを回しても動かしても変わらない（地図の 1 画素の幅が一定）。
@Test
def testShadowRadiusIsIndependentOfCameraPose(): Unit \ Assert =
    let radiusOf = (camera: Camera3d.Camera3d) -> sunSetupOf(sunShadowScene(camera))#radius;
    let a = radiusOf(sunCamera(Vec3.zero(), 0.0, 0.0));
    Assert.assertTrue(Float64.abs(a - radiusOf(sunCamera(Vec3.v3(5.0, 9.0, -3.0), 1.9, 0.5))) < 1.0e-9
                      and Float64.abs(a - radiusOf(sunCamera(Vec3.v3(-20.0, 1.0, 7.0), -2.8, -0.7))) < 1.0e-9 and a > 0.0)

/// カメラを平行移動しても、world の 1 点の地図の座標 × mapSize の小数部分が変わらない（地図の画素の格子に丸めてあるのでちらつかない）。
@Test
def testShadowMapSnapsToTexelGrid(): Unit \ Assert =
    let fractionOf = (camera: Camera3d.Camera3d) -> {
        let setup = sunSetupOf(sunShadowScene(camera));
        let p = Mat4.apply(setup#matrix, Vec3.v3(3.1, 0.7, 4.2));
        let size = Int32.toFloat64(setup#mapSize);
        let u = (p#x * 0.5 + 0.5) * size;
        let v = (p#y * 0.5 + 0.5) * size;
        (u - Float64.floor(u), v - Float64.floor(v))
    };
    let (u0, v0) = fractionOf(sunCamera(Vec3.v3(0.0, 2.0, 0.0), 0.4, 0.2));
    let (u1, v1) = fractionOf(sunCamera(Vec3.v3(0.37, 2.11, 0.53), 0.4, 0.2));
    let (u2, v2) = fractionOf(sunCamera(Vec3.v3(7.9, 1.3, -4.6), 0.4, 0.2));
    let same = (a: Float64, b: Float64) -> Float64.abs(a - b) < 1.0e-6 or Float64.abs(Float64.abs(a - b) - 1.0) < 1.0e-6;
    Assert.assertTrue(same(u0, u1) and same(v0, v1) and same(u0, u2) and same(v0, v2))

/// bias と normalBias は world の長さ: depthBias = bias / 奥行きの幅（casterReach + 2r）・normalShift = normalBias × 地図の 1 画素の幅（2r / mapSize）。
@Test
def testShadowBiasesAreWorldLengths(): Unit \ Assert =
    let setup = sunSetupOf(sunShadowScene(sunCamera(Vec3.zero(), 0.0, 0.0)));
    let settings = sunShadowSettings();
    let span = settings#casterReach + 2.0 * setup#radius;
    let texel = 2.0 * setup#radius / Int32.toFloat64(setup#mapSize);
    Assert.assertTrue(Float64.abs(setup#depthBias * span - settings#bias) < 1.0e-12 and Float64.abs(setup#normalShift - settings#normalBias * texel) < 1.0e-12)

/// mapSize と pcfRadius は上限で頭打ちになる。
@Test
def testShadowSettingsAreClamped(): Unit \ Assert =
    let big = { mapSize = 100000, pcfRadius = 100 | sunShadowSettings() };
    let setup = sunSetupOf(sunSceneWith(sunCamera(Vec3.zero(), 0.0, 0.0), Some(sunLightOf(Some(big)))));
    Assert.assertEq(expected = (Scene3d.shadowLimits()#mapSize, Scene3d.shadowLimits()#pcfRadius), (setup#mapSize, setup#pcfRadius))

/// スポットの影の地図の目の near は far / 100（1 まで）: 卓上の range 3 の灯りは 0.03（1 = 1 m の部屋で光から 1 m 以内の物も影を落とす）・range 200 は 1。
@Test
def testSpotShadowNearFollowsRange(): Unit \ Assert =
    let spotOf = (range: Float64) -> { range = range | Scene3d.spotLight(Vec3.v3(0.0, 1.4, 0.0), Vec3.v3(0.5, 1.0, 0.2), 1.2) };
    Assert.assertEq(expected = (0.03, 1.0), (Scene3d.Backend.shadowCamera(spotOf(3.0))#near, Scene3d.Backend.shadowCamera(spotOf(200.0))#near))

/// スポットの影の bias は near が 1 の光（range 200）ではそのまま・range 8（near 0.08）では bias × 0.08 × 7 / 7.92 に縮める。
@Test
def testSpotShadowBiasScalesWithNear(): Unit \ Assert =
    let spotOf = (range: Float64) -> { range = range | Scene3d.spotLight(Vec3.v3(0.0, 3.0, 0.0), Vec3.zero(), 1.0) };
    let scaled = Scene3d.Backend.spotShadowDepthBiasOf(spotOf(8.0), 0.005);
    Assert.assertTrue(Scene3d.Backend.spotShadowDepthBiasOf(spotOf(200.0), 0.005) == 0.005 and Float64.abs(scaled - 0.005 * 0.08 * 7.0 / 7.92) < 1.0e-12)

// ════════════════════════════════════════════════════════════════════
// 箱を粗い格子で動かす（snapCells）
// ════════════════════════════════════════════════════════════════════

/// 格子の細かさ n の影の設定（ほかは sunShadowSettings）。
def snappedSettings(n: Int32): Scene3d.DirectionalShadow = { snapCells = n | sunShadowSettings() }

/// 目を eye に置いて +z を向く、格子の細かさ n の場面の光の行列（列の並び）。
def snappedMatrixAt(n: Int32, eye: Vec3.Vec3): Vector[Float64] =
    let scene = sunSceneWith(sunCamera(eye, 0.0, 0.0), Some(sunLightOf(Some(snappedSettings(n)))));
    Mat4.toColumns(sunSetupOf(scene)#matrix)

/// 光の目の横の向き（太陽の向き (0.3, −1, 0.4) を水平にして 90 度回した world の向き。光の行列の x と平行）。
def lightSideways(): Vec3.Vec3 =
    let flat = Num.sqrt(0.3 * 0.3 + 0.4 * 0.4);
    Vec3.v3(0.4 / flat, 0.0, -0.3 / flat)

/// 目を光の目の横へ step ずつ count 回動かした時の、違う光の行列の数。
def distinctMatricesAlong(n: Int32, step: Float64, count: Int32): Int32 =
    let side = lightSideways();
    List.range(0, count) |> List.map(k -> snappedMatrixAt(n, Vec3.mul(side, Int32.toFloat64(k) * step))) |> List.toSet |> Set.size

/// n = 0 の箱は球の半径のまま・格子は地図の 1 画素（今までと同じ丸め）。
@Test
def testZeroSnapCellsKeepsTexelSnapping(): Unit \ Assert =
    let (r, size) = (44.6, 256);
    Assert.assertEq(expected = (r, 2.0 * r / 256.0, 2.0 * r / 256.0), Scene3d.Internal.SunShadow.boxOf(r, size, 0))

/// 半径の段階は 2 の累乗の 1/8 刻みへ切り上げる（44.6 → 48・32 → 32・0.7 → 0.75）。
@Test
def testRadiusStepRoundsUpToEighthsOfPowerOfTwo(): Unit \ Assert =
    let at = Scene3d.Internal.SunShadow.radiusStepOf;
    Assert.assertEq(expected = (48.0, 32.0, 0.75), (at(44.6), at(32.0), at(0.7)))

/// n = 2 の箱の格子は半径の段階の半分以下で、地図の 1 画素の整数倍（48 の段階・256 画素 → 1 画素 0.5625・格子 42 画素 = 23.625）。
@Test
def testSnapCellIsWholeTexels(): Unit \ Assert =
    let (_, texel, cell) = Scene3d.Internal.SunShadow.boxOf(44.6, 256, 2);
    Assert.assertEq(expected = (0.5625, 23.625), (texel, cell))

/// n = 2 なら、目を 0.5 ずつ 10 回（格子 23.625 より短い 4.5）動かしても、光の行列は格子を 1 回またぐ所でしか替わらない（2 つまで）。
@Test
def testMatrixStaysInsideCell(): Unit \ Assert =
    Assert.assertTrue(distinctMatricesAlong(2, 0.5, 10) <= 2)

/// n = 0 なら、同じ動きで光の行列は 1 画素（約 0.35）ごとに替わる（10 回のうち半分より多く替わる）。
@Test
def testZeroSnapCellsMovesEveryTexel(): Unit \ Assert =
    Assert.assertTrue(distinctMatricesAlong(0, 0.5, 10) > 5)

/// n = 2 なら、目を格子より長く（30 ずつ）動かすたびに光の行列が替わる。
@Test
def testMatrixChangesAcrossCells(): Unit \ Assert =
    Assert.assertEq(expected = 5, distinctMatricesAlong(2, 30.0, 5))

/// n = 2 なら、影の距離を 40 から 41 へ少し延ばしても（半径の段階が同じ 48 のまま）光の行列は同じ。
@Test
def testSmallDistanceChangeKeepsMatrix(): Unit \ Assert =
    let at = (d: Float64) -> {
        let light = sunLightOf(Some({ distance = d | snappedSettings(2) }));
        Mat4.toColumns(sunSetupOf(sunSceneWith(sunCamera(Vec3.v3(3.0, 1.0, -2.0), 0.4, -0.2), Some(light)))#matrix)
    };
    Assert.assertEq(expected = at(40.0), at(41.0))

/// n = 4 なら、どの目の位置と向きでも、視錐台の near から影の距離までの 8 つの角が箱（光の clip の −1..1）の内側にある。
@Test
def testFrustumCornersStayInsideSnappedBox(): Unit \ Assert =
    let cams = List.range(0, 12) |> List.map(k -> {
        let t = Int32.toFloat64(k);
        sunCamera(Vec3.v3(t * 3.7 - 20.0, 1.0 + t * 0.3, t * 2.9 - 15.0), t * 0.53, t * 0.07 - 0.4)
    });
    let inside = (cam: Camera3d.Camera3d) -> {
        let scene = sunSceneWith(cam, Some(sunLightOf(Some(snappedSettings(4)))));
        let m = sunSetupOf(scene)#matrix;
        let aspect = Scene3d.aspectOf(scene);
        let tanHalf = Num.sin(cam#fovY / 2.0) / Num.cos(cam#fovY / 2.0);
        let corners = (cam#near :: sunShadowSettings()#distance :: Nil) |> List.flatMap(d ->
            (-1.0 :: 1.0 :: Nil) |> List.flatMap(kx -> (-1.0 :: 1.0 :: Nil) |> List.map(ky ->
                Vec3.add(cam#eye, Vec3.add(Vec3.mul(Camera3d.forward(cam), d),
                    Vec3.add(Vec3.mul(Camera3d.right(cam), kx * tanHalf * aspect * d), Vec3.mul(Camera3d.up(cam), ky * tanHalf * d)))))));
        corners |> List.forAll(p -> {
            let q = Mat4.apply(m, p);
            Float64.abs(q#x) <= 1.0 and Float64.abs(q#y) <= 1.0 and Float64.abs(q#z) <= 1.0
        })
    };
    Assert.assertTrue(List.forAll(inside, cams))

/// softness > 0 の時だけ softnessScale が正で、preloadVariantOf#softShadows が真になり、鍵に +pcss が付く。
@Test
def testSoftnessEnablesPcssVariant(): Unit \ Assert =
    let cam = sunCamera(Vec3.zero(), 0.0, 0.0);
    let plain = sunShadowScene(cam);
    let soft = sunSceneWith(cam, Some(sunLightOf(Some({ softness = 0.05 | sunShadowSettings() }))));
    let vPlain = Scene3d.preloadVariantOf(plain);
    let vSoft = Scene3d.preloadVariantOf(soft);
    Assert.assertTrue(sunSetupOf(plain)#softnessScale == 0.0 and sunSetupOf(soft)#softnessScale > 0.0
                      and not vPlain#softShadows and vSoft#softShadows
                      and not String.contains(substr = "+pcss", Scene3d.Backend.preloadVariantKey(vPlain))
                      and String.contains(substr = "+pcss", Scene3d.Backend.preloadVariantKey(vSoft)))
