// 場面の multiMeshes の計画（Render3d.MultiMeshPlan）と、番号を振って場面の pass・影の地図の pass へ足す所（Render3d.InstanceValues.mapBatchesWithMultiMeshes）・
// 詰めた並びの持ち越し（Render3d.InstanceValues.numberMultiMesh）。GL を呼ばない。
mod Render3d.TestMultiMeshPlan {
    import java.nio.FloatBuffer
    use Render3d.Batch.{MeshBatch}
    use Render3d.FakeGl.{cmdOf, plainTriangle, sceneOf, shadowSpot, stderrOf}
    use Render3d.InstanceValues.{MultiCarry, freshMultiCarry, mapBatchesWithMultiMeshes, numberMultiMesh, numberSpan}
    use Render3d.ScenePlan.{ScenePlan, freshPlanner, groupScenes, planScenes}

    def caps(): Render3d.ScenePlan.PlanCaps = { alphaToOne = false, poseRowLimit = 4096 }

    // カメラ（原点から 5 だけ手前・+Z を見る）の前に、n 体を少しずつずらして置いた群れ。
    def crowdAt(n: Int32, z: Float64): MultiMesh3d.MultiMesh3d =
        MultiMesh3d.build(plainTriangle(), n, i -> Mat4.translate(Vec3.v3(0.1 * Int32.toFloat64(i), 0.0, z)))

    def crowd(n: Int32): MultiMesh3d.MultiMesh3d = crowdAt(n, 0.0)

    def red(): Scene3d.Material3d =
        Scene3d.material({ name = "red", cycleRate = 0.0, bindings = Nil,
                           out = ShaderDoc.Out.Fill({ shade = ShaderDoc.Shade.Solid({ r = 0.9, g = 0.1, b = 0.1 }), alpha = ShaderDoc.Field.Const(1.0) }) })

    def withMulti(mm: MultiMesh3d.MultiMesh3d, scene: Scene3d.Scene3dCmd): Scene3d.Scene3dCmd = { multiMeshes = mm :: Nil | scene }

    /// scene を計画して番号を振った場面と、振った体の数（番号の次）。材質は全部使えると答える。
    def numbered(scene: Scene3d.Scene3dCmd): (ScenePlan[MeshBatch], Int32) \ IO =
        let (grouped, plan) = plannedOf(scene);
        numberedOf(grouped, plan)

    /// scene を計画した組と、頭の場面の計画（材質は全部使えると答える）。
    // WhyNot: numbered の本体へ計画と番号振りを並べない — 2 つの段がどちらもインライン展開され、1 つの def のコードが大きくなる。
    @DontInline
    def plannedOf(scene: Scene3d.Scene3dCmd): (Render3d.ScenePlan.Grouped, ScenePlan[Render3d.Batch.SpanBatch]) \ IO =
        let planner = freshPlanner(Render3d.DrawMode.Instanced);
        let grouped = groupScenes(planner, caps(), 1, cmdOf(scene) :: Nil);
        let answer = Vector.range(0, Vector.length(grouped#requests)) |> Vector.map(k -> k + 1);
        let (plans, _) = planScenes(planner, caps(), answer, grouped);
        match List.head(plans) {
            case Some(pl) => (grouped, pl)
            case None     => bug!("plan")
        }

    /// plan に 0 番から番号を振った場面と、振った体の数（番号の次）。
    @DontInline
    def numberedOf(grouped: Render3d.ScenePlan.Grouped, plan: ScenePlan[Render3d.Batch.SpanBatch]): (ScenePlan[MeshBatch], Int32) \ IO = unsafe { Read[Global], Write[Global] } as IO {
        let out = FloatBuffer.allocate(32 * 4096);
        let scratch = Array.repeat(Static, 32, 0.0f32);
        let next = Array#{0} @ Static;
        let carry = freshMultiCarry();
        let mapped = mapBatchesWithMultiMeshes(false, numberSpan(out, scratch, 4096, next, grouped#members), numberMultiMesh(out, scratch, 4096, next, carry, 1i64), plan);
        (mapped, Array.get(0, next))
    }

    def counts(bs: List[MeshBatch]): List[Int32] = List.map(b -> b#count, bs)

    /// 材質の無い MultiMesh は、頂点の色の batch 1 本（体の数）になる。
    @Test
    def testVertexColorMultiMeshIsOnePlainBatch(): Unit \ {Assert, IO} =
        let (p, used) = numbered(withMulti(crowd(5), sceneOf(Nil)));
        Assert.assertEq(expected = (5 :: Nil, 0, 5), (counts(p#draws#plain), List.length(p#draws#opaque), used))

    /// 材質のある MultiMesh は、材質の batch 1 本になる（頂点の色の batch には入らない）。
    @Test
    def testMaterialMultiMeshIsOneMaterialBatch(): Unit \ {Assert, IO} =
        let (p, _) = numbered(withMulti(crowd(4) |> MultiMesh3d.withMaterial(red()), sceneOf(Nil)));
        Assert.assertEq(expected = (0, 4 :: Nil), (List.length(p#draws#plain), p#draws#opaque |> List.map(d -> Render3d.Batch.batchOfMaterialBatch(d)#count)))

    /// 半透明を頼まれた MultiMesh は、不透明の材質の batch で描く（半透明の列に入らない）。
    @Test
    def testBlendRequestDrawsOpaque(): Unit \ {Assert, IO} = unsafe { Read[Global], Write[Global] } as IO {
        let glass = red() |> Scene3d.withAlphaBlend(true);
        let lists = Ref.fresh(Static, (0, 0));
        let said = stderrOf(() -> unsafe { Read[Global], Write[Global] } as IO {
            let (p, _) = numbered(withMulti(crowd(3) |> MultiMesh3d.withMaterial(glass), sceneOf(Nil)));
            Ref.put((List.length(p#draws#opaque), List.length(p#draws#blended)), lists)
        });
        Assert.assertEq(expected = ((1, 0), true), (Ref.get(lists), String.contains(substr = "不透明として描く", said)))
    }

    /// 骨の重みを持つ形の MultiMesh は、バインドポーズで描くと 1 回知らせる。
    @Test
    def testSkinnedShapeIsReported(): Unit \ {Assert, IO} =
        let skinned = MultiMesh3d.build(Render3d.FakeGl.skinnedTriangle(), 3, i -> Mat4.translate(Vec3.v3(0.1 * Int32.toFloat64(i), 0.0, 0.0)));
        let said = stderrOf(() -> discard numbered(withMulti(skinned, sceneOf(Nil))));
        Assert.assertTrue(String.contains(substr = "バインドポーズで描く", said))

    /// MultiMesh だけの場面でも、スポットの影の地図に MultiMesh を描く。
    @Test
    def testSpotShadowCastsMultiMesh(): Unit \ {Assert, IO} =
        let (p, _) = numbered({ spotLights = shadowSpot() :: Nil | withMulti(crowd(6), sceneOf(Nil)) });
        Assert.assertEq(expected = (6 :: Nil) :: Nil, p#shadowPlans |> List.map(s -> counts(s#plain)))

    /// MultiMesh だけの場面でも、太陽の影の地図に MultiMesh を描く。
    @Test
    def testSunShadowCastsMultiMesh(): Unit \ {Assert, IO} =
        let sun = { shadow = Some({ mapSize = 64, pcfRadius = 1 | Scene3d.directionalShadow() }) | Scene3d.directionalLight(Vec3.v3(0.3, -1.0, 0.4)) };
        let (p, _) = numbered({ directionalLight = Some(sun) | withMulti(crowd(6), sceneOf(Nil)) });
        Assert.assertEq(expected = (6 :: Nil) :: Nil, p#shadowPlans |> List.map(s -> counts(s#plain)))

    /// 点光源の影の面（6 つ）のうち群れに掛かる面に MultiMesh を描き、並びを詰めるのは 1 回だけ（番号は体の数だけ進む）。
    @Test
    def testPointShadowFacesShareOnePacking(): Unit \ {Assert, IO} =
        let lamp = { position = Vec3.v3(0.2, 1.0, 0.0), color = { r = 1.0, g = 1.0, b = 1.0 }, intensity = 1.0, range = 10.0 };
        let scene = { pointShadows = Some({ maxShadowedLights = 1, mapSize = 32 | Scene3d.pointShadowMap() }), pointLights = lamp :: Nil | withMulti(crowd(6), sceneOf(Nil)) };
        let (p, used) = numbered(scene);
        let faces = p#shadowPlans |> List.filter(s -> List.exists(b -> b#count == 6, s#plain));
        let firsts = faces |> List.flatMap(s -> List.map(b -> b#first, s#plain)) |> List.toSet;
        Assert.assertEq(expected = (true, 6, 1), (List.length(faces) >= 1, used, Set.size(firsts)))

    /// カメラの後ろの群れは場面の pass で描かず、スポットの影の地図には描く。
    @Test
    def testOutsideCameraStillCastsShadow(): Unit \ {Assert, IO} =
        let spot = { position = Vec3.v3(0.0, 5.0, -20.0), target = Vec3.v3(0.0, 0.0, -20.0) | shadowSpot() };
        let (p, _) = numbered({ spotLights = spot :: Nil | withMulti(crowdAt(4, -20.0), sceneOf(Nil)) });
        Assert.assertEq(expected = (Nil, (4 :: Nil) :: Nil), (counts(p#draws#plain), p#shadowPlans |> List.map(s -> counts(s#plain))))

    /// 同じ群れを同じフレームで 2 台のカメラから見る。原点の群れは z = -5 から見え、同じ向きの z = 10 からは見えない。
    @Test
    def testMultiMeshUsesEachScenesFrustum(): Unit \ {Assert, IO} =
        let front = withMulti(crowd(5), sceneOf(Nil));
        let behind = { camera = { eye = Vec3.v3(0.0, 0.0, 10.0) | front#camera } | front };
        let planner = freshPlanner(Render3d.DrawMode.Instanced);
        let grouped = groupScenes(planner, caps(), 1, cmdOf(front) :: cmdOf(behind) :: Nil);
        let (plans, _) = planScenes(planner, caps(), Vector#{}, grouped);
        let (visible, hidden) = match plans {
            case first :: second :: Nil => (first, second)
            case _ => bug!("expected two scene plans")
        };
        let (_, frontCount) = numberedOf(grouped, visible);
        let (_, behindCount) = numberedOf(grouped, hidden);
        Assert.assertEq(expected = (5, 0), (frontCount, behindCount))

    /// どの pass の視錐台にも掛からない群れは詰めない（番号が進まない）。
    @Test
    def testInvisibleMultiMeshIsNotPacked(): Unit \ {Assert, IO} =
        let (p, used) = numbered(withMulti(crowdAt(4, -20.0), sceneOf(Nil)));
        Assert.assertEq(expected = (Nil, 0), (counts(p#draws#plain), used))

    /// 奥行きの書き出しの場面では、cutout の材質の MultiMesh は材質の batch・ただの材質の MultiMesh は形だけの batch で書く。
    @Test
    def testDepthOutputFollowsTheMaterialRule(): Unit \ {Assert, IO} =
        let depth = (m: Scene3d.Material3d) -> { output = Scene3d.Output.Depth({ near = 0.5, range = 12.0 }) | withMulti(crowd(3) |> MultiMesh3d.withMaterial(m), sceneOf(Nil)) };
        let (cut, _) = numbered(depth(red() |> Scene3d.withCutout(true)));
        let (plain, _) = numbered(depth(red()));
        Assert.assertEq(expected = ((0, 1), (1, 0)), ((List.length(cut#draws#plain), List.length(cut#draws#opaque)), (List.length(plain#draws#plain), List.length(plain#draws#opaque))))

    // ── 持ち越し ──

    // mm を世代 gen で詰めた 32 × 体の数の並び。
    def packedAt(carry: MultiCarry, gen: Int64, mm: MultiMesh3d.MultiMesh3d): List[Float32] \ IO = unsafe { Read[Global], Write[Global] } as IO {
        let n = MultiMesh3d.countOf(mm);
        let out = FloatBuffer.allocate(32 * n);
        discard numberMultiMesh(out, Array.repeat(Static, 32, 0.0f32), n, Array#{0} @ Static, carry, gen, mm);
        List.range(0, 32 * n) |> List.map(i -> out.get(i))
    }

    /// キャッシュが有効でも境目の行列だけが変わり、色は元の群れの添字を参照する。
    @Test
    def testPatchKeepsTintIndex(): Unit \ {Assert, IO} = unsafe { Read[Global], Write[Global] } as IO {
        let base = crowd(515) |> MultiMesh3d.withColors(i -> if (i == 256) Color.rgb(1.0, 0.0, 0.0) else Color.rgb(0.0, 1.0, 0.0));
        let carry = freshMultiCarry();
        let packed = (gen: Int64, mm: MultiMesh3d.MultiMesh3d) -> {
            let out = FloatBuffer.allocate(515 * 32);
            discard numberMultiMesh(out, Array.repeat(Static, 32, 0.0f32), 515, Array#{0} @ Static, carry, gen, mm);
            out
        };
        let first = packed(1i64, base);
        Assert.assertEq(expected = (1.0f32, 0.0f32), (first.get(256 * 32 + 28), first.get(512 * 32 + 28)));
        discard packed(2i64, base);
        let changed = base |> MultiMesh3d.withTransformsIn({ start = 255, end = 257 }, i -> Mat4.translate(Vec3.v3(0.0, Int32.toFloat64(i), 0.0)));
        let third = packed(3i64, changed);
        Assert.assertEq(expected = (255.0f32, 256.0f32, 0.0f32), (third.get(255 * 32 + 13), third.get(256 * 32 + 13), third.get(257 * 32 + 13)));
        Assert.assertEq(expected = (1.0f32, 0.0f32), (third.get(256 * 32 + 28), third.get(512 * 32 + 28)))
    }

    /// 大きい配列を再利用して一部だけ詰めた後、上限を解除しても末尾に前の群れの値が残らない。
    @Test
    def testCarryCapacityGrowth(): Unit \ {Assert, IO} = unsafe { Read[Global], Write[Global] } as IO {
        let base = crowd(270);
        let carry = freshMultiCarry();
        Ref.put(Array.repeat(Static, 256 * 32, -99.0f32) :: Array.repeat(Static, 256 * 32, -99.0f32) :: Nil, carry#free);
        let packed = (gen: Int64, n: Int32) -> {
            let out = FloatBuffer.allocate(n * 32);
            discard numberMultiMesh(out, Array.repeat(Static, 32, 0.0f32), n, Array#{0} @ Static, carry, gen, base);
            out
        };
        discard packed(1i64, 258);
        discard packed(2i64, 258);
        Assert.assertEq(expected = 26.9f32, packed(3i64, 270).get(269 * 32 + 12))
    }

    /// GPU の境界は形の原点から測る。離れた位置の体でも原点から 1 の頂点を落とさない。
    @Test
    def testMultiMeshExtentCoversOriginOffset(): Unit \ {Assert, IO} = unsafe { Read[Global], Write[Global] } as IO {
        let mm = crowdAt(2, 100000.0);
        let out = FloatBuffer.allocate(64);
        discard numberMultiMesh(out, Array.repeat(Static, 32, 0.0f32), 2, Array#{0} @ Static, freshMultiCarry(), 1i64, mm);
        Assert.assertEq(expected = true, out.get(27) >= 1.0f32 and out.get(59) >= 1.0f32)
    }

    @Test
    def testCachedMultiBatchMovesAfterClipping(): Unit \ {Assert, IO} = unsafe { Read[Global], Write[Global] } as IO {
        let mm = crowd(3);
        let carry = freshMultiCarry();
        let row = (gen, first, cap) -> {
            let b = numberMultiMesh(FloatBuffer.allocate(32 * 6), Array.repeat(Static, 32, 0.0f32), cap, Array#{first} @ Static, carry, gen, mm);
            (b#first, b#count)
        };
        Assert.assertEq(expected = ((0,3), (0,3), (2,2), (2,3)),
            (row(1i64,0,3), row(2i64,0,3), row(2i64,2,4), row(3i64,2,5)))
    }

    @Test
    def testDepthSkipsMultiShadow(): Unit \ {Assert, IO} =
        let sun = { shadow = Some(Scene3d.directionalShadow()) | Scene3d.directionalLight(Vec3.v3(0.3, -1.0, 0.4)) };
        let (p, _) = numbered({ output = Scene3d.Output.Depth({ near = 0.1, range = 100.0 }), directionalLight = Some(sun) | withMulti(crowd(6), sceneOf(Nil)) });
        Assert.assertEq(expected = (true, 6 :: Nil), (List.isEmpty(p#shadowPlans), counts(p#draws#plain)))

    /// MultiMesh の体の 31 個目（画素の模様で残す割合）はどの体も 1（前に scratch に残った値を使わない）。
    @Test
    def testMultiMeshDitherOpacityIsOne(): Unit \ {Assert, IO} = unsafe { Read[Global], Write[Global] } as IO {
        let n = 3;
        let mm = crowd(n);
        let out = FloatBuffer.allocate(32 * n);
        discard numberMultiMesh(out, Array.repeat(Static, 32, 0.5f32), n, Array#{0} @ Static, freshMultiCarry(), 1i64, mm);
        Assert.assertEq(expected = List.repeat(n, 1.0f32), List.range(0, n) |> List.map(i -> out.get(32 * i + 31)))
    }

    /// 同じ値を続けて渡すと 3 コマ目からは控えを写すが、並びは毎回詰めた物と同じ。
    @Test
    def testCarriedValuesMatchFreshPacking(): Unit \ {Assert, IO} =
        let mm = crowd(5) |> MultiMesh3d.withColors(i -> Color.rgb(0.2 * Int32.toFloat64(i), 0.4, 0.6));
        let fresh = packedAt(freshMultiCarry(), 1i64, mm);
        let carry = freshMultiCarry();
        let runs = List.range(1, 5) |> List.map(gen -> packedAt(carry, Int32.toInt64(gen), mm));
        Assert.assertEq(expected = List.repeat(4, fresh), runs)

    /// 2 コマずつ生きる値を替えながら渡しても（控えを使い回す道）、どのコマの並びも毎回詰めた物と同じ。
    @Test
    def testTwoFrameValuesStayCorrect(): Unit \ {Assert, IO} =
        let carry = freshMultiCarry();
        let values = List.range(0, 4) |> List.map(k -> crowdAt(4, 0.5 * Int32.toFloat64(k)));
        let frames = values |> List.flatMap(mm -> mm :: mm :: Nil) |> List.mapWithIndex((gen, mm) -> (gen, mm));
        let carried = frames |> List.map(match (gen, mm) -> packedAt(carry, Int32.toInt64(gen + 1), mm));
        let fresh = frames |> List.map(match (_, mm) -> packedAt(freshMultiCarry(), 1i64, mm));
        Assert.assertEq(expected = fresh, carried)

    // ── 影の口（withCastShadows）と控えの鍵 ──

    /// 偽の群れは影の地図に入らず場面の pass には入り、真の群れは今のまま影にも入る。
    @Test
    def testQuietMultiMeshStaysOutOfShadowMapButIsLit(): Unit \ {Assert, IO} =
        let spot = (mm: MultiMesh3d.MultiMesh3d) -> numbered({ spotLights = shadowSpot() :: Nil | withMulti(mm, sceneOf(Nil)) });
        let (quiet, _) = spot(crowd(4) |> MultiMesh3d.withCastShadows(false));
        let (loud, _) = spot(crowd(4));
        Assert.assertEq(expected = ((4 :: Nil, Nil), (4 :: Nil, (4 :: Nil) :: Nil)),
                        ((counts(quiet#draws#plain), quiet#shadowPlans |> List.flatMap(s -> counts(s#plain))), (counts(loud#draws#plain), loud#shadowPlans |> List.map(s -> counts(s#plain)))))

    def glowing(k: Float64): Scene3d.Material3d = red() |> Scene3d.withEmissionIntensity(k)

    /// emission だけ違う 2 群れ（transforms は同じ参照）を同じコマに続けて詰めても、19 番はそれぞれの値になる。
    @Test
    def testCarryDoesNotMixEmissionOfSharedTransforms(): Unit \ {Assert, IO} =
        let base = crowd(3);
        let a = base |> MultiMesh3d.withMaterial(glowing(2.0));
        let b = base |> MultiMesh3d.withMaterial(glowing(5.0));
        let carry = freshMultiCarry();
        discard List.range(1, 5) |> List.map(gen -> { discard packedAt(carry, Int32.toInt64(gen), a); packedAt(carry, Int32.toInt64(gen), b) });
        let at19 = (mm: MultiMesh3d.MultiMesh3d) -> List.nth(19, packedAt(carry, 5i64, mm));
        Assert.assertEq(expected = (Some(2.0f32), Some(5.0f32)), (at19(a), at19(b)))

    /// colors だけ違う 2 群れ（transforms は同じ参照）も、控えを取り違えず毎コマ詰めた物と同じ。
    @Test
    def testCarryDoesNotMixColorsOfSharedTransforms(): Unit \ {Assert, IO} =
        let base = crowd(3);
        let a = base |> MultiMesh3d.withColors(_ -> Color.rgb(1.0, 0.0, 0.0));
        let b = base |> MultiMesh3d.withColors(_ -> Color.rgb(0.0, 0.0, 1.0));
        let carry = freshMultiCarry();
        let frames = List.range(1, 6) |> List.map(gen -> (packedAt(carry, Int32.toInt64(gen), a), packedAt(carry, Int32.toInt64(gen), b)));
        let fresh = (packedAt(freshMultiCarry(), 1i64, a), packedAt(freshMultiCarry(), 1i64, b));
        Assert.assertEq(expected = List.repeat(5, fresh), frames)

    /// 行列が毎コマ変わっても、共有した色と新しい色はその場で線形化した結果に一致する。
    @Test
    def testMovingMultiMeshKeepsLinearTints(): Unit \ {Assert, IO} =
        let base = crowd(3) |> MultiMesh3d.withColors(i -> Color.rgb(0.01, 0.3, Int32.toFloat64(i)));
        let carry = freshMultiCarry();
        List.range(1, 7) |> List.forEach(gen -> {
            let mm = base |> MultiMesh3d.withTransforms(i -> Mat4.translate(Vec3.v3(0.0, Int32.toFloat64(i), Int32.toFloat64(gen))));
            let changed = if (gen == 4) mm |> MultiMesh3d.withColors(_ -> Color.rgb(0.8, 0.5, 0.1)) else mm;
            Assert.assertEq(expected = packedAt(freshMultiCarry(), 1i64, changed), packedAt(carry, Int32.toInt64(gen), changed))
        })

    /// withCastShadows を毎コマ掛け直す使い方でも、transforms の参照が同じなので控えは外れず（鍵 1 つ）、並びは毎回詰めた物と同じ。
    @Test
    def testCarrySurvivesReapplyingCastShadowsEveryFrame(): Unit \ {Assert, IO} = unsafe { Read[Global], Write[Global] } as IO {
        let base = crowd(3) |> MultiMesh3d.withColors(i -> Color.rgb(0.1 * Int32.toFloat64(i), 0.2, 0.3));
        let carry = freshMultiCarry();
        let runs = List.range(1, 6) |> List.map(gen -> packedAt(carry, Int32.toInt64(gen), base |> MultiMesh3d.withCastShadows(false)));
        let fresh = packedAt(freshMultiCarry(), 1i64, base);
        Assert.assertEq(expected = (List.repeat(5, fresh), 1), (runs, Array.get(0, carry#maps).size()))
    }

    @Test
    def testMultiStreamInvalidatesOverlappingRows(): Unit \ {Assert, IO} = unsafe { Read[Global], Write[Global] } as IO {
        let stream = Render3d.InstanceValues.freshStream();
        let carry = freshMultiCarry();
        let out = FloatBuffer.allocate(32 * 64);
        let scratch = Array.repeat(Static, 32, 0.0f32);
        let half = crowd(32);
        let full = crowdAt(64, 10.0);
        let pack = (gen, groups) -> {
            let changes = Render3d.InstanceValues.beginStream(stream, 64, true);
            let current = { changes = changes | carry };
            groups |> List.forEach(mm -> {
                discard numberMultiMesh(out, scratch, 64, stream#next, current, gen, mm)
            });
            match changes { case Some(c) => Array.get(0, c#dirty) case None => -1 }
        };
        let two = half :: half :: Nil;
        let a = pack(1i64, two);
        let b = pack(2i64, two);
        let c = pack(3i64, full :: Nil);
        let d = pack(4i64, two);
        Assert.assertEq(expected = (64, 0, 64, 64), (a, b, c, d))
    }

    @Test
    def testBlocksKeepShortTailAndShadowCasters(): Unit \ {Assert, IO} =
        let mm = MultiMesh3d.build(plainTriangle(), 515, i ->
            Mat4.translate(Vec3.v3(0.0, 0.0, if (i < 256) -20.0 else if (i < 512) -500.0 else 0.0)));
        let spot = { position = Vec3.v3(0.0, 5.0, -20.0), target = Vec3.v3(0.0, 0.0, -20.0) | shadowSpot() };
        let (p, used) = numbered(withMulti(mm, sceneOf(Nil)));
        let (_, shared) = numbered({ spotLights = spot :: Nil | withMulti(mm, sceneOf(Nil)) });
        let (_, colored) = numbered(withMulti(MultiMesh3d.withColors(_ -> Color.rgb(1.0, 0.0, 0.0), mm), sceneOf(Nil)));
        Assert.assertEq(expected = (3 :: Nil, 3, 259, 3), (counts(p#draws#plain), used, shared, colored))

    /// 別の場面が先に材質を登録した時も、通常の batch と同じ群れが今の表の番号を使う。
    @Test
    def testCachedHandleOrder(): Unit \ {Assert, IO} =
        let planner = freshPlanner(Render3d.DrawMode.Instanced);
        let mm = crowd(2) |> MultiMesh3d.withMaterial(red());
        let head = MultiMesh3d.headOf(mm);
        let items = List.range(0, 16) |> List.map(_ -> head);
        let scene = withMulti(mm, sceneOf(items));
        let other = withMulti(crowd(1) |> MultiMesh3d.withMaterial(red() |> Scene3d.withDoubleSided(true)), sceneOf(Nil));
        discard groupScenes(planner, caps(), 1, cmdOf(scene) :: Nil);
        Render3d.ScenePlan.endPlannerFrame(planner);
        let second = groupScenes(planner, caps(), 1, cmdOf(other) :: cmdOf(scene) :: Nil);
        let third = groupScenes(planner, caps(), 1, cmdOf(scene) :: Nil);
        match (second#scenes, third#scenes) {
            case (_ :: a :: Nil, b :: Nil) =>
                let handles = (x: Render3d.ScenePlan.GroupedScene) -> (List.map(g -> g#handle, x#groups), List.map(m -> m#handle, x#multis));
                Assert.assertEq(expected = ((1 :: Nil, 1 :: Nil), (0 :: Nil, 0 :: Nil)), (handles(a), handles(b)))
            case _ => bug!("scene count")
        }

    /// 同じ MultiMesh を違うシェーダーの版で使うとき、前の場面のフラグを残さない。
    @Test
    def testMultiMeshChangesVariant(): Unit \ {Assert, IO} =
        let planner = freshPlanner(Render3d.DrawMode.Instanced);
        let mm = crowd(2) |> MultiMesh3d.withMaterial(red());
        let check = (on: Bool) -> {
            let v = { psx = on | Render3d.ProgramKey.defaultShaderVariant() };
            let rows = Render3d.MultiMeshPlan.groupedOf(planner, Render3d.ScenePlan.freshTables(), _ -> true, false, v, false, mm :: Nil);
            match rows {
                case row :: Nil => Option.map(pair -> Render3d.ProgramKey.variantOfKind(snd(pair))#psx, row#surface)
                case _ => bug!("multi count")
            }
        };
        Assert.assertEq(expected = (Some(false), Some(true), Some(false)), (check(false), check(true), check(false)))
}
