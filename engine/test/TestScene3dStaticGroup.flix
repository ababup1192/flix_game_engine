// TestScene3dStaticGroup — 動かない物の集まり（Scene3d.staticGroup）が描く物の並び。
// 描き手が持ち越さない所（CPU の描き手・鍵・注釈）は instancesOf を描くので、外した鍵・tint・並びの順がここで決まる。

/// 名前 name を付けた、x に置いた 1 辺 1 の四角。
def placedAt(name: String, x: Float64): Scene3d.Instance3d =
    let quad = { points = Vec3.v3(0.0, 0.0, 0.0) :: Vec3.v3(0.0, 1.0, 0.0) :: Vec3.v3(1.0, 1.0, 0.0) :: Vec3.v3(1.0, 0.0, 0.0) :: Nil,
                 color = Color.rgb(1.0, 1.0, 1.0) };
    Scene3d.meshInstance(Mesh3d.fromPolygons(quad :: Nil), Mat4.translate(Vec3.v3(x, 0.0, 0.0))) |> Scene3d.withName(name)

def town(): Scene3d.StaticGroup =
    Scene3d.staticGroup("town", ("a", placedAt("a", 0.0)) :: ("b", placedAt("b", 1.0)) :: ("c", placedAt("c", 2.0)) :: Nil)

def groupScene(): Scene3d.Scene3dCmd =
    Scene3d.scene({ eye = Vec3.v3(0.0, 0.0, -5.0), yaw = 0.0, pitch = 0.0, fovY = 1.0, near = 0.1, far = 100.0, lensShift = Vec2.zero(), roll = 0.0 }, { x = 64.0, y = 64.0 })

def placementPart(glass: Bool): { mesh = Mesh3d.Mesh3d, material = Scene3d.Material3d } =
    { mesh = Scene3d.instanceFieldsOf(placedAt("", 0.0))#mesh,
      material = Scene3d.solidMaterial(Color.rgb(1.0, 0.0, 0.0)) |> Scene3d.withAlphaBlend(glass) }

/// 3・4・47・48 個の区画が共存しても、元のシーンの物を含めてすべて 1 回ずつ描く。
@Test
def testPlacementPreservesSceneAcrossBatchLimits(): Unit \ Assert =
    let row = x -> { kind = false, at = Vec3.v3(x, 0.0, 0.0) };
    let rows = List.flatten(List.repeat(3, row(-1.0)) :: List.repeat(4, row(0.0)) ::
                            List.repeat(47, row(16.0)) :: List.repeat(48, row(32.0)) :: Nil);
    let add = Scene3d.placeMany(placementPart, rows);
    let scene = { instances = placedAt("old", 0.0) :: Nil | groupScene() } |> add;
    Assert.assertEq(expected = (4, 2, 1, 103), (List.length(scene#instances), List.length(scene#groups),
        List.length(scene#multiMeshes), List.length(Scene3d.instancesOf(scene))))

/// 別々に準備した 3 組を同時に置いても、描画キャッシュの名前が重ならない。
@Test
def testPlacementGroupsComposeWithoutNameCollisions(): Unit \ Assert =
    let add = x -> Scene3d.placeMany(placementPart, {kind = false, at = Vec3.v3(64.0, 0.0, 0.0)} ::
        List.repeat(4, { kind = false, at = Vec3.v3(x, 0.0, 0.0) }));
    let scene = groupScene() |> add(0.0) |> add(1.0) |> add(2.0);
    let names = List.map(group -> Scene3d.staticGroupFieldsOf(group)#name, scene#groups);
    Assert.assertEq(expected = 3, Set.size(List.toSet(names)))

/// 狭い範囲では区画の境界をまたいでも通常のバッチを保ち、同種 2000 個で MultiMesh にする。
@Test
def testCompactPlacementUsesStandardBatches(): Unit \ Assert =
    let row = {kind = false, at = Vec3.zero()};
    let scene = n -> groupScene() |> Scene3d.placeMany(placementPart,
        {at = Vec3.v3(16.0, 0.0, 0.0) | row} :: List.repeat(n - 1, row));
    Assert.assertEq(expected = (1999, 1), (List.length(scene(1999)#instances), List.length(scene(2000)#multiMeshes)))

/// 透明な板は閾値を超えても個別のまま。種類の異なる板を区画ごとに並べ直さない。
@Test
def testPlacementKeepsGlassOrder(): Unit \ Assert =
    let row = x -> { kind = x, at = Vec3.v3(x, 0.0, 0.0) };
    let rows = row(32.0) :: row(0.0) :: List.repeat(48, row(32.0));
    let scene = groupScene() |> Scene3d.placeMany(_ -> placementPart(true), rows);
    let xs = List.map(i -> Mat4.apply(Scene3d.instanceFieldsOf(i)#world, Vec3.zero())#x, scene#instances);
    Assert.assertEq(expected = (50, 32.0 :: 0.0 :: Nil, true), (List.length(xs), List.take(2, xs),
        not List.exists(i -> not Scene3d.Backend.isBlendedFields(Scene3d.instanceFieldsOf(i)), scene#instances)))

/// 親が 2 倍に拡大すると子の移動も 2 倍になる。積の順を逆にすると 1 のまま。
@Test
def testParentKeepsChildSettings(): Unit \ Assert =
    let child = placedAt("door", 1.0) |> Scene3d.withInstanceCastShadows(false);
    let fields = child |> Scene3d.withParent(Mat4.scale(Vec3.v3(2.0, 1.0, 1.0))) |> Scene3d.instanceFieldsOf;
    Assert.assertEq(expected = ("door", false, 2.0), (fields#name, fields#castShadows, Mat4.apply(fields#world, Vec3.zero())#x))

/// 集まりの物は instances の後ろに、集まりの中の来た順で並ぶ。
@Test
def testInstancesOfPutsGroupItemsAfterInstances(): Unit \ Assert =
    let scene = { instances = placedAt("walker", 5.0) :: Nil, groups = town() :: Nil | groupScene() };
    Assert.assertEq(expected = "walker" :: "a" :: "b" :: "c" :: Nil, Scene3d.instancesOf(scene) |> List.map(item -> Scene3d.instanceFieldsOf(item)#name))

/// withoutItems で外した鍵の物は描かない。
@Test
def testWithoutItemsDropsRemovedKeys(): Unit \ Assert =
    let g = town() |> Scene3d.withoutItems(Set#{"b"});
    Assert.assertEq(expected = "a" :: "c" :: Nil, Scene3d.groupInstancesOf(g) |> List.map(item -> Scene3d.instanceFieldsOf(item)#name))

/// withoutItems を重ねると、前に外した鍵も外れたまま。
@Test
def testWithoutItemsAddsToEarlierKeys(): Unit \ Assert =
    let g = town() |> Scene3d.withoutItems(Set#{"a"}) |> Scene3d.withoutItems(Set#{"c"});
    Assert.assertEq(expected = "b" :: Nil, Scene3d.groupInstancesOf(g) |> List.map(item -> Scene3d.instanceFieldsOf(item)#name))

/// withGroupTint の色は中の物の tint に掛かる。
@Test
def testWithGroupTintMultipliesItemTint(): Unit \ Assert =
    let g = Scene3d.staticGroup("lamps", ("a", placedAt("a", 0.0) |> Scene3d.withTint(Color.rgb(0.5, 1.0, 1.0))) :: Nil)
        |> Scene3d.withGroupTint(Color.rgb(0.5, 0.25, 1.0));
    let tints = Scene3d.groupInstancesOf(g) |> List.map(i -> { let t = Scene3d.instanceFieldsOf(i)#tint; (t#r, t#g, t#b) });
    Assert.assertEq(expected = (0.25, 0.25, 1.0) :: Nil, tints)

/// 集まりの物だけの場面も、太陽の影を落とす物がある場面として数える。
@Test
def testGroupOnlySceneCastsSunShadow(): Unit \ Assert =
    let sun = { shadow = Some(Scene3d.directionalShadow()) | Scene3d.directionalLight(Vec3.v3(-0.4, -1.0, 0.3)) };
    let scene = { groups = town() :: Nil, directionalLight = Some(sun) | groupScene() };
    Assert.assertTrue(Option.nonEmpty(Scene3d.Backend.directionalShadowOf(scene)))
