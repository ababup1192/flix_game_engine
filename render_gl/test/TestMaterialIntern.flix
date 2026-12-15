// 描き手の、材質の中身で引く表（Render3d.ScenePlan.MaterialIntern）。同じ中身の材質を同じ値にまとめ、絵の名前や木の外の欄の違う材質はまとめない。
// 描き手を 2 つ作り、同じ材質の値を渡し続けた方と、同じ中身で毎コマ作り直した値を渡した方が、同じ GL の呼び出し・同じ数になるかも固定する。
mod Render3d.TestMaterialIntern {
    import java.lang.Object
    import java.lang.System
    import java.lang.ref.WeakReference
    use Render3d.FakeGl.{cmdOf, dest, freshRecorded, freshState, noTexture, paintNumbered, plainTriangle, recordingGl, sceneOf}

    /// 赤の量 red の、名前 name の材質（呼ぶたびに木を組み直す）。
    def solidNamed(name: String, red: Float64): Scene3d.Material3d =
        Scene3d.material({ name = name, cycleRate = 0.0, bindings = Nil,
                           out = ShaderDoc.Out.Fill({ shade = ShaderDoc.Shade.Solid({ r = red, g = 0.5, b = 0.5 }), alpha = ShaderDoc.Field.Const(1.0) }) })

    def solid(red: Float64): Scene3d.Material3d = solidNamed("solid", red)

    /// 自分で光る、大きめの木の材質（呼ぶたびに木を組み直す）。
    def glowing(red: Float64): Scene3d.Material3d =
        let wave = ShaderDoc.Field.Bin({ op = ShaderDoc.BinOp.Mul, a = ShaderDoc.Field.Param({ name = "k" }), b = ShaderDoc.Field.Const(red) });
        solid(red) |> Scene3d.withEmission(ShaderDoc.Shade.Rgb({ r = wave, g = ShaderDoc.Field.Const(0.2), b = ShaderDoc.Field.Const(0.1) }))

    def fieldsOf(m: Scene3d.Material3d): Scene3d.MaterialFields = Scene3d.materialFieldsOf(m)

    def isSameObject(a: Scene3d.MaterialFields, b: Scene3d.MaterialFields): Bool \ IO =
        new WeakReference(unchecked_cast(a as Object)).refersTo(unchecked_cast(b as Object))

    def planner(): Render3d.ScenePlan.Planner \ IO = Render3d.ScenePlan.freshPlanner(Render3d.DrawMode.Instanced)

    // ── 表 ──

    /// spec が同じでも、発光や金属・粗さの式を替えた材質は別の木。パラメータは今回の値を残す。
    @Test
    def testSharedSpecChecksBothExtraShades(): Unit \ {Assert, IO} =
        let p = planner();
        let base = solid(0.3);
        let shade = ShaderDoc.Shade.Solid({ r = 0.2, g = 0.3, b = 0.5 });
        let lit = Scene3d.withEmission(shade, base);
        let metal = Scene3d.withMetallicRoughnessShade(shade, lit);
        let materials = base :: lit :: metal :: Scene3d.withParams(Map#{ "k" => 2.0 }, metal) :: base :: Nil;
        let results = materials |> List.map(m -> {
            let f = Render3d.ScenePlan.internOf(p, fieldsOf(m));
            (Option.nonEmpty(f#emission), Option.nonEmpty(f#metallicRoughnessShade), Map.get("k", f#params))
        });
        Assert.assertEq(expected = (false, false, None) :: (true, false, None) :: (true, true, None) :: (true, true, Some(2.0)) :: (false, false, None) :: Nil, results)

    /// 中身の同じ材質を作り直した値は、前の値そのものになる。
    @Test
    def testSameContentGivesTheEarlierValue(): Unit \ {Assert, IO} =
        let p = planner();
        let first = Render3d.ScenePlan.internOf(p, fieldsOf(glowing(0.3)));
        Assert.assertTrue(isSameObject(first, Render3d.ScenePlan.internOf(p, fieldsOf(glowing(0.3)))))

    /// 同じ形の木で読む絵の名前が違う材質はまとめない（まとめると絵が入れ替わる）。
    @Test
    def testOtherTextureNameKeepsItsTexture(): Unit \ {Assert, IO} =
        let p = planner();
        discard Render3d.ScenePlan.internOf(p, fieldsOf(Scene3d.texturedMaterial("a", ShaderDoc.FilterMode.Nearest)));
        let b = Render3d.ScenePlan.internOf(p, fieldsOf(Scene3d.texturedMaterial("b", ShaderDoc.FilterMode.Nearest)));
        Assert.assertEq(expected = "b" :: Nil, Scene3d.Backend.materialTexReadsOf(b) |> List.map(fst) |> List.distinct)

    /// 木が同じで params の違う材質は、前の値の木を借り、自分の params のまま。
    @Test
    def testOtherParamsBorrowTheTreeAndKeepTheirParams(): Unit \ {Assert, IO} =
        let p = planner();
        let first = Render3d.ScenePlan.internOf(p, fieldsOf(glowing(0.3) |> Scene3d.withParams(Map#{ "k" => 1.0 })));
        let second = Render3d.ScenePlan.internOf(p, fieldsOf(glowing(0.3) |> Scene3d.withParams(Map#{ "k" => 2.0 })));
        Assert.assertEq(expected = (true, Some(2.0)), (ShaderGen.isSameSpec(first#spec, second#spec), Map.get("k", second#params)))

    /// 木の外の 21 欄のどれか 1 つだけが違う材質は、同じ値にならない（欄ごとの表。名前は欄の名前）。
    @Test
    def testEachFieldAloneKeepsTheValuesApart(): Unit \ {Assert, IO} =
        let layer = { strength = 1.0, tiling = 2.0, scroll = Vec2.zero() };
        let changes: List[(String, Scene3d.MaterialFields -> Scene3d.MaterialFields)] =
            ("params", f -> { params = Map#{ "k" => 1.0 } | f }) ::
            ("cutout", f -> { cutout = true | f }) ::
            ("heightDepth", f -> { heightDepth = 0.04 | f }) ::
            ("normalMap", f -> { normalMap = Some({ texture = "n", strength = 1.0 }) | f }) ::
            ("wrap", f -> { wrap = Scene3d.Wrap.Clamp | f }) ::
            ("blend", f -> { blend = true | f }) ::
            ("doubleSided", f -> { doubleSided = true | f }) ::
            ("emissionIntensity", f -> { emissionIntensity = 2.0 | f }) ::
            ("metallicRoughness", f -> { metallicRoughness = Some({ metallic = 0.5, roughness = 0.5, texture = None }) | f }) ::
            ("maxMipLevels", f -> { maxMipLevels = 3 | f }) ::
            ("screenAoOnBlend", f -> { screenAoOnBlend = true | f }) ::
            ("decal", f -> { decal = true | f }) ::
            ("occlusion", f -> { occlusion = Some({ texture = "ao", strength = 1.0 }) | f }) ::
            ("cutoutThreshold", f -> { cutoutThreshold = 0.25 | f }) ::
            ("worldPositionOffset", f -> { worldPositionOffset = Some(Scene3d.WorldPositionOffset.Wind(Scene3d.defaultWind())) | f }) ::
            ("normalFlows", f -> { normalFlows = Some((layer, None)) | f }) ::
            ("reflections", f -> { reflections = Scene3d.Reflections.ScreenSpace | f }) ::
            ("thinSheet", f -> { thinSheet = true | f }) ::
            ("transmissionFresnel", f -> { transmissionFresnel = true | f }) ::
            ("clearcoat", f -> { clearcoat = Some({ strength = 0.8, roughness = 0.1 }) | f }) ::
            ("bumpField", f -> { bumpField = Some({ height = ShaderDoc.Field.Const(0.5), strength = 0.2 }) | f }) :: Nil;
        let merged = changes |> List.filter(nc -> {
            let (_, change) = nc;
            let p = planner();
            let base = Render3d.ScenePlan.internOf(p, fieldsOf(solid(0.3)));
            isSameObject(base, Render3d.ScenePlan.internOf(p, change(fieldsOf(solid(0.3)))))
        }) |> List.map(fst);
        Assert.assertEq(expected = (21, Nil), (List.length(changes), merged))

    /// 木の外の欄の一覧（MaterialIntern.isSameFields が比べる 21 欄と木の 3 つ・Lazy の 4 つ）。欄を足すとここのパターンでコンパイルが止まる —
    /// 足した欄を isSameFields と testEachFieldAloneKeepsTheValuesApart の表にも足してから、ここに書き足す。
    @Test
    def testFieldComparisonListsEveryField(): Unit \ Assert =
        let named = match fieldsOf(solid(0.3)) {
            case { spec = _, params = _, cutout = _, emission = _, normalMap = _, heightDepth = _, wrap = _, blend = _, doubleSided = _, emissionIntensity = _,
                   metallicRoughness = _, metallicRoughnessShade = _, shaderHash = _, texReads = _, maxMipLevels = _, screenAoOnBlend = _, decal = _,
                   occlusion = _, cutoutThreshold = _, worldPositionOffset = _, normalFlows = _, seesThrough = _, readsOffset = _, reflections = _, thinSheet = _, transmissionFresnel = _, clearcoat = _, bumpField = _ } => 28
        };
        Assert.assertEq(expected = 28, named)

    /// 材質を作る関数 make で frames コマ分の値を表へ通し、コマごとの置き換えた値を返す（コマの終わりに endPlannerFrame）。
    def internFrames(p: Render3d.ScenePlan.Planner, frames: List[List[Scene3d.Material3d]]): List[List[Scene3d.MaterialFields]] \ IO =
        frames |> List.map(ms -> {
            let out = ms |> List.map(m -> Render3d.ScenePlan.internOf(p, fieldsOf(m)));
            Render3d.ScenePlan.endPlannerFrame(p);
            out
        })

    def treesOf(prefix: String, n: Int32): List[Scene3d.Material3d] = List.range(0, n) |> List.map(i -> solidNamed("${prefix}${Int32.modulo(i, 7)}", Int32.toFloat64(i) / 1000.0))

    /// 毎コマ使う木は、世代の上限（今の世代の 128 個）を越えて 200 個でも、毎コマ前の値そのものになる。
    @Test
    def testTreesUsedEveryFrameStayOverTheLimit(): Unit \ {Assert, IO} =
        let frames = internFrames(planner(), List.range(0, 4) |> List.map(_ -> treesOf("t", 200)));
        let first = List.head(frames) |> Option.getWithDefault(Nil);
        let kept = List.drop(1, frames) |> List.forAll(later -> List.zip(first, later) |> List.forAll(ab -> isSameObject(fst(ab), snd(ab))));
        Assert.assertTrue(kept)

    /// 使わないコマの間に世代が 2 つ進んだ木は表から落ち、また来た値は前の値にならない（今までの道で描かれ、プログラムの表で数えられる）。
    @Test
    def testTreesUnusedForTwoGenerationsAreDropped(): Unit \ {Assert, IO} =
        let frames = internFrames(planner(), treesOf("a", 200) :: treesOf("b", 200) :: treesOf("a", 200) :: Nil);
        let firstA = List.head(frames) |> Option.flatMap(List.head);
        let againA = List.last(frames) |> Option.flatMap(List.head);
        Assert.assertEq(expected = Some(false), Option.flatMap(a -> Option.map(b -> isSameObject(a, b), againA), firstA))

    /// 同名の列を分けても、前の世代の材質と今の世代の材質がそれぞれ元の参照に戻る。
    @Test
    def testTextureRowsPreserveBothGenerations(): Unit \ {Assert, IO} =
        let p = planner();
        let texture = i -> Scene3d.texturedMaterial("page${Int32.toString(i)}", ShaderDoc.FilterMode.Nearest);
        let read = i -> Render3d.ScenePlan.internOf(p, fieldsOf(texture(i)));
        let old = read(0);
        discard internFrames(p, treesOf("other", 128) :: Nil);
        let first = read(1);
        let plain = () -> Render3d.ScenePlan.internOf(p, fieldsOf(solidNamed(first#spec#name, 0.25)));
        let untextured = plain();
        List.range(2, 17) |> List.forEach(i -> discard read(i));
        Assert.assertTrue(isSameObject(old, read(0)));
        Assert.assertTrue(isSameObject(first, read(1)));
        Assert.assertTrue(isSameObject(untextured, plain()));
        let linear = Render3d.ScenePlan.internOf(p, fieldsOf(Scene3d.texturedMaterial("page1", ShaderDoc.FilterMode.Linear)));
        Assert.assertTrue(not isSameObject(first, linear));
        discard internFrames(p, treesOf("next", 128) :: Nil);
        Assert.assertTrue(isSameObject(old, read(0)));
        Assert.assertTrue(isSameObject(first, read(1)))

    /// 同じ名前の材質が絵の数だけ 1 つの列に並ぶ最悪の形（絵 100 枚 × 1 体ずつ作り直す 1,000 体）の 1 コマの時間（温めた後の 10 コマの平均）を出す（知らせるだけ・門にしない）。
    @Test
    def testSameNameRowCostIsReported(): Unit \ {Assert, IO} =
        let p = planner();
        let pictures = 100;
        let frame = () -> List.range(0, 1000) |> List.map(i -> Scene3d.texturedMaterial("tex${Int32.modulo(i, pictures)}", ShaderDoc.FilterMode.Nearest));
        discard internFrames(p, List.range(0, 30) |> List.map(_ -> frame()));
        let made = List.range(0, 10) |> List.map(_ -> frame());
        let start = System.nanoTime();
        discard internFrames(p, made);
        let ms = Int64.toFloat64(System.nanoTime() - start) / 1.0e7;
        println("[material-intern] 同じ名前の列: 絵 ${pictures} 枚 × 1,000 体で ${ms} ms");
        Assert.assertTrue(ms >= 0.0)

    // ── 計画の分け方（③）──

    def groupsOf(materials: List[Scene3d.Material3d]): List[Render3d.ScenePlan.Group] \ IO =
        let placed = materials |> List.map(m -> Scene3d.meshInstance(plainTriangle(), Mat4.identity()) |> Scene3d.withMaterial(m));
        fst(Render3d.ScenePlan.groupInstances(planner(), Render3d.ProgramKey.defaultShaderVariant(), _ -> false, _ -> true, false, placed))

    /// 中身の同じ材質を 1 体ずつ作った 2 体は 1 つの候補にまとまり、両面かだけが違う 2 体は分かれる。
    @Test
    def testPlacementSharesOnlySameContent(): Unit \ {Assert, IO} =
        let same = groupsOf(solid(0.3) :: solid(0.3) :: Nil);
        let split = groupsOf(solid(0.3) :: (solid(0.3) |> Scene3d.withDoubleSided(true)) :: Nil);
        let sidedOf = (gs: List[Render3d.ScenePlan.Group]) -> gs |> List.filterMap(g -> g#surface |> Option.map(mk -> fst(mk)#doubleSided));
        Assert.assertEq(expected = (1, false :: true :: Nil), (List.length(same), sidedOf(split)))

    // ── 描き手を 2 つ（GL・偽の GL）──

    /// 材質を作る関数 make で、置いた物の場面を frames コマ描いた (GL の呼び出しの名前, draw call の数, 組んだプログラムの数, remadeMaterials)。
    def paintFrames(frames: Int32, make: Int32 -> List[Scene3d.Material3d]): (List[String], Int32, Int32, Int32) \ IO = unsafe { Read[Global], Write[Global] } as IO {
        let log = freshRecorded();
        let gl = recordingGl(log);
        let state = freshState();
        Render3d.Counts.setEnabled(state#counts, true);
        let counted = List.range(1, frames + 1) |> List.map(gen -> {
            let placed = make(gen) |> List.mapWithIndex((i, m) ->
                Scene3d.meshInstance(plainTriangle(), Mat4.translate(Vec3.v3(Int32.toFloat64(i), 0.0, 0.0))) |> Scene3d.withMaterial(m));
            paintNumbered(gl, state, Int32.toInt64(gen), noTexture, dest(), cmdOf(sceneOf(placed)) :: Nil);
            Render3d.GlRenderer.endFrame(gl, state, Int32.toInt64(gen));
            Render3d.ScenePlan.withRemadeCounts(state#planner, Render3d.Counts.takeCounts(state#counts))
        });
        (Ref.get(log#calls), counted |> List.map(c -> c#drawCalls) |> List.sum, counted |> List.map(c -> List.length(c#materialBuilds)) |> List.sum,
         counted |> List.map(c -> c#remadeMaterials) |> List.sum)
    }

    /// 同じ材質の値を渡し続けた描き手と、同じ中身で毎コマ作り直した値を渡した描き手は、同じ GL の呼び出し・同じ draw call とプログラムの数になり、
    /// 作り直した方も remadeMaterials は 0。
    @Test
    def testRemadeValuesPaintLikeHeldValues(): Unit \ {Assert, IO} =
        let held = glowing(0.3) :: glowing(0.3) :: solid(0.7) :: Nil;
        let (heldCalls, heldDraws, heldBuilds, _) = paintFrames(4, _ -> held);
        let (remadeCalls, remadeDraws, remadeBuilds, remade) = paintFrames(4, _ -> glowing(0.3) :: glowing(0.3) :: solid(0.7) :: Nil);
        Assert.assertEq(expected = (heldCalls, heldDraws, heldBuilds, 0), (remadeCalls, remadeDraws, remadeBuilds, remade))

    /// 60 コマのあいだ毎コマ材質を作り直しても（1 体ずつの光る材質・大きめの木・毎コマ withParams）、remadeMaterials は 0 のまま。
    @Test
    def testSixtyRemadeFramesCountNoRemadeMaterial(): Unit \ {Assert, IO} =
        let (_, _, _, remade) = paintFrames(60, gen -> glowing(0.3) :: glowing(0.3) :: solid(0.7) :: (glowing(0.5) |> Scene3d.withParams(Map#{ "k" => Int32.toFloat64(gen) })) :: Nil);
        Assert.assertEq(expected = 0, remade)
}
