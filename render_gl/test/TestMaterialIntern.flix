// 描き手の、材質の中身で引く表（Render3d.ScenePlan.MaterialIntern）。同じ中身の材質を同じ値にまとめ、絵の名前や木の外の欄の違う材質はまとめない。
// 描き手を 2 つ作り、同じ材質の値を渡し続けた方と、同じ中身で毎コマ作り直した値を渡した方が、同じ GL の呼び出し・同じ数になるかも固定する。
mod Render3d.TestMaterialIntern {
    import java.lang.Object
    import java.lang.ref.WeakReference
    use Render3d.FakeGl.{cmdOf, dest, freshRecorded, freshState, noTexture, paintNumbered, plainTriangle, recordingGl, sceneOf}

    /// 赤の量 red の材質（呼ぶたびに木を組み直す）。
    def solid(red: Float64): Scene3d.Material3d =
        Scene3d.material({ name = "solid", cycleRate = 0.0, bindings = Nil,
                           out = ShaderDoc.Out.Fill({ shade = ShaderDoc.Shade.Solid({ r = red, g = 0.5, b = 0.5 }), alpha = ShaderDoc.Field.Const(1.0) }) })

    /// 自分で光る、大きめの木の材質（呼ぶたびに木を組み直す）。
    def glowing(red: Float64): Scene3d.Material3d =
        let wave = ShaderDoc.Field.Bin({ op = ShaderDoc.BinOp.Mul, a = ShaderDoc.Field.Param({ name = "k" }), b = ShaderDoc.Field.Const(red) });
        solid(red) |> Scene3d.withEmission(ShaderDoc.Shade.Rgb({ r = wave, g = ShaderDoc.Field.Const(0.2), b = ShaderDoc.Field.Const(0.1) }))

    def fieldsOf(m: Scene3d.Material3d): Scene3d.MaterialFields = Scene3d.materialFieldsOf(m)

    def isSameObject(a: Scene3d.MaterialFields, b: Scene3d.MaterialFields): Bool \ IO =
        new WeakReference(unchecked_cast(a as Object)).refersTo(unchecked_cast(b as Object))

    def planner(): Render3d.ScenePlan.Planner \ IO = Render3d.ScenePlan.freshPlanner(Render3d.DrawMode.Instanced)

    // ── 表 ──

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
        Assert.assertEq(expected = "b" :: Nil, Scene3d.materialTexReadsOf(b) |> List.map(fst) |> List.distinct)

    /// 木が同じで params の違う材質は、前の値の木を借り、自分の params のまま。
    @Test
    def testOtherParamsBorrowTheTreeAndKeepTheirParams(): Unit \ {Assert, IO} =
        let p = planner();
        let first = Render3d.ScenePlan.internOf(p, fieldsOf(glowing(0.3) |> Scene3d.withParams(Map#{ "k" => 1.0 })));
        let second = Render3d.ScenePlan.internOf(p, fieldsOf(glowing(0.3) |> Scene3d.withParams(Map#{ "k" => 2.0 })));
        Assert.assertEq(expected = (true, Some(2.0)), (ShaderGen.isSameSpec(first#spec, second#spec), Map.get("k", second#params)))

    /// 木が同じで両面かの違う材質はまとめない（まとめると裏の面の描き方が入れ替わる）。
    @Test
    def testOtherSurfaceFlagKeepsItsFlag(): Unit \ {Assert, IO} =
        let p = planner();
        discard Render3d.ScenePlan.internOf(p, fieldsOf(solid(0.3)));
        Assert.assertTrue(Render3d.ScenePlan.internOf(p, fieldsOf(solid(0.3) |> Scene3d.withDoubleSided(true)))#doubleSided)

    /// 木の外の欄の一覧（MaterialIntern.isSameSurface が比べる欄と木の 3 つ・Lazy の 3 つ）。欄を足すとここのパターンでコンパイルが止まる —
    /// 足した欄を isSameSurface にも足してから、ここに書き足す。
    @Test
    def testSurfaceComparisonListsEveryField(): Unit \ Assert =
        let named = match fieldsOf(solid(0.3)) {
            case { spec = _, params = _, cutout = _, emission = _, normalMap = _, wrap = _, blend = _, doubleSided = _, emissionIntensity = _,
                   metallicRoughness = _, metallicRoughnessShade = _, shaderHash = _, texReads = _, maxMipLevels = _, screenAoOnBlend = _, decal = _,
                   occlusion = _, cutoutThreshold = _, worldPositionOffset = _, normalFlows = _, seesThrough = _, reflections = _, transmissionFresnel = _ } => 23
        };
        Assert.assertEq(expected = 23, named)

    // ── 描き手を 2 つ（GL・偽の GL）──

    /// 材質を作る関数 make で、置いた物 3 つ（2 つは同じ中身）の場面を frames コマ描いた (GL の呼び出しの名前, draw call の数, 組んだプログラムの数, remadeMaterials)。
    def paintFrames(frames: Int32, make: Int32 -> List[Scene3d.Material3d]): (List[String], Int32, Int32, Int32) \ IO =
        let log = freshRecorded();
        let gl = recordingGl(log);
        let state = freshState();
        Render3d.Counts.setEnabled(state#counts, true);
        let counted = List.range(1, frames + 1) |> List.map(gen -> {
            let placed = make(gen) |> List.mapWithIndex((i, m) ->
                Scene3d.meshInstance(plainTriangle(), Mat4.translate(Vec3.v3(Int32.toFloat64(i), 0.0, 0.0))) |> Scene3d.withMaterial(m));
            paintNumbered(gl, state, Int32.toInt64(gen), noTexture, dest(), cmdOf(sceneOf(placed)) :: Nil);
            Render3d.endFrame(gl, state, Int32.toInt64(gen));
            Render3d.ScenePlan.withRemadeCounts(state#planner, Render3d.Counts.takeCounts(state#counts))
        });
        (Ref.get(log#calls), counted |> List.map(c -> c#drawCalls) |> List.sum, counted |> List.map(c -> List.length(c#materialBuilds)) |> List.sum,
         counted |> List.map(c -> c#remadeMaterials) |> List.sum)

    /// 同じ材質の値を渡し続けた描き手と、同じ中身で毎コマ作り直した値を渡した描き手は、同じ GL の呼び出し・同じ draw call とプログラムの数になり、
    /// 作り直した方も remadeMaterials は 0。
    @Test
    def testRemadeValuesPaintLikeHeldValues(): Unit \ {Assert, IO} =
        let held = glowing(0.3) :: glowing(0.3) :: solid(0.7) :: Nil;
        let (heldCalls, heldDraws, heldBuilds, _) = paintFrames(4, _ -> held);
        let (remadeCalls, remadeDraws, remadeBuilds, remade) = paintFrames(4, _ -> glowing(0.3) :: glowing(0.3) :: solid(0.7) :: Nil);
        Assert.assertEq(expected = (heldCalls, heldDraws, heldBuilds, 0), (remadeCalls, remadeDraws, remadeBuilds, remade))

    /// 60 コマのあいだ毎コマ材質を作り直しても、remadeMaterials は 0 のまま（View で材質を作るゲームが描き手の側で払う代金が戻らない）。
    @Test
    def testSixtyRemadeFramesCountNoRemadeMaterial(): Unit \ {Assert, IO} =
        let (_, _, _, remade) = paintFrames(60, gen -> glowing(0.3) :: solid(0.7) :: (glowing(0.5) |> Scene3d.withParams(Map#{ "k" => Int32.toFloat64(gen) })) :: Nil);
        Assert.assertEq(expected = 0, remade)

    /// 表の上限（木 256 個）より多い木を毎コマ作り直すと、表から落ちた木の材質は今までの道（プログラムの表の SameTree）で数える
    /// （木 300 個 × 2 コマ目の 1 コマで 300。FGE_HASH_COLLIDE=1 ではプログラムの表の鍵がぶつかって組み直す分が減るので、0 でないことだけを見る）。上限の中の 50 個なら 0。
    @Test
    def testTreesOverTheLimitCountAsRemade(): Unit \ {Assert, IO} =
        let trees = (n: Int32) -> (_: Int32) -> List.range(0, n) |> List.map(i -> solid(Int32.toFloat64(i) / 1000.0));
        let overRef = Ref.fresh(Static, 0);
        // WhyNot: 知らせを捨てずに流さない — FGE_HASH_COLLIDE=1 ではプログラムの表の鍵が 1 つに 8 個を超えてぶつかり、その知らせが出る。
        discard Render3d.FakeGl.stderrOf(() -> { let (_, _, _, n) = paintFrames(2, trees(300)); Ref.put(n, overRef) });
        let over = Ref.get(overRef);
        let (_, _, _, within) = paintFrames(2, trees(50));
        Assert.assertEq(expected = (true, 0), (over > 0, within))
}
