// 影の地図の pass の計画と描き先の寿命の表（Render3d.ShadowMaps）が、どの鍵の描き先へ描かせ・いつ作らせ・捨てさせるかを固定する。
// GPU を呼ばない関数（呼ばれた順に "create 64/0"・"destroy 64/0" を控える）で表を育て、控えと表を読む。

mod Render3d.TestShadowMaps {
    use Render3d.ShadowMaps
    use Render3d.ShadowMaps.{ShadowMapUse, ShadowSampling}

    // ── 組み立て ──

    def planner(): Render3d.ScenePlan.Planner \ IO = Render3d.ScenePlan.freshPlanner(Render3d.DrawMode.Instanced)

    /// 一辺 size・pcfRadius pcf の影を落とすスポット（pickLights の後の並びの index 番目）の材料（物は無い）。
    def spotPlan(size: Int32, pcf: Int32, index: Int32): Render3d.ShadowPlan[Int32] =
        let spot = { shadow = Some({ mapSize = size, bias = 0.001, pcfRadius = pcf, strength = 1.0 }) | Scene3d.spotLight(Vec3.v3(0.0, 5.0, 0.0), Vec3.zero(), 1.0) };
        let settings = { mapSize = size, bias = 0.001, pcfRadius = pcf, strength = 1.0 };
        { caster = { matrix = Scene3d.Backend.shadowMatrix(spot), frustum = Scene3d.Backend.shadowFrustumOf(spot), settings = settings },
          light = Render3d.ShadowLight.Spot(index), plain = Nil, skinned = Nil }

    def keysOf(uses: List[List[ShadowMapUse]]): List[List[(Int32, Int32)]] = uses |> List.map(List.map(u -> ShadowMaps.pairOf(u#key)))

    def pcfOf(u: ShadowMapUse): Int32 = match u#sampling {
        case ShadowSampling.Spot(s) => s#pcfRadius
        case ShadowSampling.Sun(s)  => s#pcfRadius
        case ShadowSampling.Point(a, _) => a#pcfRadius
    }

    /// f の答え（f が標準エラーへ書く知らせは捨てる）。
    def quietly(f: Unit -> List[List[ShadowMapUse]] \ IO): List[List[ShadowMapUse]] \ IO = unsafe { Read[Global], Write[Global] } as IO {
        let out = Ref.fresh(Global, Nil);
        discard Render3d.FakeGl.stderrOf(() -> unsafe { Read[Global], Write[Global] } as IO { Ref.put(f(), out) });
        Ref.get(out)
    }

    def labelOf(key: ShadowMaps.Key): String = match ShadowMaps.pairOf(key) {
        case (size, ordinal) => "${size}/${ordinal}"
    }

    /// 呼ばれた順を控える Allocator。
    def recordingAllocator(log: Ref[List[String], Global]): ShadowMaps.Allocator =
        { create = key -> unsafe { Read[Global], Write[Global] } as IO { Ref.put("create ${labelOf(key)}" :: Ref.get(log), log) },
          destroy = key -> unsafe { Read[Global], Write[Global] } as IO { Ref.put("destroy ${labelOf(key)}" :: Ref.get(log), log) } }

    // ── 計画 ──

    /// 同じ一辺の地図は、場面をまたいでも同じ prepare の中で何枚目かの番号で分かれる（一辺が違えば 0 から）。
    @Test
    def testSameSizeAcrossScenesGetsNextOrdinal(): Unit \ {Assert, IO} =
        let uses = ShadowMaps.assign(planner(), ShadowMaps.fresh(), 0i64, (spotPlan(64, 0, 0) :: Nil) :: (spotPlan(64, 0, 0) :: spotPlan(128, 0, 1) :: Nil) :: Nil);
        Assert.assertEq(expected = ((64, 0) :: Nil) :: ((64, 1) :: (128, 0) :: Nil) :: Nil, keysOf(uses))

    /// 上限を超える一辺は上限の一辺の鍵で描く。
    @Test
    def testOversizedMapUsesTheLimit(): Unit \ {Assert, IO} =
        let uses = quietly(() -> ShadowMaps.assign(planner(), ShadowMaps.fresh(), 0i64, (spotPlan(Scene3d.shadowLimits()#mapSize * 2, 0, 0) :: Nil) :: Nil));
        Assert.assertEq(expected = ((Scene3d.shadowLimits()#mapSize, 0) :: Nil) :: Nil, keysOf(uses))

    /// スポットの pcfRadius は上限で頭打ちにし、負は 0 にする。
    @Test
    def testSpotPcfIsClamped(): Unit \ {Assert, IO} =
        let uses = quietly(() -> ShadowMaps.assign(planner(), ShadowMaps.fresh(), 0i64, (spotPlan(64, Scene3d.shadowLimits()#pcfRadius + 3, 0) :: spotPlan(32, -2, 1) :: Nil) :: Nil));
        Assert.assertEq(expected = (Scene3d.shadowLimits()#pcfRadius :: 0 :: Nil) :: Nil, uses |> List.map(List.map(pcfOf)))

    // ── 寿命 ──

    /// 同じ鍵は 1 回だけ作らせる（2 回目の ensure は作らない）。
    @Test
    def testEnsureCreatesOnce(): Unit \ {Assert, IO} = unsafe { Read[Global], Write[Global] } as IO {
        let log = Ref.fresh(Global, Nil);
        let table = ShadowMaps.fresh();
        let first = ShadowMaps.ensure(table, recordingAllocator(log), 1i64, ShadowMaps.keyOf(64, 0));
        let second = ShadowMaps.ensure(table, recordingAllocator(log), 2i64, ShadowMaps.keyOf(64, 0));
        Assert.assertEq(expected = (true, false, "create 64/0" :: Nil), (first, second, Ref.get(log)))
    }

    /// Render3d.idleTargetFrames() を超えて使わなかった描き先だけを捨てさせる。
    @Test
    def testSweepDropsOnlyIdleTargets(): Unit \ {Assert, IO} = unsafe { Read[Global], Write[Global] } as IO {
        let log = Ref.fresh(Global, Nil);
        let table = ShadowMaps.fresh();
        let idle = Render3d.idleTargetFrames();
        discard ShadowMaps.ensure(table, recordingAllocator(log), 1i64, ShadowMaps.keyOf(64, 0));
        discard ShadowMaps.ensure(table, recordingAllocator(log), 1i64 + idle, ShadowMaps.keyOf(64, 1));
        let dropped = ShadowMaps.sweep(table, recordingAllocator(log), 2i64 + idle);
        Assert.assertEq(expected = (1, "destroy 64/0" :: "create 64/1" :: "create 64/0" :: Nil, Map#{ ShadowMaps.keyOf(64, 1) => 1i64 + idle }),
                        (dropped, Ref.get(log), ShadowMaps.createdOf(table)))
    }

    /// 捨てた鍵をもう一度使うと作り直させる。
    @Test
    def testSweptKeyIsCreatedAgain(): Unit \ {Assert, IO} = unsafe { Read[Global], Write[Global] } as IO {
        let log = Ref.fresh(Global, Nil);
        let table = ShadowMaps.fresh();
        discard ShadowMaps.ensure(table, recordingAllocator(log), 1i64, ShadowMaps.keyOf(64, 0));
        discard ShadowMaps.sweep(table, recordingAllocator(log), 2i64 + Render3d.idleTargetFrames());
        Assert.assertTrue(ShadowMaps.ensure(table, recordingAllocator(log), 3i64 + Render3d.idleTargetFrames(), ShadowMaps.keyOf(64, 0)))
    }

    // ── 点光源の layer の塊の置き方 ──

    def lampAt(x: Float64): Scene3d.PointLight = { position = Vec3.v3(x, 1.0, 0.0), color = { r = 1.0, g = 1.0, b = 1.0 }, intensity = 1.0, range = 10.0 }

    /// 影を落とす灯り 2 本（x = −1 と 1）の atlas（slot 0・1）。
    def twoLampAtlas(): Scene3d.PointShadows.Atlas =
        let scene = { pointShadows = Some({ maxShadowedLights = 2, mapSize = 32 | Scene3d.pointShadowMap() }), pointLights = lampAt(-1.0) :: lampAt(1.0) :: Nil | Render3d.FakeGl.sceneOf(Scene3d.meshInstance(Render3d.FakeGl.plainTriangle(), Mat4.identity()) :: Nil) };
        match Scene3d.PointShadows.atlasOf(Scene3d.Backend.pickLights(scene)) {
            case Some(a) => a
            case None    => bug!("atlas が無い")
        }

    def blocksOf(a: Scene3d.PointShadows.Atlas): List[(Float64, Int32)] = a#lights |> List.map(l -> (l#position#x, l#slot))

    /// 灯りの並びが入れ替わっても、同じ灯りは同じ塊に置く。
    @Test
    def testSwappedLightsKeepTheirBlocks(): Unit \ {Assert, IO} =
        let atlas = twoLampAtlas();
        let swapped = { lights = atlas#lights |> List.reverse |> List.mapWithIndex((i, l) -> { slot = i | l }) | atlas };
        let table = ShadowMaps.fresh();
        let key = ShadowMaps.atlasKeyOf(atlas#tileSize, ShadowMaps.layerCountOfAtlas(atlas), 0);
        let before = blocksOf(ShadowMaps.placeLights(table, 1i64, key, atlas)) |> Sort.sortStable;
        let after = blocksOf(ShadowMaps.placeLights(table, 2i64, key, swapped)) |> Sort.sortStable;
        Assert.assertEq(expected = before, after)

    /// 新しい灯りは、今のコマで置いた灯りの塊を奪わない。
    @Test
    def testNewLightDoesNotTakeTheBlockOfAPlacedLight(): Unit \ {Assert, IO} =
        let atlas = twoLampAtlas();
        let table = ShadowMaps.fresh();
        let key = ShadowMaps.atlasKeyOf(atlas#tileSize, ShadowMaps.layerCountOfAtlas(atlas), 0);
        let placed = blocksOf(ShadowMaps.placeLights(table, 1i64, key, atlas)) |> List.map(snd);
        Assert.assertEq(expected = 2, List.length(List.distinct(placed)))

    /// 塊が全部埋まっている時に新しい灯りが来ても、今のコマの灯りの塊は奪わない（来た灯りの数が上限の時は、前の灯りの塊を使い回す）。
    @Test
    def testFullBlocksAreReusedByNewLights(): Unit \ {Assert, IO} =
        let atlas = twoLampAtlas();
        let capacity = ShadowMaps.layerCountOfAtlas(atlas) / ShadowMaps.facesPerLight();
        let table = ShadowMaps.fresh();
        let key = ShadowMaps.atlasKeyOf(atlas#tileSize, ShadowMaps.layerCountOfAtlas(atlas), 0);
        discard ShadowMaps.placeLights(table, 1i64, key, atlas);
        let moved = { lights = atlas#lights |> List.map(l -> { position = { x = l#position#x + 5.0 | l#position } | l }) | atlas };
        let blocks = blocksOf(ShadowMaps.placeLights(table, 2i64, key, moved)) |> List.map(snd);
        Assert.assertEq(expected = (2, true), (List.length(List.distinct(blocks)), List.forAll(b -> b >= 0 and b < capacity, blocks)))

    /// 離れて戻った灯りは、その間に塊を取られていなければ同じ塊へ戻る。
    @Test
    def testReturningLightKeepsItsBlockWhenFree(): Unit \ {Assert, IO} =
        let atlas = twoLampAtlas();
        let table = ShadowMaps.fresh();
        let key = ShadowMaps.atlasKeyOf(atlas#tileSize, ShadowMaps.layerCountOfAtlas(atlas), 0);
        let first = blocksOf(ShadowMaps.placeLights(table, 1i64, key, atlas)) |> Sort.sortStable;
        let alone = { lights = List.take(1, atlas#lights) | atlas };
        discard ShadowMaps.placeLights(table, 2i64, key, alone);
        let back = blocksOf(ShadowMaps.placeLights(table, 3i64, key, atlas)) |> Sort.sortStable;
        Assert.assertEq(expected = first, back)

    // ── ずらす控え（shiftStepOf・shiftRectsOf） ──

    /// 描いていない控えは描き直し・平行移動が同じなら写すだけ。
    @Test
    def testShiftStepRedrawsFreshAndReusesSame(): Unit \ Assert =
        Assert.assertEq(expected = (ShadowMaps.ShiftStep.Redraw, ShadowMaps.ShiftStep.Reuse),
                        (ShadowMaps.shiftStepOf(4096, None, (0.25f32, -0.5f32)), ShadowMaps.shiftStepOf(4096, Some((0.25f32, -0.5f32)), (0.25f32, -0.5f32))))

    /// clip の x が 3/2048 増えると 3 画素右へ、y が 2/2048 増えると 2 画素上へ（texture の行の番号は 2 減る）ずらす（一辺 4096 の 1 画素は clip の 2/4096）。
    @Test
    def testShiftStepCountsWholeTexels(): Unit \ Assert =
        let step = 1.0f32 / 2048.0f32;
        Assert.assertEq(expected = ShadowMaps.ShiftStep.Shift(3, -2),
                        ShadowMaps.shiftStepOf(4096, Some((-0.5f32, 0.25f32)), (-0.5f32 + 3.0f32 * step, 0.25f32 + 2.0f32 * step)))

    /// 半画素の動き・一辺以上の動きは描き直す。
    @Test
    def testShiftStepRedrawsHalfTexelsAndFarJumps(): Unit \ Assert =
        Assert.assertEq(expected = (ShadowMaps.ShiftStep.Redraw, ShadowMaps.ShiftStep.Redraw),
                        (ShadowMaps.shiftStepOf(4096, Some((0.0f32, 0.0f32)), (0.5f32 / 2048.0f32, 0.0f32)),
                         ShadowMaps.shiftStepOf(8, Some((0.0f32, 0.0f32)), (0.0f32, 2.0f32))))

    /// 光の空間の原点から遠い所（平行移動の |値| が 8〜64）を 1 コマ 3・2 画素ずつ 120 コマ歩いても、f32 の丸めでずらしが外れない。
    @Test
    def testShiftStepSurvivesF32RoundingFarFromOrigin(): Unit \ Assert =
        let texel = 1.0 / 2048.0;
        let at = (bx: Float64, by: Float64, k: Int32) ->
            (RenderUtil.f32(bx + 3.0 * Int32.toFloat64(k) * texel), RenderUtil.f32(by + 2.0 * Int32.toFloat64(k) * texel));
        let missed = ((8.3141592653589, -9.718281828) :: (23.70710678118, 31.41421356) :: (-41.2734567891, 47.0123456789) :: (63.9123456789, -63.7777777777) :: Nil)
            |> List.flatMap(match (bx, by) -> List.range(0, 120) |> List.filter(k ->
                ShadowMaps.shiftStepOf(4096, Some(at(bx, by, k)), at(bx, by, k + 1)) != ShadowMaps.ShiftStep.Shift(3, -2)));
        Assert.assertEq(expected = Nil, missed)

    /// 控えの z からの差が上限までなら一手はそのまま、超えたら（どちら向きでも）ずらす・写すも描き直しに替える。
    @Test
    def testDriftLimitRedrawsPastMaxShiftDrift(): Unit \ Assert =
        Assert.assertEq(expected = (ShadowMaps.ShiftStep.Shift(1, 0), ShadowMaps.ShiftStep.Reuse, ShadowMaps.ShiftStep.Redraw, ShadowMaps.ShiftStep.Redraw),
                        (ShadowMaps.withDriftLimitOf(ShadowMaps.ShiftStep.Shift(1, 0), 0.5f32, 0.55f32),
                         ShadowMaps.withDriftLimitOf(ShadowMaps.ShiftStep.Reuse, 0.5f32, 0.45f32),
                         ShadowMaps.withDriftLimitOf(ShadowMaps.ShiftStep.Shift(1, 0), 0.5f32, 0.57f32),
                         ShadowMaps.withDriftLimitOf(ShadowMaps.ShiftStep.Reuse, 0.5f32, 0.43f32)))

    /// 矩形を比べられる組（x, y, 幅, 高さ）にする。
    def rectOf(r: ShadowMaps.TexelRect): (Int32, Int32, Int32, Int32) = (r#x, r#y, r#width, r#height)

    /// 右へ 3・上へ 2 ずれると、左の縦の帯と下の横の帯（縦の帯と重ならない幅）が出てくる。
    @Test
    def testExposedRectsAreAnLShape(): Unit \ Assert =
        Assert.assertEq(expected = (0, 0, 3, 8) :: (3, 6, 5, 2) :: Nil, ShadowMaps.exposedRectsOf(8, 3, -2) |> List.map(rectOf))

    /// 縦だけずれると、出てくるのは横の帯 1 本（幅 0 の縦の帯は入れない）。
    @Test
    def testExposedRectsDropEmptyStrip(): Unit \ Assert =
        Assert.assertEq(expected = (0, 0, 8, 2) :: Nil, ShadowMaps.exposedRectsOf(8, 0, 2) |> List.map(rectOf))

    /// ずれは中身の動きの逆へ動き、0 以上一辺未満に回り込む。
    @Test
    def testShiftedOffsetWraps(): Unit \ Assert =
        Assert.assertEq(expected = ((5, 2), (1, 7)), (ShadowMaps.shiftedOffsetOf(8, (0, 0), 3, -2), ShadowMaps.shiftedOffsetOf(8, (4, 5), 3, -2)))

    /// 控えの右の端を越える帯は、端までの所（kx = 0）と左の端から続く所（kx = 1）に分かれる。
    @Test
    def testWrapRectsSplitAtTheEdge(): Unit \ Assert =
        Assert.assertEq(expected = ((6, 3, 2, 4), 0, 0) :: ((0, 3, 1, 4), 1, 0) :: Nil,
                        ShadowMaps.wrapRectsOf(8, { x = 0, y = 0, width = 3, height = 4 }, 6, 3) |> List.map(match (r, kx, ky) -> (rectOf(r), kx, ky)))

    /// 真下から deg 度傾けた光の進む向き（長さ 1）。
    def sunAt(deg: Float64): (Float64, Float64, Float64) =
        let r = deg * Num.pi() / 180.0;
        (Num.sin(r), 0.0 - Num.cos(r), 0.0)

    def vecOf(t: (Float64, Float64, Float64)): Vec3.Vec3 = match t { case (x, y, z) => Vec3.v3(x, y, z) }

    def tupleOf(v: Vec3.Vec3): (Float64, Float64, Float64) = (v#x, v#y, v#z)

    /// held（新しい順の度の並び）と今の向き deg から、使う向きと使った向きの並びを度の組で返す。
    def holdOf(held: List[Float64], deg: Float64): ((Float64, Float64, Float64), List[(Float64, Float64, Float64)]) =
        let (used, next) = Render3d.ScenePlan.heldSunDirection(held |> List.map(d -> vecOf(sunAt(d))), vecOf(sunAt(deg)));
        (tupleOf(used), next |> List.map(tupleOf))

    /// 前に使った向きが無い時は、今の向きをそのまま使う（止まった太陽と 1 枚だけ描く場面が今と同じ画になる）。
    @Test
    def testHeldSunStartsAtTheAskedDirection(): Unit \ Assert =
        Assert.assertEq(expected = (sunAt(10.0), sunAt(10.0) :: Nil), holdOf(Nil, 10.0))

    /// 前の向きから 0.25° 未満の動きは前の向きのまま。
    @Test
    def testHeldSunStaysWithinTheStep(): Unit \ Assert =
        Assert.assertEq(expected = sunAt(10.0), fst(holdOf(10.0 :: Nil, 10.2)))

    /// 前の向きから 0.25° 以上ずれたら今の向きに替わり、先頭に置く。
    @Test
    def testHeldSunMovesPastTheStep(): Unit \ Assert =
        Assert.assertEq(expected = (sunAt(10.3), sunAt(10.3) :: sunAt(10.0) :: Nil), holdOf(10.0 :: Nil, 10.3))

    /// 向きの違う場面を交互に見ても、それぞれの前の向きを持ち続ける。
    @Test
    def testHeldSunKeepsEachSceneDirection(): Unit \ Assert =
        Assert.assertEq(expected = sunAt(10.0), fst(holdOf(40.0 :: 10.0 :: Nil, 10.1)))
}
