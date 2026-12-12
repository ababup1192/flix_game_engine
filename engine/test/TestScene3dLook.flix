// TestScene3dLook — 3D の場面の見た目の口（空のグラデーション・半透明の描く順・材質の半透明と両面）の純粋な部品。
// GL と CPU の描き手が同じこの式と並びを使うので、ここで値を固める。

/// 真上が青・地平が白・真下が茶の空。
def threeColorSky(): Scene3d.Sky3d =
    Scene3d.gradientSky(Color.rgb(0.0, 0.0, 1.0), Color.rgb(1.0, 1.0, 1.0), Color.rgb(0.5, 0.25, 0.0))

/// 原点の 1 辺 2 の四角を at に置いた物（材質は spec だけ）。
def quadAt(at: Vec3.Vec3, name: String): Scene3d.Instance3d =
    let quad = { points = Vec3.v3(-1.0, -1.0, 0.0) :: Vec3.v3(-1.0, 1.0, 0.0) :: Vec3.v3(1.0, 1.0, 0.0) :: Vec3.v3(1.0, -1.0, 0.0) :: Nil,
                 color = Color.rgb(1.0, 1.0, 1.0) };
    let spec: ShaderDoc.Spec = { name = name, cycleRate = 0.0, bindings = Nil,
                                 out = ShaderDoc.Out.Fill({ shade = ShaderDoc.Shade.Solid(Color.rgb(1.0, 0.0, 0.0)), alpha = ShaderDoc.Field.Const(0.5) }) };
    Scene3d.meshInstance(Mesh3d.fromPolygons(quad :: Nil), Mat4.translate(at))
        |> Scene3d.withMaterial(Scene3d.material(spec) |> Scene3d.withAlphaBlend(true))

/// 置いた物の材質の spec の名前。
def nameOf(i: Scene3d.Instance3d): String =
    Scene3d.instanceFieldsOf(i)#material |> Option.map(m -> Scene3d.materialFieldsOf(m)#spec#name) |> Option.getWithDefault("")

// ════════════════════════════════════════════════════════════════════
// 空
// ════════════════════════════════════════════════════════════════════

/// 0 以下・NaN の曲がりは 1 として描く。
@Test
def testSkyCurveFallsBackToOne(): Unit \ Assert =
    let curveOf = (c: Float64) -> Scene3d.Backend.skyCurveOf(Scene3d.withSkyCurve(c, threeColorSky()));
    Assert.assertEq(expected = (1.0, 1.0, 1.0), (curveOf(0.0), curveOf(-2.0), curveOf(Float64.nan())))

/// 画面の真ん中（NDC の 0, 0）の向きは見ている向き。
@Test
def testSkyDirectionAtCenterIsForward(): Unit \ Assert =
    let camera = { eye = Vec3.zero(), yaw = 0.3, pitch = 0.4, fovY = 1.0, near = 0.1, far = 100.0, lensShift = Vec2.zero(), roll = 0.0 };
    let basis = Scene3d.Backend.skyBasisOf(Scene3d.scene(camera, { x = 320.0, y = 180.0 }));
    Assert.assertTrue(Vec3.distanceSquared(Scene3d.Backend.skyDirectionOf(basis, { x = 0.0, y = 0.0 }), Camera3d.forward(camera)) < 1.0e-12)

/// 見下ろし 20° の場面で、地平（向きの y が 0）は画面の真ん中より上の NDC の y = tan(20°) / tan(fovY / 2) に来る。
@Test
def testSkyHorizonRowFollowsPitch(): Unit \ Assert =
    let pitch = 20.0 * Num.pi() / 180.0;
    let camera = { eye = Vec3.zero(), yaw = 0.0, pitch = pitch, fovY = 1.0, near = 0.1, far = 100.0, lensShift = Vec2.zero(), roll = 0.0 };
    let basis = Scene3d.Backend.skyBasisOf(Scene3d.scene(camera, { x = 320.0, y = 180.0 }));
    let ndcY = (Num.sin(pitch) / Num.cos(pitch)) / (Num.sin(0.5) / Num.cos(0.5));
    Assert.assertTrue(Float64.abs(Scene3d.Backend.skyDirectionOf(basis, { x = 0.0, y = ndcY })#y) < 1.0e-9)

/// レンズシフトのある水平のカメラでも、空の画素の向きは screenPointToRay と同じ（画面の真ん中の行が地平より下を向く）。
@Test
def testSkyDirectionFollowsLensShift(): Unit \ Assert =
    let camera = { eye = Vec3.zero(), yaw = 0.2, pitch = 0.0, fovY = 1.0, near = 0.1, far = 100.0, lensShift = Vec2.v2(0.05, -0.4), roll = 0.0 };
    let size = { x = 320.0, y = 180.0 };
    let basis = Scene3d.Backend.skyBasisOf(Scene3d.scene(camera, size));
    let sky = Scene3d.Backend.skyDirectionOf(basis, { x = 0.5, y = -0.25 });
    let ray = Ray3d.direction(Camera3d.screenPointToRay(camera, size, { x = 240.0, y = 112.5 }));
    Assert.assertTrue(Vec3.distanceSquared(sky, ray) < 1.0e-12)

/// 空なしの場面は scene の既定。
@Test
def testSceneHasNoSkyByDefault(): Unit \ Assert =
    Assert.assertTrue(Option.isEmpty(Scene3d.scene({ eye = Vec3.zero(), yaw = 0.0, pitch = 0.0, fovY = 1.0, near = 0.1, far = 100.0, lensShift = Vec2.zero(), roll = 0.0 },
                                                   { x = 10.0, y = 10.0 })#sky))

/// sky と background が両方ある時だけ知らせる。
@Test
def testSkyWarningOnlyWhenBothAreSet(): Unit \ Assert =
    let base = Scene3d.scene({ eye = Vec3.zero(), yaw = 0.0, pitch = 0.0, fovY = 1.0, near = 0.1, far = 100.0, lensShift = Vec2.zero(), roll = 0.0 }, { x = 10.0, y = 10.0 });
    let withSky = { sky = Some(threeColorSky()) | base };
    let both = { environment = { background = Some(Color.rgb(0.0, 0.0, 0.0)) | withSky#environment } | withSky };
    Assert.assertEq(expected = (false, true), (Option.nonEmpty(Scene3d.Backend.skyWarning(withSky)), Option.nonEmpty(Scene3d.Backend.skyWarning(both))))

// ════════════════════════════════════════════════════════════════════
// 半透明と両面の材質
// ════════════════════════════════════════════════════════════════════

/// material の既定は不透明・表だけ。withAlphaBlend と withDoubleSided はそれぞれの欄だけを替える。
@Test
def testMaterialBlendAndSidesFlags(): Unit \ Assert =
    let spec: ShaderDoc.Spec = { name = "m", cycleRate = 0.0, bindings = Nil,
                                 out = ShaderDoc.Out.Fill({ shade = ShaderDoc.Shade.Solid(Color.rgb(1.0, 1.0, 1.0)), alpha = ShaderDoc.Field.Const(1.0) }) };
    let flags = (m: Scene3d.Material3d) -> { let f = Scene3d.materialFieldsOf(m); (f#blend, f#doubleSided) };
    Assert.assertEq(expected = ((false, false), (true, false), (false, true)),
        (flags(Scene3d.material(spec)), flags(Scene3d.material(spec) |> Scene3d.withAlphaBlend(true)),
         flags(Scene3d.material(spec) |> Scene3d.withDoubleSided(true))))

/// withAlphaCutoff は cutout を真にし、しきい値を 0..1 に丸める（1.7 → 1・−0.2 → 0）。
@Test
def testAlphaCutoffTurnsCutoutOnAndClamps(): Unit \ Assert =
    let spec: ShaderDoc.Spec = { name = "m", cycleRate = 0.0, bindings = Nil,
                                 out = ShaderDoc.Out.Fill({ shade = ShaderDoc.Shade.Solid(Color.rgb(1.0, 1.0, 1.0)), alpha = ShaderDoc.Field.Const(1.0) }) };
    let of = (t: Float64) -> { let m = Scene3d.material(spec) |> Scene3d.withAlphaCutoff(t); (Scene3d.materialFieldsOf(m)#cutout, Scene3d.materialFieldsOf(m)#cutoutThreshold) };
    Assert.assertEq(expected = ((true, 0.3), (true, 1.0), (true, 0.0)), (of(0.3), of(1.7), of(-0.2)))

/// uCutout に入る値は、cutout でない材質は 0・withCutout(true) は既定の 0.5・withAlphaCutoff(0.3) は 0.3。
@Test
def testCutoutUniformIsZeroWhenOff(): Unit \ Assert =
    let spec: ShaderDoc.Spec = { name = "m", cycleRate = 0.0, bindings = Nil,
                                 out = ShaderDoc.Out.Fill({ shade = ShaderDoc.Shade.Solid(Color.rgb(1.0, 1.0, 1.0)), alpha = ShaderDoc.Field.Const(1.0) }) };
    let of = (m: Scene3d.Material3d) -> Scene3d.Backend.cutoutUniformOf(Scene3d.materialFieldsOf(m));
    Assert.assertEq(expected = (0.0, 0.5, 0.3),
        (of(Scene3d.material(spec)), of(Scene3d.material(spec) |> Scene3d.withCutout(true)), of(Scene3d.material(spec) |> Scene3d.withAlphaCutoff(0.3))))

// ════════════════════════════════════════════════════════════════════
// 画素の模様で透かす
// ════════════════════════════════════════════════════════════════════

/// 4×4 の画素のうち残す画素の数（割合 o）。
def keptOf(o: Float64): Int32 =
    List.range(0, 16) |> List.count(k -> Scene3d.Backend.ditherKeepsPixel(Int32.remainder(k, 4), k / 4, o))

/// 割合 0.5 は 4×4 の 16 画素のうち 8 画素を残し、0 は 0 画素・1 は 16 画素・0.25 は 4 画素を残す。
@Test
def testDitherKeepsPixelsByOpacity(): Unit \ Assert =
    Assert.assertEq(expected = (8, 0, 16, 4), (keptOf(0.5), keptOf(0.0), keptOf(1.0), keptOf(0.25)))

/// 模様は 4 画素ごとに繰り返す（(1, 2) と (5, 6) は同じ答え）。
@Test
def testDitherPatternRepeatsEveryFourPixels(): Unit \ Assert =
    let at = (x: Int32, y: Int32) -> List.range(1, 16) |> List.map(k -> Scene3d.Backend.ditherKeepsPixel(x, y, Int32.toFloat64(k) / 16.0));
    Assert.assertEq(expected = at(1, 2), at(5, 6))

/// withDitherOpacity は 0..1 に丸める（既定は 1・1.5 → 1・−0.3 → 0）。
@Test
def testDitherOpacityClamps(): Unit \ Assert =
    let i = quadAt(Vec3.zero(), "q");
    Assert.assertEq(expected = (1.0, 0.4, 1.0, 0.0),
        (Scene3d.instanceFieldsOf(i)#ditherOpacity, Scene3d.instanceFieldsOf(Scene3d.withDitherOpacity(0.4, i))#ditherOpacity,
         Scene3d.instanceFieldsOf(Scene3d.withDitherOpacity(1.5, i))#ditherOpacity, Scene3d.instanceFieldsOf(Scene3d.withDitherOpacity(-0.3, i))#ditherOpacity))

/// 割合 0 の物だけを色の pass に描かない物とする。
@Test
def testOnlyZeroOpacityIsDitheredOut(): Unit \ Assert =
    let i = quadAt(Vec3.zero(), "q");
    let out = (o: Float64) -> Scene3d.Backend.isDitheredOutFields(Scene3d.instanceFieldsOf(Scene3d.withDitherOpacity(o, i)));
    Assert.assertEq(expected = (true, false, false), (out(0.0), out(0.01), out(1.0)))

/// 4×4 の画素のうち、withDitherOpacity(o) と withDitherComplement(o) の両方が残す・両方が捨てる画素の数。
def overlapOrGapOf(o: Float64): Int32 =
    let dropper = Scene3d.instanceFieldsOf(Scene3d.withDitherOpacity(o, quadAt(Vec3.zero(), "q")))#ditherOpacity;
    let filler = Scene3d.instanceFieldsOf(Scene3d.withDitherComplement(o, quadAt(Vec3.zero(), "q")))#ditherOpacity;
    List.range(0, 16) |> List.count(k ->
        Scene3d.Backend.ditherKeepsPixel(Int32.remainder(k, 4), k / 4, dropper) == Scene3d.Backend.ditherKeepsPixel(Int32.remainder(k, 4), k / 4, filler))

/// 補いは古い段の捨てる画素だけを残す: o = 0.25・0.5・0.75 のどれでも、どの画素も片方だけが残す（重なりも欠けも 0）。
/// o は Float32 で正確な値だけ使う（GPU の Float32 の丸めで f が連続だと、ごくまれに 2 体とも残す画素が出うる）。
@Test
def testComplementKeepsExactlyWhatOpacityDrops(): Unit \ Assert =
    Assert.assertEq(expected = (0, 0, 0), (overlapOrGapOf(0.25), overlapOrGapOf(0.5), overlapOrGapOf(0.75)))

/// 補いの割合 0 は withDitherOpacity 無しと同じ値（1）・割合 1 は何も残さない（2）・範囲外は丸める。
@Test
def testComplementEndpointsAreContinuous(): Unit \ Assert =
    let i = quadAt(Vec3.zero(), "q");
    let v = (o: Float64) -> Scene3d.instanceFieldsOf(Scene3d.withDitherComplement(o, i))#ditherOpacity;
    Assert.assertEq(expected = (1.0, 2.0, 1.5, 1.0, 2.0), (v(0.0), v(1.0), v(0.5), v(-0.3), v(1.5)))

/// 補いの割合 1 の物は色の pass に描かない物・割合 0 の物は描く物。
@Test
def testFullComplementIsDitheredOut(): Unit \ Assert =
    let i = quadAt(Vec3.zero(), "q");
    let out = (o: Float64) -> Scene3d.Backend.isDitheredOutFields(Scene3d.instanceFieldsOf(Scene3d.withDitherComplement(o, i)));
    Assert.assertEq(expected = (false, false, true), (out(0.0), out(0.5), out(1.0)))

/// 半透明の物は目から遠い順に並ぶ（近い・遠い・真ん中 → 遠い・真ん中・近い）。
@Test
def testBlendOrderIsFarToNear(): Unit \ Assert =
    let xs = quadAt(Vec3.v3(0.0, 0.0, 2.0), "near") :: quadAt(Vec3.v3(0.0, 0.0, 9.0), "far") :: quadAt(Vec3.v3(0.0, 0.0, 5.0), "mid") :: Nil;
    Assert.assertEq(expected = "far" :: "mid" :: "near" :: Nil,
        Scene3d.Backend.blendOrderOf(Vec3.zero(), Scene3d.instanceFieldsOf, xs) |> List.map(nameOf))

/// 同じ距離の物は並びの前が先（左右に同じ距離で 3 枚。並びの順のまま）。
@Test
def testBlendOrderKeepsListOrderOnTies(): Unit \ Assert =
    let xs = quadAt(Vec3.v3(3.0, 0.0, 4.0), "a") :: quadAt(Vec3.v3(-3.0, 0.0, 4.0), "b") :: quadAt(Vec3.v3(4.0, 0.0, 3.0), "c") :: Nil;
    Assert.assertEq(expected = "a" :: "b" :: "c" :: Nil,
        Scene3d.Backend.blendOrderOf(Vec3.zero(), Scene3d.instanceFieldsOf, xs) |> List.map(nameOf))

/// 描く順を決める点は world の境界の真ん中（四角を (2, 3, 4) に置けば (2, 3, 4)）。
@Test
def testDrawCenterIsWorldBoundsCenter(): Unit \ Assert =
    let c = Scene3d.Backend.drawCenterOf(Scene3d.instanceFieldsOf(quadAt(Vec3.v3(2.0, 3.0, 4.0), "q")));
    Assert.assertTrue(Vec3.distanceSquared(c, Vec3.v3(2.0, 3.0, 4.0)) < 1.0e-12)
