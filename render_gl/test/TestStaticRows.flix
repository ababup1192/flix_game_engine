// 動かない物の集まりの持ち越し（Render3d.StaticRows）: いつ前のコマの行を使い、いつ作り直すか・持ち越す物と毎コマの物の分け方・持ち越す行の値。
mod Render3d.TestStaticRows {
    use Render3d.FakeGl.{camera, cmdOf, freshRecorded, freshState, paint, plainTriangle, poseAt, recordingGl, sceneOf, skinnedAt, stderrOf, timesCalled}
    use Render3d.SceneList.{countAt, flagSameBinding, hasFlag, rowCountOf, valuesAt}
    use Render3d.ScenePlan.{freshPlanner}
    use Render3d.StaticRows.{BuildSteps, CarriedRows, build, buildingCountOf, carriedKeyOf, ensure, freshCache, isCarriedItem, perFrameOf, setTime, setTint, sizeOf, startBuild, stepBuild, sweep}

    import fge.gl.GlContext
    import java.lang.System

    def noRegistered(_name: String): Option[Scene3dRenderer.RegisteredTexture] \ IO = checked_ecast(None)

    def freshTables(): Render3d.SceneList.Tables \ IO =
        { meshes = Render3d.MeshTable.fresh(), textures = Render3d.TextureTable3d.fresh(), layouts = Render3d.MaterialValues.freshLayouts(), gen = 1i64,
          gpuMip = false, textureOf = noRegistered, flipsTargetV = false }

    def materialOf(red: Float64): Scene3d.Material3d =
        Scene3d.material({ name = "m${red}", cycleRate = 0.0, bindings = Nil,
                           out = ShaderDoc.Out.Fill({ shade = ShaderDoc.Shade.Solid({ r = red, g = 0.5, b = 0.5 }), alpha = ShaderDoc.Field.Const(1.0) }) })

    /// 幅 side の三角形に材質（赤の量 0.1）を付けた物。tint は side ごとに違うので、形の違う物どうしでも 1 つの形につながない。
    def boxAt(side: Float64): Scene3d.Instance3d =
        plainBoxAt(side) |> Scene3d.withTint(Color.rgb(1.0, 1.0 / side, 1.0))

    /// boxAt の tint 白の物（形の違う物どうしは 1 つの形につなぐ）。
    def plainBoxAt(side: Float64): Scene3d.Instance3d =
        let mesh = Mesh3d.fromPolygons({ points = Vec3.v3(0.0, 0.0, 0.0) :: Vec3.v3(side, 0.0, 0.0) :: Vec3.v3(0.0, side, 0.0) :: Nil,
                                         color = { r = 1.0, g = 1.0, b = 1.0 } } :: Nil);
        Scene3d.meshInstance(mesh, Mat4.translate(Vec3.v3(side, 0.0, 0.0))) |> Scene3d.withMaterial(materialOf(0.1))

    def glass(): Scene3d.Instance3d =
        Scene3d.meshInstance(plainTriangle(), Mat4.identity()) |> Scene3d.withMaterial(materialOf(0.2) |> Scene3d.withAlphaBlend(true))

    def placed(cache: Render3d.ScenePlan.StaticPlacement.Cache, frame: Int64, ready: Bool, items: List[Scene3d.Instance3d]): Scene3d.Scene3dCmd \ IO =
        let cmd = { at = Vec2.zero(), clip = None, scene = sceneOf(items) };
        Render3d.ScenePlan.StaticPlacement.prepare(cache,frame,(_,_) -> checked_ecast(if (ready) Some(Vector.empty()) else None),cmd)#scene

    def copies(n: Int32, item: Scene3d.Instance3d): List[Scene3d.Instance3d] =
        Vector.range(0,n) |> Vector.map(_ -> item) |> Vector.toList

    @Test
    def testAutoPreparationSharesTimeAndFinishes(): Unit \ {Assert, IO} = unsafe { Read[Global], Write[Global] } as IO {
        let planner = freshPlanner(Render3d.DrawMode.Instanced);
        let now = virtualClock();
        let steps = slowSteps(Ref.fresh(Global, 0), _ -> (), now);
        let cache = clockedCache(now);
        let g = boxes("fge.auto.1.0");
        let ahead = (frame, group) -> Option.nonEmpty(Render3d.StaticRows.prepareAhead(planner, cache, frame, group, "", false, sceneOf(Nil), steps));
        discard ahead(1i64, g);
        discard ahead(1i64, boxes("fge.auto.1.1"));
        Assert.assertEq(expected = (4000000i64, 1), (Ref.get(now), buildingCountOf(cache)));
        List.forEach(i -> discard ahead(Int32.toInt64(i), g), List.range(2, 32));
        Assert.assertTrue(ahead(32i64, g))
    }

    @Test
    def testPlacementWaitsForSeparateFramesAndReadyRows(): Unit \ {Assert, IO} =
        let cache = Render3d.ScenePlan.StaticPlacement.fresh();
        let items = copies(80,boxAt(1.0));
        let frames = (1i64,true) :: (1i64,true) :: (2i64,true) :: (3i64,false) :: (4i64,true) :: Nil;
        let counts = frames |> List.map(match (frame,ready) -> List.length(placed(cache,frame,ready,items)#instances));
        Assert.assertEq(expected = 80 :: 80 :: 80 :: 80 :: 0 :: Nil, counts)

    @Test
    def testPlacementDropsStaleRowsOnMoveOrDeletion(): Unit \ {Assert, IO} =
        let cache = Render3d.ScenePlan.StaticPlacement.fresh();
        let item = boxAt(1.0);
        let items = copies(80,item);
        discard placed(cache,1i64,true,items);
        discard placed(cache,2i64,true,items);
        let stable = placed(cache,3i64,true,copies(80,item));
        let moved = placed(cache,4i64,true,List.append(copies(40,item),boxAt(2.0) :: copies(39,item)));
        let shortened = placed(cache,5i64,true,copies(79,item));
        Assert.assertEq(expected = (1,0,80,0,79), (List.length(stable#groups),List.length(moved#groups),List.length(moved#instances),
            List.length(shortened#groups),List.length(shortened#instances)))

    @Test
    def testPlacementKeepsTransparentAndDitheredOrder(): Unit \ {Assert, IO} =
        let cache = Render3d.ScenePlan.StaticPlacement.fresh();
        let items = (glass() |> Scene3d.withName("a")) :: List.append(copies(64,boxAt(1.0)),
            (boxAt(1.0) |> Scene3d.withDitherOpacity(0.5) |> Scene3d.withName("b")) :: (glass() |> Scene3d.withName("c")) :: Nil);
        discard placed(cache,1i64,true,items);
        discard placed(cache,2i64,true,items);
        let scene = placed(cache,3i64,true,items);
        Assert.assertEq(expected = "a" :: "b" :: "c" :: Nil, List.map(i -> Scene3d.instanceFieldsOf(i)#name,scene#instances))

    @Test
    def testPlacementReusesBackgroundAcrossActorCountChanges(): Unit \ {Assert, IO} =
        let cache = Render3d.ScenePlan.StaticPlacement.fresh();
        let street = copies(80, boxAt(1.0));
        let a = glass() |> Scene3d.withName("a");
        let b = glass() |> Scene3d.withName("b");
        discard placed(cache, 1i64, true, a :: street);
        discard placed(cache, 2i64, true, a :: street);
        discard placed(cache, 3i64, true, a :: street);
        let more = placed(cache, 4i64, true, a :: b :: street);
        let fewer = placed(cache, 5i64, true, street);
        let names = more#instances |> List.map(i -> Scene3d.instanceFieldsOf(i)#name);
        Assert.assertEq(expected = ("a" :: "b" :: Nil, 1, 0, 1),
                        (names, List.length(more#groups), List.length(fewer#instances), List.length(fewer#groups)))

    @Test
    def testPlacementTracksConsecutiveShiftsAtLimit(): Unit \ {Assert, IO} =
        let cache = Render3d.ScenePlan.StaticPlacement.fresh();
        let street = copies(64, boxAt(1.0));
        let actors = n -> List.append(copies(n, glass()), street);
        discard placed(cache, 1i64, true, street);
        discard placed(cache, 2i64, true, street);
        discard placed(cache, 3i64, true, street);
        let frames = (4i64, 8) :: (5i64, 16) :: (6i64, 8) :: (7i64, 0) :: (8i64, 9) :: Nil;
        let counts = frames |> List.map(match (gen, n) -> List.length(placed(cache, gen, true, actors(n))#instances));
        Assert.assertEq(expected = 8 :: 16 :: 8 :: 0 :: 73 :: Nil, counts)

    @Test
    def testShiftedBackgroundWithEditedMiddleStaysDynamic(): Unit \ {Assert, IO} =
        let cache = Render3d.ScenePlan.StaticPlacement.fresh();
        let item = boxAt(1.0);
        let street = copies(80, item);
        discard placed(cache, 1i64, true, street);
        discard placed(cache, 2i64, true, street);
        discard placed(cache, 3i64, true, street);
        let edited = glass() :: List.append(copies(40, item), boxAt(2.0) :: List.drop(41, street));
        let scene = placed(cache, 4i64, true, edited);
        Assert.assertEq(expected = (81, 0), (List.length(scene#instances), List.length(scene#groups)))

    @Test
    def testExplicitGroupUsesTheEntireBoundsOrStaysVisible(): Unit \ Assert =
        let far = Scene3d.meshInstance(plainTriangle(), Mat4.translate(Vec3.v3(1000.0,0.0,0.0)));
        let inView = Render3d.ScenePlan.StaticPlacement.inView(Scene3d.frustumOf(sceneOf(Nil)));
        let seen = xs -> inView(Render3d.ScenePlan.StaticPlacement.groupBounds(xs));
        Assert.assertTrue(not seen(far :: Nil) and seen(far :: boxAt(1.0) :: Nil) and seen(Nil) and
            Option.isEmpty(Render3d.ScenePlan.StaticPlacement.groupBounds(far :: glass() :: Nil)))

    @Test
    def testPlacementCullsOnlyColorCells(): Unit \ {Assert, IO} =
        let cache = Render3d.ScenePlan.StaticPlacement.fresh();
        let far = Scene3d.meshInstance(plainTriangle(), Mat4.translate(Vec3.v3(1000.0,0.0,0.0)));
        let items = List.append(copies(128,boxAt(1.0)),copies(128,far));
        discard placed(cache,1i64,true,items);
        discard placed(cache,2i64,true,items);
        let scene = placed(cache,3i64,true,items);
        let visible = Render3d.ScenePlan.StaticPlacement.visible(cache,scene,1 :: 2 :: Nil);
        Assert.assertEq(expected = (2,1 :: Nil), (List.length(scene#groups),visible))

    def town(): Scene3d.StaticGroup =
        Scene3d.staticGroup("town", ("a", boxAt(1.0)) :: ("b", boxAt(2.0)) :: ("c", boxAt(3.0)) :: Nil)

    /// GPU を呼ばない作る仕事: 置くたびに builds へ 1 足し、その数を置いた物にする。手放した物は retire へ。
    def countingSteps(builds: Ref[Int32, Global], retire: Int32 -> Unit \ IO): BuildSteps[Int32] \ IO =
        { tables = freshTables(), resolve = requests -> Vector.map(_ -> 0, requests),
          prepareMesh = _ -> (), prepareMaterial = _ -> (),
          place = _ -> unsafe { Read[Global], Write[Global] } as IO { Ref.put(Ref.get(builds) + 1, builds); Ref.get(builds) }, uploadCount = _ -> 0, uploadAt = (_, _) -> (), retire = retire }

    /// 試しの仮想の時計（ナノ秒）。経った時間は advanceMs だけが進める。
    // WhyNot: 作るのが遅い所を Thread.sleep で作らない — 眠りは実時間を使うだけで、予算の判定は時計の差しか見ない。
    def virtualClock(): Ref[Int64, Global] \ IO = unsafe { Read[Global], Write[Global] } as IO {
        Ref.fresh(Global, 0i64)
    }

    def advanceMs(now: Ref[Int64, Global], ms: Int64): Unit \ IO = unsafe { Read[Global], Write[Global] } as IO {
        Ref.put(Ref.get(now) + ms * 1000000i64, now)
    }

    /// 仮想の時計 now で時刻を読む控え。
    def clockedCache(now: Ref[Int64, Global]): Render3d.StaticRows.Cache[Int32] \ IO = { clock = () -> unsafe { Read[Global], Write[Global] } as IO { Ref.get(now) } | freshCache() }

    /// 形 1 つごとに仮想の時計を 4 ms 進める作る仕事（作るのが遅い機械）。
    def slowSteps(builds: Ref[Int32, Global], retire: Int32 -> Unit \ IO, now: Ref[Int64, Global]): BuildSteps[Int32] \ IO =
        { prepareMesh = _ -> advanceMs(now, 4i64) | countingSteps(builds, retire) }

    /// 時計の止まった控え（経った時間がいつも 0 なので、1 回の呼び出しで作り終える）。
    // WhyNot: 作り終える前提の試しに本当の時計を使わない — 機械が混むと 1 コマの予算で作り終わらず、作った数や手放した物がずれる。
    def frozenCache(): Render3d.StaticRows.Cache[Int32] \ IO = { clock = () -> 0i64 | freshCache() }

    /// 集まり g の持ち越した物（色の場面・GPU を呼ばない仕事）。
    def ensureWith(planner: Render3d.ScenePlan.Planner, cache: Render3d.StaticRows.Cache[Int32], gen: Int64, g: Scene3d.StaticGroup,
                   steps: BuildSteps[Int32]): Int32 \ IO =
        ensure(planner, cache, gen, g, "", false, sceneOf(Nil), steps)

    /// 集まり g を世代 gens の順に lookup し、作った回数を返す。
    def buildsOver(gens: List[(Int64, Scene3d.StaticGroup)]): Int32 \ IO = unsafe { Read[Global], Write[Global] } as IO {
        let cache = frozenCache();
        let builds = Ref.fresh(Global, 0);
        let planner = freshPlanner(Render3d.DrawMode.Instanced);
        let steps = countingSteps(builds, _ -> ());
        gens |> List.forEach(match (gen, g) -> discard ensureWith(planner, cache, gen, g, steps));
        Ref.get(builds)
    }

    // ── 前のコマの行を使うか ──

    /// 同じ集まりの値を毎コマ渡すと、作るのは最初の 1 回だけ。
    @Test
    def testSameGroupValueBuildsOnce(): Unit \ {Assert, IO} =
        let g = town();
        Assert.assertEq(expected = 1, buildsOver((1i64, g) :: (2i64, g) :: (3i64, g) :: Nil))

    /// 同じ中身でも staticGroup を作り直した値は、別の集まりとして作り直す（中身は比べない）。
    @Test
    def testRemadeGroupValueRebuilds(): Unit \ {Assert, IO} =
        Assert.assertEq(expected = 2, buildsOver((1i64, town()) :: (2i64, town()) :: Nil))

    /// 外す鍵が変わったコマは作り直し、同じ鍵のままのコマは作り直さない。
    @Test
    def testRemovedKeysChangeRebuilds(): Unit \ {Assert, IO} =
        let g = town();
        let without = (keys: Set[String]) -> Scene3d.withoutItems(keys, g);
        Assert.assertEq(expected = 2, buildsOver((1i64, g) :: (2i64, without(Set#{"b"})) :: (3i64, without(Set#{"b"})) :: Nil))

    /// tint が変わっても作り直さない（色の列だけを書き直す）。
    @Test
    def testTintChangeDoesNotRebuild(): Unit \ {Assert, IO} =
        let g = town();
        let tinted = Scene3d.withGroupTint(Color.rgb(1.0, 0.5, 0.5), g);
        Assert.assertEq(expected = 1, buildsOver((1i64, g) :: (2i64, tinted) :: (3i64, tinted) :: Nil))

    /// 同じ名前で外す組の違う集まりを 1 コマに 2 つ描くと、両方を控え（今のコマで使った物は手放さない）、次のコマからは作り直さない。
    @Test
    def testSameNameTwoGroupsInOneFrameAreBothKept(): Unit \ {Assert, IO} = unsafe { Read[Global], Write[Global] } as IO {
        let g = town();
        let tinted = Scene3d.withoutItems(Set#{"b"}, g);
        let retired = Ref.fresh(Global, 0);
        let cache = frozenCache();
        let planner = freshPlanner(Render3d.DrawMode.Instanced);
        let builds = Ref.fresh(Global, 0);
        let steps = countingSteps(builds, _ -> unsafe { Read[Global], Write[Global] } as IO { Ref.put(Ref.get(retired) + 1, retired) });
        List.range(1, 4) |> List.forEach(gen -> (g :: tinted :: Nil) |> List.forEach(x -> discard ensureWith(planner, cache, Int32.toInt64(gen), x, steps)));
        Assert.assertEq(expected = (2, 0, 2), (Ref.get(builds), Ref.get(retired), sizeOf(cache)))
    }

    /// 作り直す時は、前の物を destroy に渡す。
    @Test
    def testRebuildDestroysOldPayload(): Unit \ {Assert, IO} = unsafe { Read[Global], Write[Global] } as IO {
        let cache = frozenCache();
        let planner = freshPlanner(Render3d.DrawMode.Instanced);
        let destroyed = Ref.fresh(Global, Nil);
        let steps = countingSteps(Ref.fresh(Global, 0), p -> unsafe { Read[Global], Write[Global] } as IO { Ref.put(p :: Ref.get(destroyed), destroyed) });
        discard ensureWith(planner, cache, 1i64, town(), steps);
        discard ensureWith(planner, cache, 2i64, town(), steps);
        Assert.assertEq(expected = 1 :: Nil, Ref.get(destroyed))
    }

    /// しばらく描かなかった集まりは sweep が destroy して外し、描いた集まりは残す。
    @Test
    def testSweepDropsIdleGroups(): Unit \ {Assert, IO} = unsafe { Read[Global], Write[Global] } as IO {
        let cache = frozenCache();
        let planner = freshPlanner(Render3d.DrawMode.Instanced);
        let destroyed = Ref.fresh(Global, Nil);
        let destroy = (p: Int32) -> unsafe { Read[Global], Write[Global] } as IO { Ref.put(p :: Ref.get(destroyed), destroyed) };
        let steps = countingSteps(Ref.fresh(Global, 0), destroy);
        let kept = town();
        discard ensureWith(planner, cache, 1i64, Scene3d.staticGroup("gone", ("x", boxAt(1.0)) :: Nil), steps);
        discard ensureWith(planner, cache, 1i64, kept, steps);
        discard ensureWith(planner, cache, 10i64, kept, steps);
        sweep(cache, 10i64, 5i64, destroy);
        Assert.assertEq(expected = (1 :: Nil, 1), (Ref.get(destroyed), sizeOf(cache)))
    }

    /// 同じ名前の集まりを上限のコマ数続けて作り直すと、その名前の知らせの鍵が控えられる（鍵があれば 2 回目は出ない）。
    // WhyNot: 標準エラーの字を数えない — 同じ JVM で並んで走る試しも System.err を差し替えるので、知らせが別の試しの入れ物へ入って揺れる。
    @Test
    def testRebuildStreakWarnsOnce(): Unit \ {Assert, IO} = unsafe { Read[Global], Write[Global] } as IO {
        let cache = frozenCache();
        let planner = freshPlanner(Render3d.DrawMode.Instanced);
        let steps = countingSteps(Ref.fresh(Global, 0), _ -> ());
        discard stderrOf(() -> List.range(1, 70) |> List.forEach(gen -> discard ensureWith(planner, cache, Int32.toInt64(gen), town(), steps)));
        Assert.assertTrue(Set.memberOf("@staticGroup:town", Ref.get(planner#sceneWarnedRef)))
    }

    /// 作り直しが続かなければ知らせない。
    @Test
    def testSteadyGroupDoesNotWarn(): Unit \ {Assert, IO} = unsafe { Read[Global], Write[Global] } as IO {
        let cache = frozenCache();
        let planner = freshPlanner(Render3d.DrawMode.Instanced);
        let g = town();
        let steps = countingSteps(Ref.fresh(Global, 0), _ -> ());
        List.range(1, 40) |> List.forEach(gen -> discard ensureWith(planner, cache, Int32.toInt64(gen), g, steps));
        Assert.assertFalse(Set.memberOf("@staticGroup:town", Ref.get(planner#sceneWarnedRef)))
    }

    /// 外す物が 5 コマに 1 回替わる（170 コマで 34 回の作り直し・続いたコマは無い）と、items の値は同じままの作り直しとして知らせる。
    @Test
    def testScatteredRebuildsWarn(): Unit \ {Assert, IO} = unsafe { Read[Global], Write[Global] } as IO {
        let cache = frozenCache();
        let planner = freshPlanner(Render3d.DrawMode.Instanced);
        let steps = countingSteps(Ref.fresh(Global, 0), _ -> ());
        let g = town();
        let hidden = Scene3d.withoutItems(Set#{"b"}, g);
        let groupAt = (gen: Int32) -> if (Int32.remainder(gen / 5, 2) == 0) g else hidden;
        discard stderrOf(() -> List.range(1, 171) |> List.forEach(gen -> discard ensureWith(planner, cache, Int32.toInt64(gen), groupAt(gen), steps)));
        Assert.assertTrue(Set.memberOf("@static-group-rebuild-hint", Ref.get(planner#sceneWarnedRef)))
    }

    /// withGroupTint に毎コマ違う色を渡しても、作り直さず、どちらの知らせも出さず、作り直しの数（remadeGroups）も 0。
    @Test
    def testTintEveryFrameNeitherRebuildsNorWarns(): Unit \ {Assert, IO} = unsafe { Read[Global], Write[Global] } as IO {
        let cache = frozenCache();
        let planner = freshPlanner(Render3d.DrawMode.Instanced);
        let builds = Ref.fresh(Global, 0);
        let steps = countingSteps(builds, _ -> ());
        let g = town();
        let tintedAt = (gen: Int32) -> Scene3d.withGroupTint(Color.rgb(1.0, Int32.toFloat64(gen) / 100.0, 0.5), g);
        discard stderrOf(() -> List.range(1, 40) |> List.forEach(gen -> discard ensureWith(planner, cache, Int32.toInt64(gen), tintedAt(gen), steps)));
        let warned = Ref.get(planner#sceneWarnedRef);
        let remade = Render3d.ScenePlan.withRemadeCounts(planner, FrameDiagnostics.emptyScene3dCounts())#remadeGroups;
        Assert.assertEq(expected = (1, false, false, 0), (Ref.get(builds), Set.memberOf("@static-group-rebuild-hint", warned), Set.memberOf("@staticGroup:town", warned), remade))
    }

    /// 外す組だけを毎コマ替えると、items の値は同じままの作り直しとして知らせ、items の値を作り直した時の知らせは出さない。
    @Test
    def testRemovedEveryFrameWarnsSameItemsRebuild(): Unit \ {Assert, IO} = unsafe { Read[Global], Write[Global] } as IO {
        let cache = frozenCache();
        let planner = freshPlanner(Render3d.DrawMode.Instanced);
        let steps = countingSteps(Ref.fresh(Global, 0), _ -> ());
        let g = town();
        let hiddenAt = (gen: Int32) -> Scene3d.withoutItems(Set#{Int32.toString(gen)}, g);
        discard stderrOf(() -> List.range(1, 40) |> List.forEach(gen -> discard ensureWith(planner, cache, Int32.toInt64(gen), hiddenAt(gen), steps)));
        let warned = Ref.get(planner#sceneWarnedRef);
        Assert.assertEq(expected = (true, false), (Set.memberOf("@static-group-rebuild-hint", warned), Set.memberOf("@staticGroup:town", warned)))
    }

    /// items の値は同じまま作り直した数が、診断の数（remadeGroups）に入り、引き取ると 0 に戻る。
    @Test
    def testSameItemsRebuildsAreCounted(): Unit \ {Assert, IO} = unsafe { Read[Global], Write[Global] } as IO {
        let cache = frozenCache();
        let planner = freshPlanner(Render3d.DrawMode.Instanced);
        let steps = countingSteps(Ref.fresh(Global, 0), _ -> ());
        let g = town();
        let hiddenAt = (gen: Int32) -> Scene3d.withoutItems(Set#{Int32.toString(gen)}, g);
        List.range(1, 5) |> List.forEach(gen -> discard ensureWith(planner, cache, Int32.toInt64(gen), hiddenAt(gen), steps));
        let first = Render3d.ScenePlan.withRemadeCounts(planner, FrameDiagnostics.emptyScene3dCounts())#remadeGroups;
        let second = Render3d.ScenePlan.withRemadeCounts(planner, FrameDiagnostics.emptyScene3dCounts())#remadeGroups;
        Assert.assertEq(expected = (3, 0), (first, second))
    }

    /// 区画を時々載せ替える程度（300 コマに 6 回）の作り直しは知らせない。
    @Test
    def testOccasionalSwapsDoNotWarn(): Unit \ {Assert, IO} = unsafe { Read[Global], Write[Global] } as IO {
        let cache = frozenCache();
        let planner = freshPlanner(Render3d.DrawMode.Instanced);
        let steps = countingSteps(Ref.fresh(Global, 0), _ -> ());
        let g = town();
        let hidden = Scene3d.withoutItems(Set#{"b"}, g);
        let groupAt = (gen: Int32) -> if (Int32.remainder(gen / 50, 2) == 0) g else hidden;
        List.range(1, 301) |> List.forEach(gen -> discard ensureWith(planner, cache, Int32.toInt64(gen), groupAt(gen), steps));
        Assert.assertFalse(Set.memberOf("@static-group-rebuild-hint", Ref.get(planner#sceneWarnedRef)))
    }

    // ── 少しずつ作る ──

    /// steps で集まりを世代 gens の順に引いた答えの並び（色の場面）。
    def answersOver(steps: BuildSteps[Int32], cache: Render3d.StaticRows.Cache[Int32], gens: List[(Int64, Scene3d.StaticGroup)]): List[Int32] \ IO =
        let planner = freshPlanner(Render3d.DrawMode.Instanced);
        gens |> List.map(match (gen, g) -> ensureWith(planner, cache, gen, g, steps))

    @Test
    def testAutoNameDoesNotReusePreviousSceneWhileBuilding(): Unit \ {Assert, IO} = unsafe { Read[Global], Write[Global] } as IO {
        let now = virtualClock(); let steps = slowSteps(Ref.fresh(Global, 0), _ -> (), now);
        let cell = x -> Scene3d.staticGroup("fge.auto.0.0", ("a", boxAt(x)) :: ("b", boxAt(2.0)) :: Nil);
        let answers = answersOver(steps, clockedCache(now), (1i64, cell(1.0)) :: (2i64, cell(3.0)) :: Nil);
        Assert.assertEq(expected = 1 :: 2 :: Nil, answers)
    }

    /// staticGroup を作り直した集まりは、作り終えるまで前の控えの物を返し、作り終えたコマから新しい物を返す。
    @Test
    def testRemadeGroupShowsPreviousUntilBuilt(): Unit \ {Assert, IO} = unsafe { Read[Global], Write[Global] } as IO {
        let now = virtualClock(); let steps = slowSteps(Ref.fresh(Global, 0), _ -> (), now);
        let next = town();
        let answers = answersOver(steps, clockedCache(now), (1i64, town()) :: List.map(gen -> (Int32.toInt64(gen), next), List.range(2, 8)));
        Assert.assertEq(expected = (1, 1, 2), (List.head(answers) |> Option.getWithDefault(0), List.nth(1, answers) |> Option.getWithDefault(0),
                                               List.last(answers) |> Option.getWithDefault(0)))
    }

    /// 作り直しの間も前の控えを手放さず、作り終えたコマで手放す。
    @Test
    def testPreviousIsRetiredWhenRebuildFinishes(): Unit \ {Assert, IO} = unsafe { Read[Global], Write[Global] } as IO {
        let retired = Ref.fresh(Global, Nil);
        let now = virtualClock(); let steps = slowSteps(Ref.fresh(Global, 0), p -> unsafe { Read[Global], Write[Global] } as IO { Ref.put(p :: Ref.get(retired), retired) }, now);
        let next = town();
        let cache = clockedCache(now);
        let answers = answersOver(steps, cache, (1i64, town()) :: (2i64, next) :: Nil);
        let whileBuilding = Ref.get(retired);
        discard answersOver(steps, cache, List.map(gen -> (Int32.toInt64(gen), next), List.range(3, 8)));
        Assert.assertEq(expected = (1 :: 1 :: Nil, Nil, 1 :: Nil, 0), (answers, whileBuilding, Ref.get(retired), buildingCountOf(cache)))
    }

    /// 同じ items の値で外した鍵だけが替わった集まりは、前の控えを描かずにそのコマで作る。
    @Test
    def testRemovedKeysBuildInOneFrame(): Unit \ {Assert, IO} = unsafe { Read[Global], Write[Global] } as IO {
        let now = virtualClock(); let steps = slowSteps(Ref.fresh(Global, 0), _ -> (), now);
        let g = town();
        Assert.assertEq(expected = 1 :: 2 :: Nil, answersOver(steps, clockedCache(now), (1i64, g) :: (2i64, Scene3d.withoutItems(Set#{"b"}, g)) :: Nil))
    }

    /// 作り終える前に毎コマ別の値へ替わり続けると、始め直しの上限の後はそのコマで作る。
    @Test
    def testEndlessRemakesBuildInOneFrame(): Unit \ {Assert, IO} = unsafe { Read[Global], Write[Global] } as IO {
        let now = virtualClock(); let steps = slowSteps(Ref.fresh(Global, 0), _ -> (), now);
        let answers = answersOver(steps, clockedCache(now), List.range(1, 7) |> List.map(gen -> (Int32.toInt64(gen), town())));
        Assert.assertEq(expected = 1 :: 1 :: 1 :: 1 :: 2 :: 3 :: Nil, answers)
    }

    /// 作るのが遅くても、毎コマ別の値を渡し続ければ作り直しの知らせが出る。
    @Test
    def testSlowEndlessRemakesStillWarn(): Unit \ {Assert, IO} = unsafe { Read[Global], Write[Global] } as IO {
        let planner = freshPlanner(Render3d.DrawMode.Instanced);
        let now = virtualClock(); let steps = slowSteps(Ref.fresh(Global, 0), _ -> (), now);
        let cache = clockedCache(now);
        discard stderrOf(() -> List.range(1, 40) |> List.forEach(gen -> discard ensureWith(planner, cache, Int32.toInt64(gen), town(), steps)));
        Assert.assertTrue(Set.memberOf("@staticGroup:town", Ref.get(planner#sceneWarnedRef)))
    }

    /// 同じ集まりの色の場面の行を作り直しても、奥行きの書き出しの場面の前の控えは手放さない（その場面はまだ前の控えを描く）。
    @Test
    def testRebuildKeepsOtherVariantEntry(): Unit \ {Assert, IO} = unsafe { Read[Global], Write[Global] } as IO {
        let planner = freshPlanner(Render3d.DrawMode.Instanced);
        let retired = Ref.fresh(Global, Nil);
        let steps = countingSteps(Ref.fresh(Global, 0), p -> unsafe { Read[Global], Write[Global] } as IO { Ref.put(p :: Ref.get(retired), retired) });
        let cache = frozenCache();
        let g = town();
        discard ensure(planner, cache, 1i64, g, "color", false, sceneOf(Nil), steps);
        discard ensure(planner, cache, 1i64, g, "depth", false, sceneOf(Nil), steps);
        let next = town();
        discard ensure(planner, cache, 2i64, next, "color", false, sceneOf(Nil), steps);
        Assert.assertEq(expected = (1 :: Nil, 2), (Ref.get(retired), sizeOf(cache)))
    }

    /// clearWhere は、isBroken が真の控えの物だけを手放して外し、ほかの控えの物は残す。
    @Test
    def testClearWhereKeepsUnbrokenEntries(): Unit \ {Assert, IO} = unsafe { Read[Global], Write[Global] } as IO {
        let retired = Ref.fresh(Global, Nil);
        let retire = (p: Int32) -> unsafe { Read[Global], Write[Global] } as IO { Ref.put(p :: Ref.get(retired), retired) };
        let steps = countingSteps(Ref.fresh(Global, 0), retire);
        let planner = freshPlanner(Render3d.DrawMode.Instanced);
        let cache = frozenCache();
        discard List.map(name -> ensureWith(planner, cache, 1i64, boxes(name), steps), "a" :: "b" :: "c" :: Nil);
        Render3d.StaticRows.clearWhere(cache, p -> p == 2, retire);
        Assert.assertEq(expected = (2 :: Nil, 2), (Ref.get(retired), sizeOf(cache)))
    }

    /// clearWhere は、まだ置いていない作りかけ（番号を持たない）を残す。
    @Test
    def testClearWhereKeepsWorkBeforePlace(): Unit \ {Assert, IO} = unsafe { Read[Global], Write[Global] } as IO {
        let planner = freshPlanner(Render3d.DrawMode.Instanced);
        let now = virtualClock(); let steps = slowSteps(Ref.fresh(Global, 0), _ -> (), now);
        let cache = clockedCache(now);
        discard Render3d.StaticRows.prepareAhead(planner, cache, 1i64, boxes("a"), "", false, sceneOf(Nil), steps);
        Render3d.StaticRows.clearWhere(cache, _ -> true, _ -> ());
        Assert.assertEq(expected = 1, buildingCountOf(cache))
    }

    /// 予算の残りが半分に満たない時は、頂点の多い形を作る仕事を次のコマへ回す（頂点の少ない形は作る）。
    @Test
    def testHeavyMeshWaitsForTheNextFrameWhenLittleIsLeft(): Unit \ {Assert, IO} = unsafe { Read[Global], Write[Global] } as IO {
        // Instanced ではつなぐ段が先に予算を使い、形を作る段まで届かない
        let planner = freshPlanner(Render3d.DrawMode.OneByOne);
        let made = Ref.fresh(Global, 0);
        let steps = { prepareMesh = (_: Mesh3d.Mesh3d) -> unsafe { Read[Global], Write[Global] } as IO { Ref.put(Ref.get(made) + 1, made) } | countingSteps(Ref.fresh(Global, 0), _ -> checked_ecast(())) };
        let big = Scene3d.meshInstance(Mesh3d.withBoxUvs(1.0, gridMesh(50)), Mat4.identity());
        let g = Scene3d.staticGroup("g", ("small", boxAt(1.0)) :: ("big", big) :: Nil);
        let b = startBuild(planner, false, sceneOf(Nil), g);
        discard stepBuild(planner, steps, b, () -> checked_ecast(0i64), 2000000i64);
        Assert.assertEq(expected = 1, Ref.get(made))
    }

    /// 1 辺 n 個の四角を並べた形（頂点 4 × n × n）。
    def gridMesh(n: Int32): Mesh3d.Mesh3d =
        let quad = (x: Int32, y: Int32) -> {
            let (fx, fy) = (Int32.toFloat64(x), Int32.toFloat64(y));
            { points = Vec3.v3(fx, fy, 0.0) :: Vec3.v3(fx + 1.0, fy, 0.0) :: Vec3.v3(fx + 1.0, fy + 1.0, 0.0) :: Vec3.v3(fx, fy + 1.0, 0.0) :: Nil, color = { r = 1.0, g = 1.0, b = 1.0 } }
        };
        Mesh3d.fromPolygons(List.range(0, n) |> List.flatMap(x -> List.range(0, n) |> List.map(y -> quad(x, y))))

    /// 置き終えて絵を上げている途中の作りかけも、clear が置いた物を 1 回だけ手放して外す。
    @Test
    def testClearRetiresPlacedWork(): Unit \ {Assert, IO} = unsafe { Read[Global], Write[Global] } as IO {
        let retired = Ref.fresh(Global, Nil);
        let retire = (p: Int32) -> unsafe { Read[Global], Write[Global] } as IO { Ref.put(p :: Ref.get(retired), retired) };
        let builds = Ref.fresh(Global, 0);
        let quick = countingSteps(builds, retire);
        let now = virtualClock();
        let slow = { uploadCount = _ -> checked_ecast(1000), uploadAt = (_, _) -> advanceMs(now, 5i64) | quick };
        let planner = freshPlanner(Render3d.DrawMode.Instanced);
        let cache = clockedCache(now);
        discard ensureWith(planner, cache, 1i64, town(), quick);
        let second = town();
        List.range(2, 40) |> List.forEach(gen -> if (Ref.get(builds) < 2) discard ensureWith(planner, cache, Int32.toInt64(gen), second, slow) else ());
        let building = buildingCountOf(cache);
        Render3d.StaticRows.clear(cache, retire);
        Assert.assertEq(expected = (1, Set#{1, 2}, 2, 0), (building, List.toSet(Ref.get(retired)), List.length(Ref.get(retired)), buildingCountOf(cache)))
    }

    /// 長く進めなかった作りかけは sweep が外す。
    @Test
    def testSweepDropsIdleWork(): Unit \ {Assert, IO} = unsafe { Read[Global], Write[Global] } as IO {
        let now = virtualClock(); let steps = slowSteps(Ref.fresh(Global, 0), _ -> (), now);
        let cache = clockedCache(now);
        discard answersOver(steps, cache, (1i64, town()) :: (2i64, town()) :: Nil);
        let before = buildingCountOf(cache);
        sweep(cache, 20i64, 5i64, _ -> ());
        Assert.assertEq(expected = (1, 0), (before, buildingCountOf(cache)))
    }

    /// 作り直しの途中で前の値へ戻ると、作りかけを捨てる。
    @Test
    def testReturningToPreviousDropsWork(): Unit \ {Assert, IO} = unsafe { Read[Global], Write[Global] } as IO {
        let now = virtualClock(); let steps = slowSteps(Ref.fresh(Global, 0), _ -> (), now);
        let cache = clockedCache(now);
        let g = town();
        let answers = answersOver(steps, cache, (1i64, g) :: (2i64, town()) :: (3i64, g) :: Nil);
        Assert.assertEq(expected = (1 :: 1 :: 1 :: Nil, 0), (answers, buildingCountOf(cache)))
    }

    /// 先に作る宣言に載っている集まりは、場面に出ないコマが idle を超えて続いても sweep で手放さず、戻ったコマに作り直さない。
    @Test
    def testDeclaredGroupSurvivesTheSweepWhileAway(): Unit \ {Assert, IO} = unsafe { Read[Global], Write[Global] } as IO {
        let builds = Ref.fresh(Global, 0);
        let steps = countingSteps(builds, _ -> ());
        let planner = freshPlanner(Render3d.DrawMode.Instanced);
        let cache = frozenCache();
        let g = town();
        discard ensureWith(planner, cache, 1i64, g, steps);
        List.range(2, 300) |> List.forEach(gen -> {
            discard Render3d.StaticRows.prepareAhead(planner, cache, Int32.toInt64(gen), g, "", false, sceneOf(Nil), steps);
            sweep(cache, Int32.toInt64(gen), 128i64, _ -> ())
        });
        let back = ensureWith(planner, cache, 300i64, g, steps);
        Assert.assertEq(expected = (1, 1), (back, Ref.get(builds)))
    }

    /// 作り終えた名前の新しい値を先に作る宣言に載せ、場面にも新しい値を渡すと、作り終えるまで前の控えを描き、作り終えたコマから新しい物を描く。
    /// 宣言と場面は同じ作りかけを進めるので、作るのは 1 回。
    @Test
    def testDeclaredNewValueShowsPreviousUntilBuilt(): Unit \ {Assert, IO} = unsafe { Read[Global], Write[Global] } as IO {
        let builds = Ref.fresh(Global, 0);
        let now = virtualClock(); let steps = slowSteps(builds, _ -> (), now);
        let planner = freshPlanner(Render3d.DrawMode.Instanced);
        let cache = clockedCache(now);
        discard ensureWith(planner, cache, 1i64, boxes("t"), steps);
        let next = boxes("t");
        let answers = List.range(2, 60) |> List.map(gen -> {
            discard Render3d.StaticRows.prepareAhead(planner, cache, Int32.toInt64(gen), next, "", false, sceneOf(Nil), steps);
            ensureWith(planner, cache, Int32.toInt64(gen), next, steps)
        });
        Assert.assertEq(expected = (1, 2, 2), (List.head(answers) |> Option.getWithDefault(0), List.last(answers) |> Option.getWithDefault(0), Ref.get(builds)))
    }

    /// 形の違う箱 20 個の集まり name（呼ぶたびに別の値）。
    def boxes(name: String): Scene3d.StaticGroup =
        Scene3d.staticGroup(name, List.range(1, 21) |> List.map(k -> (Int32.toString(k), boxAt(Int32.toFloat64(k)))))

    /// 予算を使い切ったコマの最低の時間は、そのコマで最初に来た作りかけ 1 つだけが使い、後の作りかけは 1 段だけ進む
    /// （つなぐ段を通らない DrawMode.OneByOne で、1 段 = 形 1 つ）。
    @Test
    def testMinimumStepGoesToOneWorkPerFrame(): Unit \ {Assert, IO} = unsafe { Read[Global], Write[Global] } as IO {
        let planner = freshPlanner(Render3d.DrawMode.OneByOne);
        let now = Ref.fresh(Global, 0i64);
        let cache = { clock = () -> unsafe { Read[Global], Write[Global] } as IO { Ref.get(now) } | freshCache() };
        let made = Ref.fresh(Global, 0);
        let counted = (n: Ref[Int32, Global]) -> { prepareMesh = (_: Mesh3d.Mesh3d) -> unsafe { Read[Global], Write[Global] } as IO { Ref.put(Ref.get(now) + 1000000i64, now); Ref.put(Ref.get(n) + 1, n) } | countingSteps(made, _ -> checked_ecast(())) };
        let (a, b, c) = (Ref.fresh(Global, 0), Ref.fresh(Global, 0), Ref.fresh(Global, 0));
        (("a", a) :: ("b", b) :: ("c", c) :: Nil) |> List.forEach(match (name, _) -> discard ensureWith(planner, cache, 1i64, boxes(name), countingSteps(made, _ -> checked_ecast(()))));
        (("a", a) :: ("b", b) :: ("c", c) :: Nil) |> List.forEach(match (name, n) -> discard ensureWith(planner, cache, 2i64, boxes(name), counted(n)));
        Assert.assertEq(expected = (true, 1), (Ref.get(a) > 1, Ref.get(c)))
    }

    /// 1 段ずつ何コマもかけて作った行は、1 回で作った行と同じ（行・1 体ごとの値・影の地図の行）。
    @Test
    def testSteppedRowsEqualOneShotRows(): Unit \ {Assert, IO} =
        let g = city();
        Assert.assertEq(expected = (true, true), steppedAndOneShotAgree(g))

    /// 1 回しか使わない形をつなぐ集まりも、1 段ずつ作った行は 1 回で作った行と同じ。
    @Test
    def testSteppedCombinedRowsEqualOneShotRows(): Unit \ {Assert, IO} =
        Assert.assertEq(expected = (true, true), steppedAndOneShotAgree(cityWithLooseBoxes()))

    /// g を 1 段ずつ作った行と 1 回で作った行の (同じか, 段が Done まで進んだか)。
    def steppedAndOneShotAgree(g: Scene3d.StaticGroup): (Bool, Bool) \ IO = unsafe { Read[Global], Write[Global] } as IO {
        let answer = (requests: Vector[Render3d.ScenePlan.MaterialRequest]) -> Vector.map(_ -> 3, requests);
        let planner = freshPlanner(Render3d.DrawMode.Instanced);
        let steps = { tables = freshTables(), resolve = answer, prepareMesh = _ -> (), prepareMaterial = _ -> (), place = (rows: CarriedRows) -> rows,
                      uploadCount = _ -> 0, uploadAt = (_, _) -> (), retire = _ -> () };
        let b = startBuild(planner, false, sceneOf(Nil), g);
        let stepped = stepUntilBuilt(planner, steps, b, 0);
        let once = build(freshPlanner(Render3d.DrawMode.Instanced), freshTables(), answer, false, sceneOf(Nil), g);
        let shape = (r: CarriedRows) -> (Array.toList(r#list#rows), Array.toList(r#shadowList#rows), r#instanceCount, Array.toList(r#list#values), r#timeAt,
                                         Vector.length(r#requests), r#placed, r#combinedAway, List.map(i -> r#instances.get(i), List.range(0, r#instances.capacity())));
        (shape(once) == shape(stepped), Render3d.StaticRows.buildPhaseOf(b) == Render3d.StaticRows.BuildPhase.Done)
    }

    /// city の後ろに、形の違う tint 白の箱 12 個（1 回しか使わない形）を足した集まり。
    def cityWithLooseBoxes(): Scene3d.StaticGroup =
        let loose = List.range(20, 32) |> List.map(k -> ("loose${k}", plainBoxAt(Int32.toFloat64(k))));
        Scene3d.staticGroup("mixed", List.append(Scene3d.staticGroupFieldsOf(city())#items, loose))

    /// 1 回しか使わない形の物は 1 つの形につなぎ、描く物の数に出ない分を combinedAway に持つ。
    @Test
    def testOnceUsedShapesAreCombined(): Unit \ {Assert, IO} =
        let rows = built(Scene3d.staticGroup("loose", List.range(1, 6) |> List.map(k -> (Int32.toString(k), plainBoxAt(Int32.toFloat64(k))))));
        Assert.assertEq(expected = (1, 1, 5, 4), (rowCountOf(rows#list), rowCountOf(rows#shadowList), rows#placed, rows#combinedAway))

    /// 2 回以上使う形はつながない（instancing のまま）。
    @Test
    def testRepeatedShapesAreNotCombined(): Unit \ {Assert, IO} =
        Assert.assertEq(expected = (0, 80), (built(city())#combinedAway, built(city())#placed))

    /// 1 体ずつ描く描き方（DrawMode.OneByOne）ではつながない。
    @Test
    def testOneByOneDoesNotCombine(): Unit \ {Assert, IO} =
        let answer = (requests: Vector[Render3d.ScenePlan.MaterialRequest]) -> Vector.map(_ -> 3, requests);
        let g = Scene3d.staticGroup("loose", List.range(1, 6) |> List.map(k -> (Int32.toString(k), plainBoxAt(Int32.toFloat64(k)))));
        let rows = build(freshPlanner(Render3d.DrawMode.OneByOne), freshTables(), answer, false, sceneOf(Nil), g);
        Assert.assertEq(expected = 0, rows#combinedAway)

    // ── 付け直しの要らない組に集める（inBindingOrder）──

    /// 幅 side の uv（と lightmap なら 2 本目の uv）つきの三角形。
    def uvBoxMesh(side: Float64, baked: Bool): Mesh3d.Mesh3d =
        let plain = Scene3d.instanceFieldsOf(plainBoxAt(side))#mesh;
        let withUv = Mesh3d.withUvs(Vector#{ 0.0, 0.0, 1.0, 0.0, 0.0, 1.0 }, plain) |> Result.flatMap(m -> if (baked) Mesh3d.withUvs2(Vector#{ 0.0, 0.0, 1.0, 0.0, 0.0, 1.0 }, m) else Ok(m));
        match withUv {
            case Ok(m)  => m
            case Err(e) => bug!(e)
        }

    /// 形 1〜6 を 2 つずつ（instancing の行になる）置き、形 k に材質 materialAt(k) を付けた集まり。行は形の順に来るので、材質が交互に並ぶ。
    def alternating(name: String, baked: Option[String], materialAt: Int32 -> Scene3d.Material3d): Scene3d.StaticGroup =
        Scene3d.staticGroup(name, List.range(0, 12) |> List.map(i -> {
            let k = Int32.modulo(i, 6) + 1;
            let placed = Scene3d.meshInstance(uvBoxMesh(Int32.toFloat64(k), Option.nonEmpty(baked)), Mat4.translate(Vec3.v3(Int32.toFloat64(i), 0.0, 0.0)))
                |> Scene3d.withMaterial(materialAt(k));
            let lit = match baked {
                case Some(lm) => Scene3d.withLightmap(Scene3d.lightmap(lm), placed)
                case None     => placed
            };
            (Int32.toString(i), lit)
        }))

    def texturedBy(k: Int32): Scene3d.Material3d =
        Scene3d.texturedMaterial(if (Int32.modulo(k, 2) == 1) "wa" else "wb", ShaderDoc.FilterMode.Nearest)

    def sameBindingRowsOf(rows: CarriedRows): Int32 \ IO =
        List.range(0, rowCountOf(rows#list)) |> List.count(row -> hasFlag(rows#list, row, flagSameBinding()))

    def textureOfRow(rows: CarriedRows, row: Int32): List[String] \ IO =
        Render3d.SceneList.materialAt(rows#list, row) |> Option.toList |> List.flatMap(m -> Scene3d.Backend.materialTexReadsOf(m) |> List.map(fst))

    /// 同じ program で絵の組が交互に来る行は、絵の組ごとに続けて並び、組の 2 行目からは付け直さない（6 行・2 組 → 4 行）。描く物の数は同じ。
    @Test
    def testCarriedRowsGatherSameTextures(): Unit \ {Assert, IO} =
        let rows = built(alternating("tex", None, texturedBy));
        let firstThree = List.range(0, 3) |> List.map(textureOfRow(rows));
        Assert.assertEq(expected = (6, 4, true, 24, 12, 0), (rowCountOf(rows#list), sameBindingRowsOf(rows), List.forAll(t -> t == ("wa" :: Nil), firstThree),
                                                          rows#instanceCount, rows#placed, rows#combinedAway))

    /// 絵の名前が同じで wrap だけが違う材質は別の組になり、それぞれの組の中で付け直さない（6 行・2 組 → 4 行）。
    @Test
    def testCarriedRowsSplitByWrap(): Unit \ {Assert, IO} =
        let wrapped = (k: Int32) -> Scene3d.texturedMaterial("wa", ShaderDoc.FilterMode.Nearest)
            |> Scene3d.withWrap(if (Int32.modulo(k, 2) == 1) Scene3d.Wrap.Repeat else Scene3d.Wrap.Clamp);
        let rows = built(alternating("wrap", None, wrapped));
        Assert.assertEq(expected = (6, 4), (rowCountOf(rows#list), sameBindingRowsOf(rows)))

    /// 1 体ずつ描く描き方（DrawMode.OneByOne）は並べない（物の来た順のまま・材質が交互）。
    @Test
    def testOneByOneKeepsArrivalOrder(): Unit \ {Assert, IO} =
        let answer = (requests: Vector[Render3d.ScenePlan.MaterialRequest]) -> Vector.map(_ -> 3, requests);
        let rows = build(freshPlanner(Render3d.DrawMode.OneByOne), freshTables(), answer, false, sceneOf(Nil), alternating("one", None, texturedBy));
        Assert.assertEq(expected = ("wa" :: Nil, "wb" :: Nil, 0), (textureOfRow(rows, 0), textureOfRow(rows, 1), sameBindingRowsOf(rows)))

    /// lightmap の行は組に集めない（来た順のまま・付け直す）。置いた物とつないだ物の数も変わらない。
    @Test
    def testLightmappedRowsKeepArrivalOrder(): Unit \ {Assert, IO} =
        let t = match Texture3d.fromArgb(2, 2, Vector#{0, 0, 0, 0}) {
            case Ok(made) => made
            case Err(e)   => bug!(e)
        };
        let answer = (requests: Vector[Render3d.ScenePlan.MaterialRequest]) -> Vector.map(_ -> 3, requests);
        let rows = build(freshPlanner(Render3d.DrawMode.Instanced), freshTables(), answer, false, { textures = t :: Nil | sceneOf(Nil) },
                         alternating("baked", Some(Texture3d.name(t)), texturedBy));
        let textures = List.range(0, rowCountOf(rows#list)) |> List.map(row -> textureOfRow(rows, row) |> List.take(1));
        let alternates = List.zip(textures, List.drop(1, textures)) |> List.forAll(match (a, b) -> a != b);
        Assert.assertEq(expected = (true, 0, 12, 0), (alternates, sameBindingRowsOf(rows), rows#placed, rows#combinedAway))

    /// 集めて値の区画を分け合った後も、時刻は全部の区画の uTime に書く。
    @Test
    def testSetTimeWritesEveryGatheredBlock(): Unit \ {Assert, IO} = unsafe { Read[Global], Write[Global] } as IO {
        let rows = built(alternating("time", None, texturedBy));
        discard setTime(rows, 3.5);
        Assert.assertEq(expected = (true, true), (not Vector.isEmpty(rows#timeAt), Vector.forAll(at -> Array.get(at, rows#list#values) == 3.5f32, rows#timeAt)))
    }

    /// 形 7 種・材質 2 種の物 80 個の集まり（候補分けの区切り groupChunk をまたぐ）。
    def city(): Scene3d.StaticGroup =
        let shapes = List.range(1, 8) |> List.map(k -> boxAt(Int32.toFloat64(k)));
        Scene3d.staticGroup("city", List.range(0, 80) |> List.map(i -> {
            let base = List.nth(Int32.modulo(i, 7), shapes) |> Option.getWithDefault(boxAt(1.0));
            let f = Scene3d.instanceFieldsOf(base);
            let placed = Scene3d.meshInstance(f#mesh, Mat4.translate(Vec3.v3(Int32.toFloat64(i), 0.0, 0.0)))
                |> Scene3d.withMaterial(materialOf(if (Int32.modulo(i, 3) == 0) 0.3 else 0.1));
            (Int32.toString(i), placed)
        }))

    /// b を、毎回時計の限りを過ぎた（1 つずつしか進めない）ことにして作り終えるまで進める（calls = 呼んだ回数・上限 1000 回）。
    def stepUntilBuilt(planner: Render3d.ScenePlan.Planner, steps: BuildSteps[CarriedRows], b: Render3d.StaticRows.Build[CarriedRows], calls: Int32): CarriedRows \ IO =
        match stepBuild(planner, steps, b, () -> 0i64, 0i64) {
            case Some(rows) => rows
            case None       => if (calls > 1000) bug!("1000 回進めても作り終えない") else stepUntilBuilt(planner, steps, b, calls + 1)
        }

    // ── draw call の知らせ ──

    /// draw call が多く、その半分超が形の違いで分かれた場面を n 回続けた後の、知らせ済みの鍵。
    def drawCallHintAfter(n: Int32, drawCalls: Int32, meshBreaks: Int32): Bool \ IO = unsafe { Read[Global], Write[Global] } as IO {
        let planner = freshPlanner(Render3d.DrawMode.Instanced);
        discard stderrOf(() -> List.range(0, n) |> List.forEach(_ -> Render3d.ScenePlan.noteDrawCallHint(planner, drawCalls, meshBreaks)));
        Set.memberOf("@draw-call-hint", Ref.get(planner#sceneWarnedRef))
    }

    @Test
    def testDrawCallHintWarnsAfterTheStreak(): Unit \ {Assert, IO} =
        Assert.assertTrue(drawCallHintAfter(Render3d.ScenePlan.staticHintScenes(), 400, 300))

    @Test
    def testDrawCallHintWaitsForTheStreak(): Unit \ {Assert, IO} =
        Assert.assertFalse(drawCallHintAfter(Render3d.ScenePlan.staticHintScenes() - 1, 400, 300))

    @Test
    def testDrawCallHintIgnoresSplitsByOtherReasons(): Unit \ {Assert, IO} =
        Assert.assertFalse(drawCallHintAfter(Render3d.ScenePlan.staticHintScenes(), 400, 150))

    @Test
    def testDrawCallHintIgnoresExactlyHalfMeshSplits(): Unit \ {Assert, IO} =
        Assert.assertFalse(drawCallHintAfter(Render3d.ScenePlan.staticHintScenes(), 400, 200))

    @Test
    def testDrawCallHintStreakRestartsAfterAQuietScene(): Unit \ {Assert, IO} = unsafe { Read[Global], Write[Global] } as IO {
        let planner = freshPlanner(Render3d.DrawMode.Instanced);
        let crowded = () -> Render3d.ScenePlan.noteDrawCallHint(planner, 400, 300);
        let half = Render3d.ScenePlan.staticHintScenes() / 2;
        discard stderrOf(() -> {
            List.range(0, half) |> List.forEach(_ -> crowded());
            Render3d.ScenePlan.noteDrawCallHint(planner, 10, 0);
            List.range(0, half + 1) |> List.forEach(_ -> crowded())
        });
        Assert.assertFalse(Set.memberOf("@draw-call-hint", Ref.get(planner#sceneWarnedRef)))
    }

    @Test
    def testDrawCallHintIgnoresFewDrawCalls(): Unit \ {Assert, IO} =
        Assert.assertFalse(drawCallHintAfter(Render3d.ScenePlan.staticHintScenes(), 300, 300))

    // ── 持ち越す物と毎コマの物 ──

    /// 半透明の物と骨つきの物は持ち越さない。
    @Test
    def testBlendedAndSkinnedAreNotCarried(): Unit \ Assert =
        Assert.assertEq(expected = (true, false, false), (isCarriedItem(boxAt(1.0)), isCarriedItem(glass()), isCarriedItem(skinnedAt(poseAt(0.0)))))

    def built(g: Scene3d.StaticGroup): CarriedRows \ IO =
        let answer = (requests: Vector[Render3d.ScenePlan.MaterialRequest]) -> Vector.map(_ -> 3, requests);
        build(freshPlanner(Render3d.DrawMode.Instanced), freshTables(), answer, false, sceneOf(Nil), g)

    /// 持ち越した行はビルボードも半透明の行も持たない（carriedSpanOf の前提: 不透明の行の終わりと行の数が同じ）。
    @Test
    def testCarriedRowsHaveNoBillboardOrBlendedRows(): Unit \ {Assert, IO} =
        let list = built(Scene3d.staticGroup("g", ("a", boxAt(1.0)) :: ("g", glass() |> Scene3d.withName("glass")) :: Nil))#list;
        Assert.assertEq(expected = (true, true), (Render3d.SceneList.firstBillboardRowOf(list) == Render3d.SceneList.rowCountOf(list),
                                                  Render3d.SceneList.firstBlendedRowOf(list) == Render3d.SceneList.rowCountOf(list)))

    /// 集まりの持ち越さない物は perFrame に入り、色の場面の計画へ instances の後ろに通る。
    @Test
    def testPerFrameOfAddsNotCarriedItemsAfterInstances(): Unit \ {Assert, IO} =
        let g = Scene3d.staticGroup("mix", ("a", boxAt(1.0)) :: ("g", glass() |> Scene3d.withName("glass")) :: Nil);
        let walker = boxAt(5.0) |> Scene3d.withName("walker");
        let scene = { instances = walker :: Nil, groups = g :: Nil | sceneOf(Nil) };
        Assert.assertEq(expected = "walker" :: "glass" :: Nil, perFrameOf(scene, built(g) :: Nil) |> List.map(item -> Scene3d.instanceFieldsOf(item)#name))

    def depthScene(): Scene3d.Scene3dCmd = { output = Scene3d.Output.Depth({ near = 0.1, range = 10.0 }) | sceneOf(Nil) }

    def builtDepth(g: Scene3d.StaticGroup): CarriedRows \ IO =
        let answer = (requests: Vector[Render3d.ScenePlan.MaterialRequest]) -> Vector.map(_ -> 3, requests);
        build(freshPlanner(Render3d.DrawMode.Instanced), freshTables(), answer, false, { groups = g :: Nil | depthScene() }, g)

    /// 奥行きの書き出しの場面も集まりを持ち越し、計画へ通すのは instances と持ち越さない物だけ。
    @Test
    def testDepthScenePerFrameOmitsCarriedItems(): Unit \ {Assert, IO} =
        let g = Scene3d.staticGroup("mix", ("a", boxAt(1.0)) :: ("g", glass() |> Scene3d.withName("glass")) :: Nil);
        let walker = boxAt(5.0) |> Scene3d.withName("walker");
        let scene = { instances = walker :: Nil, groups = g :: Nil | depthScene() };
        Assert.assertEq(expected = "walker" :: "glass" :: Nil, perFrameOf(scene, builtDepth(g) :: Nil) |> List.map(item -> Scene3d.instanceFieldsOf(item)#name))

    /// 色の場面と奥行きの書き出しの場面は、持ち越しの控えの鍵が違う（同じ集まりでも別の行）。
    @Test
    def testDepthAndColorScenesUseDifferentKeys(): Unit \ Assert =
        Assert.assertFalse(carriedKeyOf(false, sceneOf(Nil)) == carriedKeyOf(false, depthScene()))

    /// 映り込みを切る場面（reflectionsOff）で作る行は、切らない場面と控えの鍵が違う（Medium で作った行を Low で使い回さない）。
    @Test
    def testReflectionsOffChangesKey(): Unit \ Assert =
        let off = { screenInputs = Some(Scene3d.screenInputs({ depth = "", depthRange = 1.0, ambientOcclusion = None, show = None, reflections = false })) | sceneOf(Nil) };
        Assert.assertFalse(carriedKeyOf(false, sceneOf(Nil)) == carriedKeyOf(false, off))

    /// alpha to coverage の版で作る行は、版を聞かない行と控えの鍵が違う。
    @Test
    def testCoverageChangesKey(): Unit \ Assert =
        Assert.assertFalse(carriedKeyOf(false, sceneOf(Nil)) == carriedKeyOf(true, sceneOf(Nil)))

    /// 奥行きの書き出しの場面の行は、cutout でも両面でもない材質の物を頂点の色の行で描く（材質を問い合わせない）。
    @Test
    def testDepthRowsDrawPlainMaterialsAsShapes(): Unit \ {Assert, IO} =
        Assert.assertEq(expected = 0, Vector.length(builtDepth(town())#requests))

    /// 奥行きの書き出しの場面の行は影の地図の行を持たない（その場面は影の地図を描かない）。
    @Test
    def testDepthRowsHaveNoShadowRows(): Unit \ {Assert, IO} =
        Assert.assertEq(expected = 0, rowCountOf(builtDepth(town())#shadowList))

    /// 持ち越す行は外した鍵の物を描かない。
    @Test
    def testBuildSkipsRemovedItems(): Unit \ {Assert, IO} =
        Assert.assertEq(expected = 2, built(Scene3d.withoutItems(Set#{"a"}, town()))#placed)

    /// 視錐台の外の物も間引かずに持ち越す（目が動いても作り直さない）。
    @Test
    def testBuildDoesNotCullOutsideFrustum(): Unit \ {Assert, IO} =
        let behind = Scene3d.meshInstance(plainTriangle(), Mat4.translate(Vec3.v3(0.0, 0.0, -50.0))) |> Scene3d.withMaterial(materialOf(0.1));
        let rows = built(Scene3d.staticGroup("behind", ("z", behind) :: Nil));
        Assert.assertEq(expected = (1, 1), (rowCountOf(rows#list), countAt(rows#list, 0)))

    /// 前の行と同じ付け方の行は、前の行の値を指す（時刻を書き直す区画は 1 つ）。
    @Test
    def testSameBindingRowsShareValues(): Unit \ {Assert, IO} =
        let rows = built(town());
        let list = rows#list;
        let shared = List.range(1, rowCountOf(list)) |> List.forAll(row -> hasFlag(list, row, flagSameBinding()) and valuesAt(list, row) == valuesAt(list, 0));
        Assert.assertEq(expected = (3, true, 1), (rowCountOf(list), shared, Vector.length(rows#timeAt)))

    /// 影の地図の行は持ち越す物の形ごとに 1 行。
    @Test
    def testShadowRowsCoverEveryShape(): Unit \ {Assert, IO} =
        Assert.assertEq(expected = 3, rowCountOf(built(town())#shadowList))

    /// 時刻が変わると値の uTime を書き直して真、同じなら偽。
    @Test
    def testSetTimeWritesOnlyWhenTimeChanges(): Unit \ {Assert, IO} = unsafe { Read[Global], Write[Global] } as IO {
        let rows = built(town());
        let at = Vector.head(rows#timeAt) |> Option.getWithDefault(0);
        let changed = setTime(rows, 2.5);
        let again = setTime(rows, 2.5);
        Assert.assertEq(expected = (true, false, 2.5f32), (changed, again, Array.get(at, rows#list#values)))
    }

    /// 値が Param "k"（材質に無い）と "own"（材質にある）で決まる物の集まり。
    def sharedTown(): Scene3d.StaticGroup =
        let p = (name: String) -> ShaderDoc.Field.Param({ name = name });
        let m = Scene3d.material({ name = "shared", cycleRate = 0.0, bindings = Nil,
                                   out = ShaderDoc.Out.Fill({ shade = ShaderDoc.Shade.Rgb({ r = p("k"), g = p("own"), b = p("k") }), alpha = ShaderDoc.Field.Const(1.0) }) })
            |> Scene3d.withParams(Map#{ "own" => 0.25 });
        let at = (x: Float64) -> Scene3d.meshInstance(plainTriangle(), Mat4.translate(Vec3.v3(x, 0.0, 0.0))) |> Scene3d.withMaterial(m);
        Scene3d.staticGroup("shared", ("a", at(0.0)) :: ("b", at(1.0)) :: Nil)

    /// 行の場面の共通の値を values にする。
    def setShaderParams(rows: CarriedRows, values: Map[String, Float64]): Bool \ IO =
        Render3d.SceneParams.setParams(rows#sceneParams, rows#list, values)

    /// 行の材質が読む共通の値が変わった時だけ真（読まない名前と、材質の値にある名前では変わらない）。
    @Test
    def testSetShaderParamsWritesOnlyValuesTheRowsRead(): Unit \ {Assert, IO} = unsafe { Read[Global], Write[Global] } as IO {
        let rows = built(sharedTown());
        let set = (values: Map[String, Float64]) -> setShaderParams(rows, values);
        let answers = set(Map#{ "other" => 9.0 }) :: set(Map#{ "own" => 9.0 }) :: set(Map#{ "k" => 0.5 }) :: set(Map#{ "k" => 0.5, "other" => 1.0 }) :: set(Map.empty()) :: Nil;
        Assert.assertEq(expected = false :: false :: true :: false :: true :: Nil, answers)
    }

    /// 共通の値は、材質に無い名前の位置だけに入る。
    @Test
    def testSetShaderParamsKeepsMaterialValues(): Unit \ {Assert, IO} = unsafe { Read[Global], Write[Global] } as IO {
        let rows = built(sharedTown());
        discard setShaderParams(rows, Map#{ "k" => 0.5, "own" => 0.75 });
        let count = (v: Float32) -> Array.count(x -> x == v, rows#list#values);
        Assert.assertEq(expected = (1, 0), (count(0.5f32), count(0.75f32)))
    }

    /// 何コマかに分けて作った行は、作り始めた時の共通の値を持ち、作っている間に場面の値が替わっていれば書き直す。
    @Test
    def testSteppedRowsPickUpParamsChangedWhileBuilding(): Unit \ {Assert, IO} = unsafe { Read[Global], Write[Global] } as IO {
        let answer = (requests: Vector[Render3d.ScenePlan.MaterialRequest]) -> Vector.map(_ -> 3, requests);
        let planner = freshPlanner(Render3d.DrawMode.Instanced);
        let steps = { tables = freshTables(), resolve = answer, prepareMesh = _ -> (), prepareMaterial = _ -> (), place = (rows: CarriedRows) -> rows,
                      uploadCount = _ -> 0, uploadAt = (_, _) -> (), retire = _ -> () };
        let atStart = Map#{ "k" => 0.5 };
        let b = startBuild(planner, false, sceneOf(Nil) |> Scene3d.withShaderParams(atStart), sharedTown());
        let rows = stepUntilBuilt(planner, steps, b, 0);
        Assert.assertEq(expected = (false, true), (setShaderParams(rows, atStart), setShaderParams(rows, Map#{ "k" => 0.75 })))
    }

    /// 色の列の rgb（1 体ごとの値の中の tint）。k 番目の色の pass の物。
    def tintColumnOf(rows: CarriedRows, k: Int32): (Float32, Float32, Float32) \ IO = unsafe { Read[Global], Write[Global] } as IO {
        let at = 4 * (Array.get(k, rows#litAt) * Render3d.InstanceValues.floatsPerInstance() + Render3d.InstanceValues.tintOffset());
        (rows#instances.getFloat(at), rows#instances.getFloat(at + 4), rows#instances.getFloat(at + 8))
    }

    def tintColumnsOf(rows: CarriedRows): List[(Float32, Float32, Float32)] \ IO =
        List.range(0, Array.length(rows#litAt)) |> List.map(k -> tintColumnOf(rows, k))

    /// tint を替えると色の列だけを書き直して真、同じ色なら偽（形も行も変わらない）。
    @Test
    def testSetTintWritesColorColumnOnlyWhenChanged(): Unit \ {Assert, IO} =
        let rows = built(Scene3d.staticGroup("plain", ("a", plainBoxAt(1.0)) :: Nil));
        let before = tintColumnOf(rows, 0);
        let changed = setTint(rows, Color.rgb(0.5, 0.5, 0.5));
        let again = setTint(rows, Color.rgb(0.5, 0.5, 0.5));
        let half = RenderUtil.f32(Texture3d.srgbToLinear(0.5));
        Assert.assertEq(expected = ((1.0f32, 1.0f32, 1.0f32), true, false, (half, half, half)), (before, changed, again, tintColumnOf(rows, 0)))

    /// tint を掛けて作った行と、白で作ってから setTint で掛けた行は、色の列が同じ。
    @Test
    def testBuildWithTintEqualsSetTintAfterBuild(): Unit \ {Assert, IO} =
        let c = Color.rgb(0.5, 0.25, 1.0);
        let direct = built(Scene3d.withGroupTint(c, town()));
        let later = built(town());
        discard setTint(later, c);
        Assert.assertEq(expected = tintColumnsOf(direct), tintColumnsOf(later))

    /// 色を白に戻すと、白で作った色の列に戻る。
    @Test
    def testSetTintBackToWhiteRestoresColumns(): Unit \ {Assert, IO} =
        let rows = built(town());
        let white = tintColumnsOf(rows);
        discard setTint(rows, Color.rgb(0.3, 0.6, 0.9));
        discard setTint(rows, Color.rgb(1.0, 1.0, 1.0));
        Assert.assertEq(expected = white, tintColumnsOf(rows))

    // ── GL の計画（freshGlPlanner）: tint の違う物を頂点の tint で繋ぐ ──

    def builtGl(g: Scene3d.StaticGroup): CarriedRows \ IO =
        let answer = (requests: Vector[Render3d.ScenePlan.MaterialRequest]) -> Vector.map(_ -> 3, requests);
        build(Render3d.ScenePlan.freshGlPlanner(Render3d.DrawMode.Instanced), freshTables(), answer, false, sceneOf(Nil), g)

    /// GL の計画は tint の違う 3 つを 1 つに繋ぎ（繋いで消えた物 2）、置いた物の tint の列は白。旗の無い計画は tint ごとに分けて繋がない。
    @Test
    def testGlPlannerCombinesAcrossTints(): Unit \ {Assert, IO} =
        let gl = builtGl(town());
        let plain = built(town());
        Assert.assertEq(expected = ((2, (1.0f32, 1.0f32, 1.0f32) :: Nil), 0), ((gl#combinedAway, tintColumnsOf(gl)), plain#combinedAway))

    /// GL の計画で繋いだ行にも、setTint は集まりの tint を書く（頂点の tint は物の tint・行の tint は集まりの tint）。
    @Test
    def testGlPlannerSetTintWritesGroupTint(): Unit \ {Assert, IO} =
        let rows = builtGl(town());
        discard setTint(rows, Color.rgb(0.5, 0.5, 0.5));
        let half = RenderUtil.f32(Texture3d.srgbToLinear(0.5));
        Assert.assertEq(expected = (half, half, half) :: Nil, tintColumnsOf(rows))

    /// 頂点に持たせる tint の f32 は、繋がない時に 1 体ごとの値へ書く tint の f32 と同じ（白・灰・色の 3 つ・行の並びは描く順なので並べ替えて比べる）。
    @Test
    def testVertexTintsMatchInstanceTintColumns(): Unit \ {Assert, IO} =
        let tints = Color.rgb(1.0, 1.0, 1.0) :: Color.rgb(0.5, 0.5, 0.5) :: Color.rgb(1.0, 0.25, 0.75) :: Nil;
        let items = List.zip(List.range(1, 4), tints) |> List.map(match (k, c) -> plainBoxAt(Int32.toFloat64(k)) |> Scene3d.withTint(c));
        let separate = built(Scene3d.staticGroup("three", List.zip(List.map(k -> "i${k}", List.range(0, 3)), items)));
        let joined = Scene3d.StaticBatch.combineWith({ vertexTints = true, sharedShapes = false }, items);
        let perVertex = Mesh3d.Internal.vertexTintsOf(Scene3d.instanceFieldsOf(joined)#mesh) |> Option.getWithDefault(Vector.empty());
        let firstOf = (k: Int32) -> (RenderUtil.f32(Vector.get(9 * k, perVertex)), RenderUtil.f32(Vector.get(9 * k + 1, perVertex)), RenderUtil.f32(Vector.get(9 * k + 2, perVertex)));
        Assert.assertEq(expected = Sort.sortStable(tintColumnsOf(separate)), Sort.sortStable(List.range(0, 3) |> List.map(firstOf)))

    /// GL の計画は 2 回以上使う小さな形も繋ぎ、旗の無い計画（WebGPU）は同じ形を instanced のまま残す。
    @Test
    def testGlPlannerCombinesSharedSmallShapes(): Unit \ {Assert, IO} =
        let mesh = Scene3d.instanceFieldsOf(plainBoxAt(1.0))#mesh;
        let at = (x: Float64) -> Scene3d.meshInstance(mesh, Mat4.translate(Vec3.v3(x, 0.0, 0.0))) |> Scene3d.withMaterial(materialOf(0.1));
        let g = Scene3d.staticGroup("shared", ("a", at(1.0)) :: ("b", at(2.0)) :: ("c", at(3.0)) :: Nil);
        Assert.assertEq(expected = (2, 0), (builtGl(g)#combinedAway, built(g)#combinedAway))

    /// GL の計画は、前の控えの無い集まりを、2 回以上使う小さな形を繋がない仮の控えで先に描き、次のコマに繋いだ控えへ替えて仮の控えを手放す（替えた後は作らない）。
    @Test
    def testGlPlannerDrawsProvisionalBeforeSharedShapes(): Unit \ {Assert, IO} = unsafe { Read[Global], Write[Global] } as IO {
        let mesh = Scene3d.instanceFieldsOf(plainBoxAt(1.0))#mesh;
        let at = (x: Float64) -> Scene3d.meshInstance(mesh, Mat4.translate(Vec3.v3(x, 0.0, 0.0))) |> Scene3d.withMaterial(materialOf(0.1));
        let g = Scene3d.staticGroup("shared", ("a", at(1.0)) :: ("b", at(2.0)) :: ("c", at(3.0)) :: Nil);
        let cache = frozenCache();
        let builds = Ref.fresh(Global, 0);
        let retired = Ref.fresh(Global, Nil);
        let steps = { place = (rows: CarriedRows) -> unsafe { Read[Global], Write[Global] } as IO { Ref.put(Ref.get(builds) + 1, builds); rows#combinedAway },
                      retire = (made: Int32) -> unsafe { Read[Global], Write[Global] } as IO { Ref.put(made :: Ref.get(retired), retired) } | countingSteps(builds, _ -> checked_ecast(())) };
        let planner = Render3d.ScenePlan.freshGlPlanner(Render3d.DrawMode.Instanced);
        let drawn = List.range(1, 5) |> List.map(gen -> ensureWith(planner, cache, Int32.toInt64(gen), g, steps));
        Assert.assertEq(expected = (0 :: 2 :: 2 :: 2 :: Nil, 2, 0 :: Nil), (drawn, Ref.get(builds), Ref.get(retired)))
    }

    /// GL の計画の先に作る宣言（prepareAhead）も仮の控えを作り、描くコマで繋いだ控えへ替える。
    @Test
    def testGlPlannerPreparesProvisionalAhead(): Unit \ {Assert, IO} = unsafe { Read[Global], Write[Global] } as IO {
        let mesh = Scene3d.instanceFieldsOf(plainBoxAt(1.0))#mesh;
        let at = (x: Float64) -> Scene3d.meshInstance(mesh, Mat4.translate(Vec3.v3(x, 0.0, 0.0))) |> Scene3d.withMaterial(materialOf(0.1));
        let g = Scene3d.staticGroup("shared", ("a", at(1.0)) :: ("b", at(2.0)) :: ("c", at(3.0)) :: Nil);
        let cache = frozenCache();
        let steps = { place = (rows: CarriedRows) -> rows#combinedAway | countingSteps(Ref.fresh(Global, 0), _ -> ()) };
        let planner = Render3d.ScenePlan.freshGlPlanner(Render3d.DrawMode.Instanced);
        let ahead = Render3d.StaticRows.prepareAhead(planner, cache, 1i64, g, "", false, sceneOf(Nil), steps);
        let drawn = List.range(2, 4) |> List.map(gen -> ensureWith(planner, cache, Int32.toInt64(gen), g, steps));
        Assert.assertEq(expected = (Some(0), 2 :: 2 :: Nil), (ahead, drawn))
    }

    /// 集まりの持ち越さない物には、その集まりの tint が毎コマ掛かる（行には入らない）。
    @Test
    def testPerFrameOfTintsNotCarriedItems(): Unit \ {Assert, IO} =
        let glassy = glass() |> Scene3d.withTint(Color.rgb(0.5, 1.0, 1.0));
        let g = Scene3d.withGroupTint(Color.rgb(0.5, 0.5, 1.0), Scene3d.staticGroup("mix", ("g", glassy) :: Nil));
        let scene = { groups = g :: Nil | sceneOf(Nil) };
        Assert.assertEq(expected = 0.25 :: Nil, perFrameOf(scene, built(g) :: Nil) |> List.map(i -> Scene3d.instanceFieldsOf(i)#tint#r))

    /// 目の位置が違う場面から作っても、行は同じ（持ち越した行は目に依らない）。
    @Test
    def testRowsDoNotDependOnCamera(): Unit \ {Assert, IO} = unsafe { Read[Global], Write[Global] } as IO {
        let answer = (requests: Vector[Render3d.ScenePlan.MaterialRequest]) -> Vector.map(_ -> 3, requests);
        let at = (eye: Vec3.Vec3) -> {
            let scene = Scene3d.scene({ eye = eye | camera() }, { x = 64.0, y = 64.0 });
            let rows = build(freshPlanner(Render3d.DrawMode.Instanced), freshTables(), answer, false, scene, town());
            Array.toList(rows#list#rows)
        };
        Assert.assertEq(expected = at(Vec3.v3(0.0, 0.0, -5.0)), at(Vec3.v3(40.0, 10.0, 30.0)))
    }

    // ── GL の描き手 ──

    /// GL の描き手は同じ集まりを毎コマ描いても、1 体ごとの値のテクスチャを上げるのは最初の 1 回だけ。
    @Test
    def testGlUploadsGroupValuesOnce(): Unit \ {Assert, IO} =
        let log = freshRecorded();
        let gl = recordingGl(log);
        let state = freshState();
        let scene = { groups = town() :: Nil | sceneOf(Nil) };
        List.range(0, 3) |> List.forEach(_ -> paint(gl, state, cmdOf(scene) :: Nil));
        Assert.assertEq(expected = 1, timesCalled("texSubImageRgba32f", log))

    /// GL の描き手は、集まりの tint が替わったコマだけ 1 体ごとの値を上げ直し、集まりを作り直さない（テクスチャは 1 つのまま・作り直しの数 0）。
    @Test
    def testGlTintChangeReuploadsWithoutRebuild(): Unit \ {Assert, IO} =
        let log = freshRecorded();
        let gl = recordingGl(log);
        let state = freshState();
        let g = town();
        let tints = 1.0 :: 1.0 :: 0.5 :: 0.25 :: Nil;
        tints |> List.forEach(t -> paint(gl, state, cmdOf({ groups = Scene3d.withGroupTint(Color.rgb(1.0, t, 0.5), g) :: Nil | sceneOf(Nil) }) :: Nil));
        let remade = Render3d.ScenePlan.withRemadeCounts(state#planner, FrameDiagnostics.emptyScene3dCounts())#remadeGroups;
        Assert.assertEq(expected = (3, 1, 0), (timesCalled("texSubImageRgba32f", log), Render3d.GlStatic.sizeOf(state#statics), remade))

    /// 映り込みを辿る物は写しの前と後の 2 回描くが、描いた物の数には 1 回だけ入れる（置いた物・staticGroup の持ち越した行とも）。
    @Test
    def testGlCountsRedrawnItemsOnce(): Unit \ {Assert, IO} =
        let traced = (side: Float64) -> plainBoxAt(side) |> Scene3d.withMaterial(materialOf(0.1) |> Scene3d.withMetallicRoughness(0.0, 0.1) |> Scene3d.withReflections(Scene3d.Reflections.ScreenSpace));
        let kept = Scene3d.staticGroup("traced", List.range(1, 4) |> List.map(k -> (Int32.toString(k), traced(Int32.toFloat64(k)))));
        let state = freshState();
        let gl = recordingGl(freshRecorded());
        let frame = () -> { paint(gl, state, cmdOf({ groups = kept :: Nil | sceneOf(traced(0.0) :: Nil) }) :: Nil); let c = Render3d.Counts.takeCounts(state#counts); (c#instances, c#drawn) };
        let first = frame();
        Assert.assertEq(expected = ((4, 4), (4, 4)), (first, frame()))

    /// GL の描き手は、つないで 1 つの形にした物も 1 つずつ描いた物に数える（置いた物の数と描いた物の数が合う）。
    @Test
    def testGlCountsCombinedItemsAsDrawn(): Unit \ {Assert, IO} =
        let state = freshState();
        let loose = Scene3d.staticGroup("loose", List.range(1, 6) |> List.map(k -> (Int32.toString(k), plainBoxAt(Int32.toFloat64(k)))));
        paint(recordingGl(freshRecorded()), state, cmdOf({ groups = loose :: Nil | sceneOf(Nil) }) :: Nil);
        let c = Render3d.Counts.takeCounts(state#counts);
        Assert.assertEq(expected = (5, 5), (c#instances, c#drawn))

    /// GL の描き手で同じ集まりを色の場面と奥行きの書き出しの場面で描くと、控えは 2 つ（行の決め方が違う）。
    @Test
    def testGlKeepsColorAndDepthRowsApart(): Unit \ {Assert, IO} =
        let gl = recordingGl(freshRecorded());
        let state = freshState();
        let g = town();
        let color = { groups = g :: Nil | sceneOf(Nil) };
        let depth = { groups = g :: Nil | depthScene() };
        paint(gl, state, cmdOf(color) :: cmdOf(depth) :: Nil);
        Assert.assertEq(expected = 2, Render3d.GlStatic.sizeOf(state#statics))

    // ── 先に上げる宣言の集まり ──

    /// 宣言の集まりを先に作る（予算を超える遅い仕事でも何コマかで済む）と、その後に描く時は作らない。
    @Test
    def testPreparedAheadIsNotBuiltAgain(): Unit \ {Assert, IO} = unsafe { Read[Global], Write[Global] } as IO {
        let planner = freshPlanner(Render3d.DrawMode.Instanced);
        let builds = Ref.fresh(Global, 0);
        let now = virtualClock(); let steps = slowSteps(builds, _ -> (), now);
        let cache = clockedCache(now);
        let g = town();
        let readyAt = List.range(1, 10) |> List.map(gen -> Option.nonEmpty(Render3d.StaticRows.prepareAhead(planner, cache, Int32.toInt64(gen), g, "", false, sceneOf(Nil), steps)));
        let drawn = ensureWith(planner, cache, 20i64, g, steps);
        Assert.assertEq(expected = (false, true, 1, 1), (List.head(readyAt) |> Option.getWithDefault(true), List.last(readyAt) |> Option.getWithDefault(false), drawn, Ref.get(builds)))
    }

    /// 先に作り終える前に描くコマが来ると、その作りかけの続きから作り終える（始め直さない）。
    @Test
    def testDrawingFinishesTheAheadWork(): Unit \ {Assert, IO} = unsafe { Read[Global], Write[Global] } as IO {
        let planner = freshPlanner(Render3d.DrawMode.Instanced);
        let meshes = Ref.fresh(Global, 0);
        let now = virtualClock();
        let steps = { prepareMesh = (_: Mesh3d.Mesh3d) -> unsafe { Read[Global], Write[Global] } as IO { advanceMs(now, 4i64); Ref.put(Ref.get(meshes) + 1, meshes) } | countingSteps(Ref.fresh(Global, 0), _ -> checked_ecast(())) };
        let cache = clockedCache(now);
        let g = town();
        let ready = Option.nonEmpty(Render3d.StaticRows.prepareAhead(planner, cache, 1i64, g, "", false, sceneOf(Nil), steps));
        discard ensureWith(planner, cache, 2i64, g, steps);
        Assert.assertEq(expected = (false, 3, 0), (ready, Ref.get(meshes), buildingCountOf(cache)))
    }

    /// GL の描き手は宣言の集まりを先に作り（1 体ごとの値のテクスチャもそこで上げる）、進み具合を 1 / 1 にし、描くコマでは上げ直さない。
    @Test
    def testGlPreloadBuildsGroupsBeforeDrawing(): Unit \ {Assert, IO} =
        let log = freshRecorded();
        let gl = recordingGl(log);
        let state = freshState();
        let g = town();
        let cmd = { groups = () -> g :: Nil, scenes = () -> sceneOf(Nil) :: Nil | Scene3d.preloadCmd("k", () -> Nil) };
        let progress = preloadUntilDone(gl, state, cmd);
        let uploadedAhead = timesCalled("texSubImageRgba32f", log);
        paint(gl, state, cmdOf({ groups = g :: Nil | sceneOf(Nil) }) :: Nil);
        Assert.assertEq(expected = ((1, 1), 1, 1), ((progress#done, progress#total), uploadedAhead, timesCalled("texSubImageRgba32f", log)))

    /// 予算を使い切った後のコマは、ほかの宣言の集まりの作りかけを始めない（最低の時間も渡さない）。
    @Test
    def testPrepareAheadWaitsWhenOverBudget(): Unit \ {Assert, IO} = unsafe { Read[Global], Write[Global] } as IO {
        let planner = freshPlanner(Render3d.DrawMode.Instanced);
        let now = virtualClock(); let steps = slowSteps(Ref.fresh(Global, 0), _ -> (), now);
        let cache = clockedCache(now);
        let ahead = (name: String) -> Option.nonEmpty(Render3d.StaticRows.prepareAhead(planner, cache, 1i64, boxes(name), "", false, sceneOf(Nil), steps));
        let answers = List.map(ahead, "a" :: "b" :: "c" :: Nil);
        Assert.assertEq(expected = (false :: false :: false :: Nil, 1), (answers, buildingCountOf(cache)))
    }

    /// 予算の残りが半分に満たない時は、行を作って置く段（Place）を次のコマへ回す。
    @Test
    def testPlaceWaitsForTheNextFrameWhenLittleIsLeft(): Unit \ {Assert, IO} = unsafe { Read[Global], Write[Global] } as IO {
        let planner = freshPlanner(Render3d.DrawMode.Instanced);
        let builds = Ref.fresh(Global, 0);
        let steps = countingSteps(builds, _ -> ());
        let b = startBuild(planner, false, sceneOf(Nil), town());
        let made = stepBuild(planner, steps, b, () -> 0i64, 2000000i64);
        Assert.assertEq(expected = (None, 0), (made, Ref.get(builds)))
    }

    /// GL の描き手は作り終えた宣言の集まりの形を、置き場の上限で捨てる候補から外す集合に入れる。
    @Test
    def testGlPreloadKeepsGroupMeshes(): Unit \ {Assert, IO} = unsafe { Read[Global], Write[Global] } as IO {
        let state = freshState();
        let cmd = { groups = () -> town() :: Nil, scenes = () -> sceneOf(Nil) :: Nil | Scene3d.preloadCmd("k", () -> Nil) };
        discard preloadUntilDone(recordingGl(freshRecorded()), state, cmd);
        Assert.assertEq(expected = 3, Set.size(Ref.get(state#preloadRef)#meshes))
    }

    /// 宣言 cmd を世代 1 から済むまで（30 コマまで）上げ、最後の進み具合を返す（1 コマの予算は時計で決まるので、遅い機械では何コマかかかる）。
    def preloadUntilDone(gl: GlContext, state: Render3d.GlState.State, cmd: Scene3d.PreloadCmd): Scene3d.PreloadProgress \ IO =
        List.range(1, 31) |> List.foldLeft((last, gen) ->
            if (Scene3d.isPreloaded(last) and last#total > 0) last else Render3d.GlPreload.preload(gl, state, Int32.toInt64(gen), noRegistered, cmd), { done = 0, total = 0 })

    /// 世代を進めずに preloadWithin を繰り返すと、集まりが作り終わる（予算の締めを呼ぶたびに開け直す）。回数は 1 回の予算に見合う（この宣言は 1 集まりなので数回）。
    @Test
    def testGlPreloadWithinFinishesWithoutAdvancingTheGeneration(): Unit \ {Assert, IO} =
        let gl = recordingGl(freshRecorded());
        let state = freshState();
        let cmd = { groups = () -> town() :: Nil, scenes = () -> sceneOf(Nil) :: Nil | Scene3d.preloadCmd("k", () -> Nil) };
        let rounds = List.range(0, 100) |> List.foldLeft((acc, _) -> {
            let (n, last) = acc;
            if (last#total > 0 and last#done >= last#total) acc
            else (n + 1, Render3d.GlPreload.preloadWithin(gl, state, 1i64, noRegistered, cmd, 8))
        }, (0, { done = 0, total = 0 }));
        Assert.assertEq(expected = (true, (1, 1)), (fst(rounds) <= 20, (snd(rounds)#done, snd(rounds)#total)))

    /// preloadWithin が済んだ後は、同じ世代の次の通常の preload が切れた締めを引き継がず、自分の予算を決める（済んだ集まりを作り直さない）。
    @Test
    def testGlPreloadAfterWithinDoesNotInheritTheOpenedBudget(): Unit \ {Assert, IO} =
        let gl = recordingGl(freshRecorded());
        let state = freshState();
        let cmd = { groups = () -> town() :: Nil, scenes = () -> sceneOf(Nil) :: Nil | Scene3d.preloadCmd("k", () -> Nil) };
        discard List.range(0, 100) |> List.foldLeft((last, _) ->
            if (last#total > 0 and last#done >= last#total) last else Render3d.GlPreload.preloadWithin(gl, state, 1i64, noRegistered, cmd, 8), { done = 0, total = 0 });
        let next = Render3d.GlPreload.preload(gl, state, 1i64, noRegistered, cmd);
        Assert.assertEq(expected = (1, 1), (next#done, next#total))

    /// 宣言の groups に同じ名前の集まりが 2 つあると、1 回知らせる。
    @Test
    def testDuplicateGroupNamesWarn(): Unit \ {Assert, IO} =
        let state = freshState();
        let cmd = { groups = () -> town() :: town() :: Nil, scenes = () -> sceneOf(Nil) :: Nil | Scene3d.preloadCmd("k", () -> Nil) };
        let said = stderrOf(() -> discard Render3d.GlPreload.preload(recordingGl(freshRecorded()), state, 1i64, noRegistered, cmd));
        Assert.assertTrue(String.contains(substr = "同じ名前の集まり", said))

    /// 集まりを宣言しない描き手の進み具合は、はじめから済んでいる（0 / 0）。
    @Test
    def testNoGroupsIsAlreadyPreloaded(): Unit \ {Assert, IO} =
        let progress = Render3d.GlPreload.preload(recordingGl(freshRecorded()), freshState(), 1i64, noRegistered, Scene3d.preloadCmd("k", () -> Nil));
        Assert.assertEq(expected = (true, true), (Scene3d.isPreloaded(progress), Scene3d.isPreloaded((Scene3dRenderer.none()#preload)(1i64, noRegistered, Scene3d.preloadCmd("k", () -> Nil)))))

    /// GL のコマの終わりは、形の置き場が捨てた番号を行に持つ集まりだけを外し、ほかの集まりは残す。
    @Test
    def testGlEndFrameDropsOnlyGroupsReadingDroppedMeshes(): Unit \ {Assert, IO} =
        let gl = recordingGl(freshRecorded());
        let state = freshState();
        // WhyNot: a に形の違う物を並べない — GL の計画は繋いだ形で描くので、元の形の番号を行に持たない。
        let a = Scene3d.staticGroup("a", ("1", boxAt(1.0)) :: Nil);
        let b = Scene3d.staticGroup("b", ("grid", Scene3d.meshInstance(gridMesh(2), Mat4.identity()) |> Scene3d.withMaterial(materialOf(0.3))) :: Nil);
        paint(gl, state, cmdOf({ groups = a :: b :: Nil | sceneOf(Nil) }) :: Nil);
        let firstMesh = Scene3d.groupInstancesOf(a) |> List.head |> Option.map(inst -> Scene3d.instanceFieldsOf(inst)#mesh);
        let handle = firstMesh |> Option.map(m -> Render3d.MeshTable.numberOf(state#meshes, 1i64, m)) |> Option.getWithDefault(-1);
        Render3d.GlStatic.endFrame(gl, state#statics, 1i64, Set#{handle});
        Assert.assertEq(expected = 1, Render3d.GlStatic.sizeOf(state#statics))

    // ── 作り終えた集まりは毎コマ prepare されない（Render3d.Preload.stepGroups）──

    def twoPairs(): Vector[(Scene3d.StaticGroup, Scene3d.Scene3dCmd)] = Vector#{(boxes("a"), sceneOf(Nil)), (boxes("b"), sceneOf(Nil))}

    /// prepare が呼ばれた回数を数え、常に作り終えたと答える（入れ物は返さない）。
    def countingPrepare(calls: Ref[Int32, Global]): (Scene3d.StaticGroup, Scene3d.Scene3dCmd) -> Option[Vector[Array[Int64, Global]]] \ IO =
        (_, _) -> unsafe { Read[Global], Write[Global] } as IO { Ref.put(Ref.get(calls) + 1, calls); Some(Vector.empty()) }

    /// 更新の周期に当たらないコマ（gen 1）で、作り終えた組は prepare されない。
    @Test
    def testSettledGroupsAreNotPreparedBetweenRefreshes(): Unit \ {Assert, IO} = unsafe { Read[Global], Write[Global] } as IO {
        let calls = Ref.fresh(Global, 0);
        discard Render3d.Preload.stepGroups(twoPairs(), Set#{0, 1}, Vector.empty(), 1i64, countingPrepare(calls));
        Assert.assertEq(expected = 0, Ref.get(calls))
    }

    /// 作り終えた組を prepare しなくても、進み具合は全部済み（2 / 2）のまま。
    @Test
    def testSettledGroupsStillCountAsDone(): Unit \ {Assert, IO} = unsafe { Read[Global], Write[Global] } as IO {
        let (progress, _, _, _) = Render3d.Preload.stepGroups(twoPairs(), Set#{0, 1}, Vector.empty(), 1i64, countingPrepare(Ref.fresh(Global, 0)));
        Assert.assertEq(expected = (2, 2), (progress#done, progress#total))
    }

    /// まだ作り終えていない組は、周期に当たらないコマでも prepare される。
    @Test
    def testUnsettledGroupsArePreparedEveryFrame(): Unit \ {Assert, IO} = unsafe { Read[Global], Write[Global] } as IO {
        let calls = Ref.fresh(Global, 0);
        discard Render3d.Preload.stepGroups(twoPairs(), Set#{0}, Vector.empty(), 1i64, countingPrepare(calls));
        Assert.assertEq(expected = 1, Ref.get(calls))
    }

    /// 更新の周期に当たるコマ（gen 64）は、作り終えた組も prepare し直す。
    @Test
    def testSettledGroupsAreRefreshedOnTheInterval(): Unit \ {Assert, IO} = unsafe { Read[Global], Write[Global] } as IO {
        let calls = Ref.fresh(Global, 0);
        discard Render3d.Preload.stepGroups(twoPairs(), Set#{0, 1}, Vector.empty(), 64i64, countingPrepare(calls));
        Assert.assertEq(expected = 2, Ref.get(calls))
    }

    /// 更新のコマで捨てられていた組（prepare が None）は、作り終えた組の番号から外れ、次のコマから prepare される。
    @Test
    def testEvictedGroupLeavesSettledOnRefresh(): Unit \ {Assert, IO} =
        let (_, settled, _, _) = Render3d.Preload.stepGroups(twoPairs(), Set#{0, 1}, Vector.empty(), 64i64, (_, _) -> None);
        Assert.assertEq(expected = Set.empty(), settled)

    /// 作り終えた組の lastUsed の入れ物は、prepare せずに毎コマ今の世代になる。
    @Test
    def testKeptCellsAreTouchedEveryFrame(): Unit \ {Assert, IO} = unsafe { Read[Global], Write[Global] } as IO {
        let cell = Array#{0i64} @ Global;
        discard Render3d.Preload.stepGroups(twoPairs(), Set#{0, 1}, Vector#{cell}, 5i64, countingPrepare(Ref.fresh(Global, 0)));
        Assert.assertEq(expected = 5i64, Array.get(0, cell))
    }

    /// GL の描き手は、作り終えた宣言の集まりの形を、描かないコマでも今のコマで使った物にする（置き場の上限で捨てない）。
    @Test
    def testGlPreloadKeepsSettledGroupMeshesUsedEveryFrame(): Unit \ {Assert, IO} =
        let gl = recordingGl(freshRecorded());
        let state = freshState();
        let cmd = { groups = () -> boxes("f1") :: Nil, scenes = () -> sceneOf(Nil) :: Nil | Scene3d.preloadCmd("k", () -> Nil) };
        List.range(1, 40) |> List.forEach(gen -> {
            discard Render3d.GlPreload.preload(gl, state, Int32.toInt64(gen), noRegistered, cmd);
            Render3d.GlRenderer.endFrame(gl, state, Int32.toInt64(gen))
        });
        let lastUsed = Render3d.MeshTable.createdOf(state#meshes) |> Map.valuesOf |> List.map(e -> { let (_, _, used) = e; used }) |> List.toSet;
        Assert.assertEq(expected = Set#{39i64}, lastUsed)

    /// 宣言の key が替わって集まりが宣言から外れると、その形はもう今のコマで使った物にならず、捨てられる側になる。
    @Test
    def testGlGroupsLeavingTheDeclarationAreNoLongerKept(): Unit \ {Assert, IO} =
        let gl = recordingGl(freshRecorded());
        let state = freshState();
        let withGroup = { groups = () -> boxes("f1") :: Nil, scenes = () -> sceneOf(Nil) :: Nil | Scene3d.preloadCmd("k1", () -> Nil) };
        let without = { groups = () -> Nil, scenes = () -> sceneOf(Nil) :: Nil | Scene3d.preloadCmd("k2", () -> Nil) };
        List.range(1, 11) |> List.forEach(gen -> {
            discard Render3d.GlPreload.preload(gl, state, Int32.toInt64(gen), noRegistered, withGroup);
            Render3d.GlRenderer.endFrame(gl, state, Int32.toInt64(gen))
        });
        List.range(11, 21) |> List.forEach(gen -> {
            discard Render3d.GlPreload.preload(gl, state, Int32.toInt64(gen), noRegistered, without);
            Render3d.GlRenderer.endFrame(gl, state, Int32.toInt64(gen))
        });
        let lastUsed = Render3d.MeshTable.createdOf(state#meshes) |> Map.valuesOf |> List.map(e -> { let (_, _, used) = e; used }) |> List.toSet;
        Assert.assertEq(expected = Set#{10i64}, lastUsed)

    /// 更新の周期の 1 つ手前のコマ（gen 63）では、作り終えた組を prepare し直さない。
    @Test
    def testSettledGroupsAreNotRefreshedJustBeforeTheInterval(): Unit \ {Assert, IO} = unsafe { Read[Global], Write[Global] } as IO {
        let calls = Ref.fresh(Global, 0);
        discard Render3d.Preload.stepGroups(twoPairs(), Set#{0, 1}, Vector.empty(), 63i64, countingPrepare(calls));
        Assert.assertEq(expected = 0, Ref.get(calls))
    }

    /// 持ち越しを手放す idle（128 コマ）を超えて回しても、作り終えた集まりの形は今のコマで使った物のまま。
    @Test
    def testGlSettledGroupMeshesSurviveTheIdleSweep(): Unit \ {Assert, IO} =
        let gl = recordingGl(freshRecorded());
        let state = freshState();
        let cmd = { groups = () -> boxes("f1") :: Nil, scenes = () -> sceneOf(Nil) :: Nil | Scene3d.preloadCmd("k", () -> Nil) };
        List.range(1, 301) |> List.forEach(gen -> {
            discard Render3d.GlPreload.preload(gl, state, Int32.toInt64(gen), noRegistered, cmd);
            Render3d.GlRenderer.endFrame(gl, state, Int32.toInt64(gen))
        });
        let lastUsed = Render3d.MeshTable.createdOf(state#meshes) |> Map.valuesOf |> List.map(e -> { let (_, _, used) = e; used }) |> List.toSet;
        Assert.assertEq(expected = Set#{300i64}, lastUsed)
}
