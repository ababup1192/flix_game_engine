// TestScene3d — 3D の場面の純粋な部品（Mat4・Transform3d・Camera3d・Mesh3d・Scene3d.Backend.pickLights）。
// 座標の約束（左手系・yaw 0 で +Z・+X が画面の右・表の面は外から見て時計回り）が崩れていないかを、
// 鏡写しや巻き方の裏返しで値が変わる問いで確かめる。

import java.lang.Object
import java.lang.ref.WeakReference

// ════════════════════════════════════════════════════════════════════
// 共通
// ════════════════════════════════════════════════════════════════════

/// 縦の画角 1 ラジアン・near 0.1・far 100 のカメラ。
def cameraAt(eye: Vec3.Vec3, yaw: Float64): Camera3d.Camera3d =
    { eye = eye, yaw = yaw, pitch = 0.0, fovY = 1.0, near = 0.1, far = 100.0, lensShift = Vec2.zero(), roll = 0.0 }

/// 色と強さを固定した点光源。
def pointLightAt(x: Float64): Scene3d.PointLight =
    { position = Vec3.v3(x, 0.0, 0.0), color = Color.rgb(1.0, 1.0, 1.0), intensity = 1.0, range = 10.0 }

/// 回す・倍率・pivot をどれも 0 / 1 でない値にした置き場所。
def leaningTransform(): Transform3d.Transform3d =
    { at = Vec3.v3(10.0, 0.0, 0.0), yaw = 1.0, pitch = 0.5, roll = 0.25, pivot = Vec3.v3(1.0, 2.0, 3.0), scale = Vec3.v3(2.0, 2.0, 2.0) }

/// z = 5 の平面に立つ 1 辺 2 の四角（原点から +Z を見て時計回り = 原点の側が表）。
def facingQuad(): Mesh3d.Polygon =
    { points = Vec3.v3(-1.0, -1.0, 5.0) :: Vec3.v3(-1.0, 1.0, 5.0) :: Vec3.v3(1.0, 1.0, 5.0) :: Vec3.v3(1.0, -1.0, 5.0) :: Nil,
      color = Color.rgb(1.0, 0.0, 0.0) }

// ════════════════════════════════════════════════════════════════════
// Mat4
// ════════════════════════════════════════════════════════════════════

/// identity は左から掛けても右から掛けても行列を変えない。
@Test
def testMat4IdentityLeavesMatrixUnchanged(): Unit \ Assert =
    let m = Mat4.mul(Mat4.translate(Vec3.v3(1.0, 2.0, 3.0)), Mat4.scale(Vec3.v3(2.0, 3.0, 4.0)));
    Assert.assertEq(expected = (Mat4.toColumns(m), Mat4.toColumns(m)),
                    (Mat4.toColumns(Mat4.mul(Mat4.identity(), m)), Mat4.toColumns(Mat4.mul(m, Mat4.identity()))))

/// Y 軸に 90 度回すと +Z が +X へ行く（yaw が増えると北から東へ回る約束）。
@Test
def testMat4RotateYQuarterTurnsPlusZToPlusX(): Unit \ Assert =
    let moved = Mat4.apply(Mat4.rotateY(Num.pi() / 2.0), Vec3.v3(0.0, 0.0, 1.0));
    Assert.assertTrue(Vec3.distanceSquared(moved, Vec3.v3(1.0, 0.0, 0.0)) < 1.0e-6)

/// 正射影は、箱の角を NDC の角へ・目の前 near の面を z = −1・far の面を z = +1・その間を一次で写す（透視のような奥の詰まりが無い）。
@Test
def testMat4OrthographicMapsBoxToNdcCube(): Unit \ Assert =
    let m = Mat4.orthographic({ left = -2.0, right = 6.0, bottom = 1.0, top = 3.0, near = 1.0, far = 5.0 });
    let at = (x: Float64, y: Float64, z: Float64) -> { let p = Mat4.apply(m, Vec3.v3(x, y, z)); (p#x, p#y, p#z) };
    Assert.assertEq(expected = ((-1.0, -1.0, -1.0), (1.0, 1.0, 1.0), (0.0, 0.0, 0.0)),
                    (at(-2.0, 1.0, -1.0), at(6.0, 3.0, -5.0), at(2.0, 2.0, -3.0)))

/// 正射影の 4 行目は (0, 0, 0, 1)（w が 1 のまま）なので、applyPerspective は apply と同じ値を返す。
@Test
def testMat4OrthographicKeepsWAtOne(): Unit \ Assert =
    let m = Mat4.orthographic({ left = -1.0, right = 1.0, bottom = -1.0, top = 1.0, near = 0.5, far = 9.5 });
    let p = Vec3.v3(0.25, -0.5, -3.0);
    let tuple = (v: Vec3.Vec3) -> (v#x, v#y, v#z);
    Assert.assertEq(expected = Some(tuple(Mat4.apply(m, p))), Mat4.applyPerspective(m, p) |> Option.map(tuple))

/// 倍率 (2, 1, 1) の後、斜めの面の接線 (1, 1, 0) と法線 (1, −1, 0) を写しても直交のまま。
/// 写した接線 (2, 1, 0)・写した法線 (0.5, −1, 0) で内積 2 × 0.5 − 1 = 0。
@Test
def testMat4NormalMatrixKeepsNormalPerpendicularAfterScale(): Unit \ Assert =
    let m = Mat4.scale(Vec3.v3(2.0, 1.0, 1.0));
    let tangent = Mat4.applyDir(m, Vec3.v3(1.0, 1.0, 0.0));
    let normal = Mat4.applyDir(Mat4.normalMatrix(m), Vec3.v3(1.0, -1.0, 0.0));
    Assert.assertEq(expected = 0.0, Vec3.dot(tangent, normal))

// ════════════════════════════════════════════════════════════════════
// Transform3d
// ════════════════════════════════════════════════════════════════════

/// 負の倍率と非一様な拡縮でも、支点を基準とする Z → X → Y の回転になる。
@Test
def testTransform3dMatchesMatrixChain(): Unit \ Assert =
    let t = { scale = Vec3.v3(-2.0, 0.5, 3.0) | leaningTransform() };
    let expected = (Mat4.translate(Vec3.add(t#at, t#pivot)) :: Mat4.rotateY(t#yaw) :: Mat4.rotateX(t#pitch) ::
        Mat4.rotateZ(t#roll) :: Mat4.scale(t#scale) :: Mat4.translate(Vec3.mul(t#pivot, -1.0)) :: Nil)
        |> List.foldLeft(Mat4.mul, Mat4.identity());
    Assert.assertEq(expected = Mat4.asRows(expected), Mat4.asRows(Transform3d.toMat4(t)))

/// 回して倍率を変えても、pivot の点は at + pivot = (11, 2, 3) に留まる。
@Test
def testTransform3dPivotStaysPutWhenRotated(): Unit \ Assert =
    let t = leaningTransform();
    let moved = Mat4.apply(Transform3d.toMat4(t), t#pivot);
    Assert.assertTrue(Vec3.distanceSquared(moved, Vec3.v3(11.0, 2.0, 3.0)) < 1.0e-6)

/// toWorld を 2 段重ねた行列は、親の行列 × 子の行列と同じ。
@Test
def testTransform3dToWorldChainsParentTimesChild(): Unit \ Assert =
    let parent = leaningTransform();
    let child = { yaw = 0.5, pivot = Vec3.v3(0.0, 1.0, 0.0) | Transform3d.of(Vec3.v3(0.0, 3.0, 1.0)) };
    let chained = Transform3d.toWorld(Transform3d.toWorld(Mat4.identity(), parent), child);
    Assert.assertEq(expected = Mat4.toColumns(Mat4.mul(Transform3d.toMat4(parent), Transform3d.toMat4(child))),
                    Mat4.toColumns(chained))

// ════════════════════════════════════════════════════════════════════
// Camera3d
// ════════════════════════════════════════════════════════════════════

/// yaw 0・pitch 0 の目の真っ直ぐ前（+Z）の点は、200 × 100 の描き物の真ん中 (100, 50) に写る。
@Test
def testCamera3dPointStraightAheadMapsToCenter(): Unit \ Assert =
    let camera = cameraAt(Vec3.v3(0.0, 1.5, 0.0), 0.0);
    match Camera3d.worldToScreen(camera, { x = 200.0, y = 100.0 }, Vec3.v3(0.0, 1.5, 10.0)) {
        case Some(p) => Assert.assertTrue(Float64.abs(p#x - 100.0) < 0.001 and Float64.abs(p#y - 50.0) < 0.001)
        case None    => bug!("the point in front of the camera was not projected")
    }

/// yaw 0 で +X（東）にある点は、画面の右半分（x > 100）に写る。鏡写しになると左へ出る。
@Test
def testCamera3dPlusXAppearsOnRightAtYawZero(): Unit \ Assert =
    let camera = cameraAt(Vec3.zero(), 0.0);
    match Camera3d.worldToScreen(camera, { x = 200.0, y = 100.0 }, Vec3.v3(5.0, 0.0, 10.0)) {
        case Some(p) => Assert.assertTrue(p#x > 100.0)
        case None    => bug!("the point in front of the camera was not projected")
    }

/// yaw 90 度では +X（東）を向くので、東の点が真ん中 (100, 50) に写る。
@Test
def testCamera3dYawQuarterLooksEast(): Unit \ Assert =
    let camera = cameraAt(Vec3.zero(), Num.pi() / 2.0);
    match Camera3d.worldToScreen(camera, { x = 200.0, y = 100.0 }, Vec3.v3(10.0, 0.0, 0.0)) {
        case Some(p) => Assert.assertTrue(Float64.abs(p#x - 100.0) < 0.001 and Float64.abs(p#y - 50.0) < 0.001)
        case None    => bug!("the point east of the camera was not projected")
    }

/// 目の後ろの点は写らない。
@Test
def testCamera3dPointBehindIsNone(): Unit \ Assert =
    let camera = cameraAt(Vec3.zero(), 0.0);
    Assert.assertTrue(Option.isEmpty(Camera3d.worldToScreen(camera, { x = 200.0, y = 100.0 }, Vec3.v3(0.0, 0.0, -10.0))))

/// レンズシフト y = −0.25 の水平のカメラでは、真っ直ぐ前の点は画面の高さの 1/4 だけ上（y = 25）に写る。
@Test
def testCamera3dLensShiftDownMovesStraightAheadUp(): Unit \ Assert =
    let camera = { lensShift = Vec2.v2(0.0, -0.25) | cameraAt(Vec3.zero(), 0.0) };
    match Camera3d.worldToScreen(camera, { x = 200.0, y = 100.0 }, Vec3.v3(0.0, 0.0, 10.0)) {
        case Some(p) => Assert.assertTrue(Float64.abs(p#x - 100.0) < 0.001 and Float64.abs(p#y - 25.0) < 0.001)
        case None    => bug!("the point in front of the camera was not projected")
    }

/// レンズシフト x = 0.25 では、真っ直ぐ前の点は画面の幅の 1/4 だけ左（x = 50）に写る。
@Test
def testCamera3dLensShiftRightMovesStraightAheadLeft(): Unit \ Assert =
    let camera = { lensShift = Vec2.v2(0.25, 0.0) | cameraAt(Vec3.zero(), 0.0) };
    match Camera3d.worldToScreen(camera, { x = 200.0, y = 100.0 }, Vec3.v3(0.0, 0.0, 10.0)) {
        case Some(p) => Assert.assertTrue(Float64.abs(p#x - 50.0) < 0.001)
        case None    => bug!("the point in front of the camera was not projected")
    }

/// レンズシフトのあるカメラで、画面の点から伸ばしたレイは worldToScreen でその点に戻る（2 つが同じ値を読む）。
@Test
def testCamera3dLensShiftRayRoundTripsThroughWorldToScreen(): Unit \ Assert =
    let camera = { lensShift = Vec2.v2(0.1, -0.6) | cameraAt(Vec3.v3(1.0, 9.0, -3.0), 0.3) };
    let size = { x = 320.0, y = 180.0 };
    let ray = Camera3d.screenPointToRay(camera, size, { x = 70.0, y = 150.0 });
    let far = Vec3.add(Ray3d.origin(ray), Vec3.mul(Ray3d.direction(ray), 20.0));
    match Camera3d.worldToScreen(camera, size, far) {
        case Some(p) => Assert.assertTrue(Float64.abs(p#x - 70.0) < 0.001 and Float64.abs(p#y - 150.0) < 0.001)
        case None    => bug!("the point on the ray was not projected")
    }

/// 水平のカメラを下へずらすと、目より下の地面の点が写る範囲（視錐台）に入る。ずらさなければ入らない。
@Test
def testCamera3dLensShiftFrustumHoldsGroundBelow(): Unit \ Assert =
    let level = cameraAt(Vec3.v3(0.0, 10.0, 0.0), 0.0);
    let shifted = { lensShift = Vec2.v2(0.0, -0.8) | level };
    let ground = Vec3.v3(0.0, 0.0, 8.0);
    let inside = (c: Camera3d.Camera3d) -> Frustum.intersectsSphere(Camera3d.frustum(c, 16.0 / 9.0), ground, 0.01);
    Assert.assertEq(expected = (false, true), (inside(level), inside(shifted)))

/// 画面の真ん中の向きは、レンズシフトが 0 なら見ている向きそのもの。
@Test
def testCamera3dCenterRayIsForwardWithoutShift(): Unit \ Assert =
    let camera = cameraAt(Vec3.zero(), 0.7);
    let f = Camera3d.forward(camera);
    let c = Camera3d.centerRayDirection(camera, 2.0);
    Assert.assertEq(expected = (f#x, f#y, f#z), (c#x, c#y, c#z))

// ════════════════════════════════════════════════════════════════════
// Mesh3d
// ════════════════════════════════════════════════════════════════════

/// 別々に作った同じ中身のメッシュは、contentHash が同じ。
@Test
def testMesh3dSameContentSameHash(): Unit \ Assert =
    Assert.assertEq(expected = Mesh3d.contentHash(Mesh3d.fromPolygons(facingQuad() :: Nil)),
                    Mesh3d.contentHash(Mesh3d.fromPolygons(facingQuad() :: Nil)))

/// 頂点が 1 つだけ違えば contentHash が違う。
@Test
def testMesh3dOneVertexDiffersChangesHash(): Unit \ Assert =
    let moved = { points = Vec3.v3(-1.0, -1.0, 5.5) :: List.drop(1, facingQuad()#points) | facingQuad() };
    Assert.assertTrue(Mesh3d.contentHash(Mesh3d.fromPolygons(facingQuad() :: Nil)) !=
                      Mesh3d.contentHash(Mesh3d.fromPolygons(moved :: Nil)))

/// 四角 1 枚の OBJ は扇に割られて三角 2 枚になる。
@Test
def testMesh3dObjQuadBecomesTwoTriangles(): Unit \ Assert =
    let obj = "v 0 0 0\nv 1 0 0\nv 1 1 0\nv 0 1 0\nf 1 2 3 4\n";
    Assert.assertEq(expected = Ok(2), Mesh3d.fromObj(obj, "") |> Result.map(Mesh3d.triangleCount))

/// 範囲の外の番号・数で読めない v・面の無い字は、どれも Err。
@Test
def testMesh3dBrokenObjIsErr(): Unit \ Assert =
    let outOfRange = "v 0 0 0\nv 1 0 0\nv 1 1 0\nf 1 2 9\n";
    let badNumber = "v 0 zero 0\nv 1 0 0\nv 1 1 0\nf 1 2 3\n";
    let noFace = "v 0 0 0\nv 1 0 0\nv 1 1 0\n";
    Assert.assertEq(expected = (true, true, true),
                    (Result.isErr(Mesh3d.fromObj(outOfRange, "")), Result.isErr(Mesh3d.fromObj(badNumber, "")),
                     Result.isErr(Mesh3d.fromObj(noFace, ""))))

/// 外（原点の側）から見て時計回りの四角は、巻き方のまま扇に割られ（0,1,2 と 0,2,3）、法線が外（−Z）を向く。
@Test
def testMesh3dFromPolygonsKeepsClockwiseWindingFacingOut(): Unit \ Assert =
    let mesh = Mesh3d.fromPolygons(facingQuad() :: Nil);
    let firstNormal = Mesh3d.normals(mesh) |> Vector.take(3) |> Vector.toList;
    Assert.assertEq(expected = (0 :: 1 :: 2 :: 0 :: 2 :: 3 :: Nil, 0.0 :: 0.0 :: -1.0 :: Nil),
                    (Vector.toList(Mesh3d.indices(mesh)), firstNormal))

// ════════════════════════════════════════════════════════════════════
// Scene3d.Backend.pickLights
// ════════════════════════════════════════════════════════════════════

/// 目が全部の球の中にある点光源 9 本（目からの距離 9・1・2…8）からは、目に近い 8 本（距離 1〜8）が元の並びの順で残る。
@Test
def testPickLightsInsideTheSpheresKeepsTheEightClosest(): Unit \ Assert =
    let lights = pointLightAt(9.0) :: pointLightAt(1.0) :: pointLightAt(2.0) :: pointLightAt(3.0) :: pointLightAt(4.0) ::
                 pointLightAt(5.0) :: pointLightAt(6.0) :: pointLightAt(7.0) :: pointLightAt(8.0) :: Nil;
    let cmd = { pointLights = lights | Scene3d.scene(cameraAt(Vec3.zero(), 0.0), { x = 200.0, y = 100.0 }) };
    Assert.assertEq(expected = List.drop(1, lights) |> List.map(l -> Vec3.length(l#position)),
                    Scene3d.Backend.pickLights(cmd)#pointLights |> List.map(l -> Vec3.length(l#position)))

/// 目の前 10 の所に横へ 0・±0.5・±1・±1.5・±2 と並べた小さな点光源 9 本（並びは真ん中から外へ）。
def rowOfNineLights(): List[Scene3d.PointLight] =
    (0.0 :: 0.5 :: -0.5 :: 1.0 :: -1.0 :: 1.5 :: -1.5 :: 2.0 :: -2.0 :: Nil)
        |> List.map(x -> { position = Vec3.v3(x, 0.0, 10.0), range = 0.3 | pointLightAt(0.0) })

def rowOfNineScene(eye: Vec3.Vec3): Scene3d.Scene3dCmd =
    { pointLights = rowOfNineLights() | Scene3d.scene(cameraAt(eye, 0.0), { x = 200.0, y = 100.0 }) }

/// 点光源とスポットが両方とも上限ちょうどなら、描画のたびに同じ内容の場面を再構築しない。
@Test
def testPickLightsReusesSceneAtBothLimits(): Unit \ { IO, Assert } =
    let spot = Scene3d.spotLight(Vec3.zero(), Vec3.v3(0.0, 0.0, 1.0), 1.0);
    let cmd = { pointLights = List.take(3, rowOfNineLights()),
                spotLights = List.repeat(Scene3d.maxSpotLights(), spot) | rowOfNineScene(Vec3.zero()) }
              |> Scene3d.withMaxPointLights(3);
    let original = new WeakReference(unchecked_cast(cmd as Object));
    Assert.assertTrue(original.refersTo(unchecked_cast(Scene3d.Backend.pickLights(cmd) as Object)))

/// 8 本以下の点光源は、並びも intensity もそのまま。
@Test
def testPickLightsKeepsEightOrFewerAsIs(): Unit \ Assert =
    let cmd = { pointLights = List.take(8, rowOfNineLights()) | rowOfNineScene(Vec3.zero()) };
    Assert.assertEq(expected = List.take(8, rowOfNineLights()) |> List.map(l -> (l#position#x, l#intensity)),
                    Scene3d.Backend.pickLights(cmd)#pointLights |> List.map(l -> (l#position#x, l#intensity)))

/// 横に並べた 9 本は画面の真ん中に近い 8 本が残り、8 番目と 9 番目が同じ近さ（±2）なら残った ±2 の強さは 0・ほかの 7 本は元の 1。
@Test
def testPickLightsFadesTheEighthToZeroAtATie(): Unit \ Assert =
    let picked = Scene3d.Backend.pickLights(rowOfNineScene(Vec3.zero()))#pointLights;
    Assert.assertEq(expected = (0.0 :: 0.5 :: -0.5 :: 1.0 :: -1.0 :: 1.5 :: -1.5 :: 2.0 :: Nil, 7.0),
                    (picked |> List.map(l -> l#position#x), picked |> List.foldLeft((acc, l) -> acc + l#intensity, 0.0)))

/// 目を少し右へずらして +2 が 8 番目に入れ替わっても、+2 の強さは 0 に近い（境をまたいでぱっと点かない）。
@Test
def testPickLightsSwapAtTheBorderStaysDark(): Unit \ Assert =
    let picked = Scene3d.Backend.pickLights(rowOfNineScene(Vec3.v3(0.01, 0.0, 0.0)))#pointLights;
    let edge = picked |> List.filter(l -> Float64.abs(l#position#x) > 1.9);
    Assert.assertEq(expected = (2.0 :: Nil, true), (edge |> List.map(l -> l#position#x), edge |> List.forAll(l -> l#intensity < 0.05)))

/// 目のすぐ後ろの小さな光（球が画面に掛からない）は、目に一番近くても選ばない。
@Test
def testPickLightsDropsLightsOutsideTheFrustum(): Unit \ Assert =
    let behind = { position = Vec3.v3(0.0, 0.0, -1.0), range = 0.3 | pointLightAt(0.0) };
    let cmd = { pointLights = behind :: List.take(8, rowOfNineLights()) | rowOfNineScene(Vec3.zero()) };
    Assert.assertEq(expected = false, Scene3d.Backend.pickLights(cmd)#pointLights |> List.exists(l -> l#position#z < 0.0))

/// 見下ろしのカメラ（高さ 13・pitch 0.82）では、目に近い画面の下の端の 8 本より、画面の真ん中の奥の 1 本を先に選ぶ。
@Test
def testPickLightsPrefersTheScreenCenterOverTheEye(): Unit \ Assert =
    let camera = { eye = Vec3.v3(0.0, 13.0, -9.0), yaw = 0.0, pitch = 0.82, fovY = 0.75, near = 1.0, far = 80.0, lensShift = Vec2.zero(), roll = 0.0 };
    let lamp = (x: Float64, z: Float64) -> { position = Vec3.v3(x, 2.2, z), range = 2.0 | pointLightAt(0.0) };
    let bottom = List.range(0, 8) |> List.map(i -> lamp(-3.5 + Int32.toFloat64(i), -1.0));
    let center = Vec3.add(camera#eye, Vec3.mul(Camera3d.forward(camera), 16.0));
    let cmd = { pointLights = bottom ::: lamp(center#x, center#z) :: Nil | Scene3d.scene(camera, { x = 200.0, y = 120.0 }) };
    Assert.assertEq(expected = true, Scene3d.Backend.pickLights(cmd)#pointLights |> List.exists(l -> l#position#z > 0.0))

/// 目のすぐ後ろの手に持つ灯り（range 6）は、画面の真ん中の小さな光 8 本より先に選ばれ、元の強さのまま。
@Test
def testPickLightsKeepsAHeldLightJustBehindTheEye(): Unit \ Assert =
    let held = { position = Vec3.v3(0.0, -0.3, -0.2), range = 6.0, intensity = 3.0 | pointLightAt(0.0) };
    let cmd = { pointLights = List.take(8, rowOfNineLights()) ::: held :: Nil | rowOfNineScene(Vec3.zero()) };
    Assert.assertEq(expected = 3.0 :: Nil,
                    Scene3d.Backend.pickLights(cmd)#pointLights |> List.filter(l -> l#position#z < 0.0) |> List.map(l -> l#intensity))

/// range が 0 の光と intensity が 0 の光は、9 本以上の時に枠を取らない（画面の真ん中にあっても選ばない）。
@Test
def testPickLightsSkipsLightsThatLightNothing(): Unit \ Assert =
    let dead = { position = Vec3.v3(0.0, 0.0, 10.0), range = 0.0 | pointLightAt(0.0) };
    let dark = { position = Vec3.v3(0.0, 0.0, 10.0), intensity = 0.0 | pointLightAt(0.0) };
    let cmd = { pointLights = dead :: dark :: List.take(8, rowOfNineLights()) | rowOfNineScene(Vec3.zero()) };
    Assert.assertEq(expected = (8, false),
                    (List.length(Scene3d.Backend.pickLights(cmd)#pointLights), Scene3d.Backend.pickLights(cmd)#pointLights |> List.exists(l -> l#range <= 0.0 or l#intensity <= 0.0)))

/// 横に並べた 9 本を見る目を −0.02 から 0.001 ずつ 40 歩右へずらして ±2 の順位が入れ替わっても、どの光の強さも 1 歩で 0.2 より大きく跳ばない。
@Test
def testPickLightsChangesSmoothlyWhileTheEyeSlides(): Unit \ Assert =
    let strengths = (k: Int32) -> {
        let picked = Scene3d.Backend.pickLights(rowOfNineScene(Vec3.v3(Int32.toFloat64(k - 20) * 0.001, 0.0, 0.0)))#pointLights;
        rowOfNineLights() |> List.map(l -> picked |> List.find(p -> Float64.abs(p#position#x - l#position#x) < 1.0e-9)
                                              |> Option.map(p -> p#intensity) |> Option.getWithDefault(0.0))
    };
    let steps = List.range(0, 40) |> List.map(k -> List.zip(strengths(k), strengths(k + 1)) |> List.map(pair -> Float64.abs(fst(pair) - snd(pair))));
    Assert.assertEq(expected = true, steps |> List.forAll(row -> row |> List.forAll(jump -> jump <= 0.2)))

/// 点光源 9 本・スポット 1 本の場面は、点光源を 1 本落とし（上限 8）、スポットは落とさない。知らせは点光源の 1 行だけ。
@Test
def testDroppedLightsCountsOnlyOverTheLimit(): Unit \ Assert =
    let lights = List.range(1, 10) |> List.map(i -> pointLightAt(Int32.toFloat64(i)));
    let cmd = { pointLights = lights, spotLights = Scene3d.spotLight(Vec3.zero(), { x = 0.0, y = 0.0, z = 1.0 }, 1.0) :: Nil
                | Scene3d.scene(cameraAt(Vec3.zero(), 0.0), { x = 200.0, y = 100.0 }) };
    let d = Scene3d.droppedLightsOf(cmd);
    Assert.assertEq(expected = (1, 0, "@lights:point" :: Nil), (d#points, d#spots, Scene3d.Backend.droppedLightsWarnings(cmd) |> List.map(fst)))

/// 画面に全部が入る点光源 10 本の場面と、スポットを上限より 2 本多く持つ場面の列: 上限を超えた本数の合計は点 2・スポット 2 で、
/// pickLights が外した本数と同じ。
@Test
def testDroppedLightsOfScenesSumsWhatPickLightsDrops(): Unit \ Assert =
    let base = Scene3d.scene(cameraAt(Vec3.zero(), 0.0), { x = 200.0, y = 100.0 });
    let spot = Scene3d.spotLight(Vec3.zero(), { x = 0.0, y = 0.0, z = 1.0 }, 1.0);
    let points = { pointLights = List.range(1, 11) |> List.map(i -> pointLightAt(Int32.toFloat64(i))) | base };
    let spots = { spotLights = List.repeat(Scene3d.maxSpotLights() + 2, spot) | base };
    let cmds = (points :: spots :: Nil) |> List.map(c -> { at = Vec2.zero(), clip = None, scene = c });
    let removed = (pick: Scene3d.Scene3dCmd -> Int32) -> cmds |> List.foldLeft((acc, c) -> acc + pick(c#scene), 0);
    let removedPoints = removed(c -> List.length(c#pointLights) - List.length(Scene3d.Backend.pickLights(c)#pointLights));
    let removedSpots = removed(c -> List.length(c#spotLights) - List.length(Scene3d.Backend.pickLights(c)#spotLights));
    let d = Scene3d.droppedLightsOfScenes(cmds);
    Assert.assertEq(expected = ((2, 2), (2, 2)), ((d#points, d#spots), (removedPoints, removedSpots)))

// ════════════════════════════════════════════════════════════════════
// Scene3d.Material3d の中身の鍵（shaderHash）
// ════════════════════════════════════════════════════════════════════

def keyOf(m: Scene3d.Material3d): Int64 = force Scene3d.materialFieldsOf(m)#shaderHash

def glowShade(r: Float64): ShaderDoc.Shade = ShaderDoc.Shade.Solid(Color.rgb(r, 0.0, 0.0))

/// 同じ名前の材質でも emission の木が違えば鍵が違う（ゲームは名前を分けなくてよい）。
@Test
def testMaterialKeyFollowsEmissionTree(): Unit \ Assert =
    let base = Scene3d.material(ShaderDoc.demoSurface());
    Assert.assertEq(expected = false, keyOf(Scene3d.withEmission(glowShade(0.5), base)) == keyOf(Scene3d.withEmission(glowShade(0.9), base)))

/// emission を外す・名前を替えると鍵を求め直す（外した物は emission を付ける前と同じ鍵）。
@Test
def testMaterialKeyRecomputedOnEmissionAndName(): Unit \ Assert =
    let base = Scene3d.material(ShaderDoc.demoSurface());
    Assert.assertEq(expected = (true, false),
                    (keyOf(Scene3d.withoutEmission(Scene3d.withEmission(glowShade(0.5), base))) == keyOf(base),
                     keyOf(Scene3d.withSpecName("other", base)) == keyOf(base)))

/// params・cutout・wrap・blend・両面・法線マップは uniform か kind の側で渡すので、鍵は変わらない。
@Test
def testMaterialKeyIgnoresFieldsOutsideTheTree(): Unit \ Assert =
    let base = Scene3d.material(ShaderDoc.demoSurface());
    let changed = base |> Scene3d.withParams(Map#{"k" => 1.0}) |> Scene3d.withCutout(true) |> Scene3d.withWrap(Scene3d.Wrap.Clamp)
        |> Scene3d.withAlphaBlend(true) |> Scene3d.withDoubleSided(true) |> Scene3d.withNormalMap({ texture = "n", strength = 1.0 });
    Assert.assertEq(expected = keyOf(base), keyOf(changed))

// ════════════════════════════════════════════════════════════════════
// Scene3d.Backend.shadowMatrix
// ════════════════════════════════════════════════════════════════════

/// スポットライトの影の行列は、target の点を光の NDC の真ん中（x・y が 0）へ写す。
@Test
def testShadowMatrixCentersTarget(): Unit \ Assert =
    let spot = { range = 200.0 | Scene3d.spotLight({ x = 3.0, y = 40.0, z = -7.0 }, { x = 10.0, y = 0.0, z = 5.0 }, 1.2) };
    let ndc = Mat4.applyPerspective(Scene3d.Backend.shadowMatrix(spot), spot#target);
    Assert.assertTrue(ndc |> Option.exists(q -> Float64.abs(q#x) < 0.000001 and Float64.abs(q#y) < 0.000001))

// ════════════════════════════════════════════════════════════════════
// Scene3d.Backend.spotConeOf
// ════════════════════════════════════════════════════════════════════

/// 縦の画角 1.0 のスポットの、innerFovY ごとの円錐の縁の cos。
def coneWith(innerFovY: Option[Float64]): (Float64, Float64) =
    let edge = Scene3d.Backend.spotConeOf({ innerFovY = innerFovY | Scene3d.spotLight(Vec3.zero(), Vec3.v3(0.0, 0.0, 1.0), 1.0) });
    (edge#outerCos, edge#innerCos)

/// None は fovY × 0.8（半角 0.4）・Some(0.6) は半角 0.3。外側はどちらも半角 0.5。
@Test
def testSpotConeOfNoneAndSome(): Unit \ Assert =
    Assert.assertEq(expected = ((Num.cos(0.5), Num.cos(0.4)), (Num.cos(0.5), Num.cos(0.3))),
                    (coneWith(None), coneWith(Some(0.6))))

/// fovY を超える角は fovY に直り、内と外が同じ cos になるので内側に 1e-6 を足す（smoothstep の両端を分ける）。
@Test
def testSpotConeOfClampsWiderInnerToFovY(): Unit \ Assert =
    Assert.assertEq(expected = (Num.cos(0.5), Num.cos(0.5) + 0.000001), coneWith(Some(2.0)))

/// 負と NaN は 0 に直る（内側の cos = cos 0 = 1。縁は円錐の真ん中から外まで続く）。
@Test
def testSpotConeOfNegativeAndNanBecomeZero(): Unit \ Assert =
    Assert.assertEq(expected = (1.0, 1.0), (snd(coneWith(Some(-1.0))), snd(coneWith(Some(Float64.nan())))))

// ════════════════════════════════════════════════════════════════════
// metallic と roughness（Scene3d.withMetallicRoughness）
// ════════════════════════════════════════════════════════════════════

def plainMaterial(): Scene3d.Material3d = Scene3d.material(ShaderDoc.demoSurface())

/// 値は 0..1 に丸める（NaN は 0）。
@Test
def testMetallicRoughnessIsClampedToUnit(): Unit \ Assert =
    let read = (m: Float64, r: Float64) -> Scene3d.materialFieldsOf(Scene3d.withMetallicRoughness(m, r, plainMaterial()))#metallicRoughness
        |> Option.map(mr -> (mr#metallic, mr#roughness));
    Assert.assertEq(expected = (Some((1.0, 0.0)), Some((0.0, 1.0)), Some((0.25, 0.5))),
                    (read(1.5, -0.2), read(Float64.nan(), 7.0), read(0.25, 0.5)))

/// 付けていない材質は None。
@Test
def testPlainMaterialHasNoMetallicRoughness(): Unit \ Assert =
    Assert.assertEq(expected = false, Option.nonEmpty(Scene3d.materialFieldsOf(plainMaterial())#metallicRoughness))

/// 付ける・外すで鍵が変わる。外した物は付ける前と同じ鍵（持たない材質の鍵は今と同じ）。
@Test
def testMaterialKeyFollowsMetallicRoughness(): Unit \ Assert =
    let base = plainMaterial();
    let glossy = Scene3d.withMetallicRoughness(1.0, 0.25, base);
    Assert.assertEq(expected = (false, true),
                    (keyOf(base) == keyOf(glossy), keyOf(Scene3d.withoutMetallicRoughness(glossy)) == keyOf(base)))

/// metallic と roughness の値は params の側で渡すので、値だけ違う材質は同じ鍵（同じプログラム）。絵を足すと鍵が変わる。
@Test
def testMaterialKeyIgnoresMetallicRoughnessValues(): Unit \ Assert =
    let base = plainMaterial();
    let a = Scene3d.withMetallicRoughness(0.1, 0.2, base);
    let b = Scene3d.withMetallicRoughness(0.9, 0.8, base);
    Assert.assertEq(expected = (true, false),
                    (keyOf(a) == keyOf(b), keyOf(a) == keyOf(Scene3d.withMetallicRoughnessTexture("tex3d:orm", a))))

/// 値は params に入り、withParams で params を替えても残る。外すと params からも消える。
@Test
def testMetallicRoughnessSurvivesWithParams(): Unit \ Assert =
    let glossy = Scene3d.withMetallicRoughness(0.5, 0.25, plainMaterial()) |> Scene3d.withParams(Map#{"k" => 1.0});
    let params = Scene3d.materialFieldsOf(glossy)#params;
    let dropped = Scene3d.materialFieldsOf(Scene3d.withoutMetallicRoughness(glossy))#params;
    Assert.assertEq(expected = (Some(0.5), Some(0.25), Some(1.0), None),
                    (Map.get("pbr:metallic", params), Map.get("pbr:roughness", params), Map.get("k", params),
                     Map.get("pbr:metallic", dropped)))

/// 値を後から替えても絵は残る。絵だけ付けると係数は 1・1。
@Test
def testTextureKeepsFactors(): Unit \ Assert =
    let textured = Scene3d.withMetallicRoughnessTexture("tex3d:orm", plainMaterial());
    let rewritten = Scene3d.withMetallicRoughness(0.3, 0.6, textured);
    Assert.assertEq(expected = (Some((1.0, 1.0, Some("tex3d:orm"))), Some((0.3, 0.6, Some("tex3d:orm")))),
                    (Scene3d.materialFieldsOf(textured)#metallicRoughness |> Option.map(mr -> (mr#metallic, mr#roughness, mr#texture)),
                     Scene3d.materialFieldsOf(rewritten)#metallicRoughness |> Option.map(mr -> (mr#metallic, mr#roughness, mr#texture))))

/// 絵は Scene3d.Backend.textureNamesOf に入る（描き出しの鍵が絵の中身を読む）。
@Test
def testTextureNamesIncludeTheMetallicRoughnessTexture(): Unit \ Assert =
    let m = Scene3d.withMetallicRoughnessTexture("tex3d:orm", plainMaterial());
    Assert.assertEq(expected = true, List.memberOf("tex3d:orm", Scene3d.Backend.textureNamesOf(Scene3d.meshInstance(Mesh3d.fromPolygons(Nil), Mat4.identity()) |> Scene3d.withMaterial(m))))

/// withMaxPointLights の上限 1・2・4 × 候補 limit+1..8 × 同点ケースで範囲外例外も光消滅も起きない。
@Test
def testWithMaxPointLightsLowLimitsSafeAndKeepTiedLightAlive(): Unit \ Assert =
    let cam = { eye = Vec3.v3(0.0, 2.0, 10.0), yaw = 0.0, pitch = 0.0, fovY = 0.8, near = 0.1, far = 100.0, lensShift = Vec2.zero(), roll = 0.0 };
    // 左右対称（カメラから同点スコアになるペアを含む）に 8 灯配置
    let lights8 = (-3.0 :: 3.0 :: -2.0 :: 2.0 :: -1.0 :: 1.0 :: -0.5 :: 0.5 :: Nil)
        |> List.map(x -> { intensity = 2.0 | Scene3d.pointLight(Vec3.v3(x, 2.0, 0.0), 12.0) });
    let checkLimit = (lim: Int32) -> {
        let base = { pointLights = lights8 | Scene3d.scene(cam, { x = 320.0, y = 180.0 }) } |> Scene3d.withMaxPointLights(lim);
        let picked = Scene3d.Backend.pickLights(base)#pointLights;
        let allPositive = picked |> List.forAll(l -> l#intensity > 0.0);
        List.length(picked) == lim and allPositive and Scene3d.droppedLightsOf(base)#points == 8 - lim
    };
    Assert.assertEq(expected = (true, true, true), (checkLimit(1), checkLimit(2), checkLimit(4)))
