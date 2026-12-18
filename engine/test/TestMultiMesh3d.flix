// 同じ形をたくさん置く物（MultiMesh3d）の作り方・境界・材質・1 体ずつへの作り直しと、場面の描く物の数え方（Scene3d.instancesOf・hasDrawnInstance）。
mod TestMultiMesh3d {
    import java.lang.IllegalStateException
    import java.lang.Object
    import java.util.Objects

    def box(): Mesh3d.Mesh3d =
        Mesh3d.fromPolygons({ points = Vec3.v3(-0.5, -0.5, -0.5) :: Vec3.v3(0.5, -0.5, -0.5) :: Vec3.v3(0.5, 0.5, 0.5) :: Nil, color = Color.rgb(1.0, 1.0, 1.0) } :: Nil)

    // i 体目: 回して軸ごとに伸ばし、格子に置いた行列。
    def worldAt(i: Int32): Mat4.Mat4 =
        let f = Int32.toFloat64(i);
        Mat4.mul(Mat4.translate(Vec3.v3(f * 2.0 - 5.0, 0.5 * f, 3.0 - f)), Mat4.mul(Mat4.rotateY(0.7 * f), Mat4.scale(Vec3.v3(1.0 + 0.1 * f, 0.5, 2.0))))

    def crowd(n: Int32): MultiMesh3d.MultiMesh3d = MultiMesh3d.build(box(), n, worldAt)

    /// 個体とフレームの最後の入力まで使い、どちらが上限を超えても値の欠落を許さない。
    @Test
    def testMotionInputLimitsPreserveMatrices(): Unit \ Assert = region rc {
        let zero = MultiMesh3d.Signal.F(0.0);
        let one = MultiMesh3d.Signal.F(1.0);
        let verifyInputs = (n,m) -> {
            let make = MultiMesh3d.animated(rc, {mesh=box(), count=1, material=glass(), seed=_ -> 10.0, color=_ -> Color.rgb(1.0,1.0,1.0)},
                (item, frame) -> {
                    let fixed = Vector.range(0,n) |> Vector.map(i -> item(x -> x + Int32.toFloat64(i)));
                    let changing = Vector.range(0,m) |> Vector.map(i -> frame(t -> t - Int32.toFloat64(i)));
                    pickLast -> {
                        let x = if (pickLast) Vector.get(n-1,fixed) else Vector.foldLeft((a,b) -> a+b,zero,fixed);
                        let y = if (pickLast) Vector.get(m-1,changing) else Vector.foldLeft((a,b) -> a+b,zero,changing);
                        {position=(x,y,x+y),rotation=(zero,zero,zero),scale=(one,one,one)}
                    }
                });
            let last = make(true)(7.0);
            Assert.assertTrue(Option.isEmpty(MultiMesh3d.Backend.blocksOf(last)#cpuMotion));
            let x = 9.0 + Int32.toFloat64(n);
            let y = 8.0 - Int32.toFloat64(m);
            let expectedAt = (a,b) -> MultiMesh3d.fieldsOf(MultiMesh3d.build(box(),1,_ -> Mat4.translate(Vec3.v3(a,b,a+b))))#transforms;
            Assert.assertEq(expected=expectedAt(x,y),MultiMesh3d.fieldsOf(last)#transforms);
            let mm = make(false)(7.0);
            Assert.assertEq(expected=expectedAt((x+10.0)*Int32.toFloat64(n)*0.5,(y+7.0)*Int32.toFloat64(m)*0.5),MultiMesh3d.fieldsOf(mm)#transforms);
            let backend = MultiMesh3d.Backend.blocksOf(mm);
            Assert.assertEq(expected=n <= 9 and m <= 4,Option.isEmpty(backend#cpuMotion) and Option.isEmpty(backend#bounds));
            Assert.assertEq(expected=n > 9 or m > 4,Option.nonEmpty(backend#cpuMotion))
        };
        verifyInputs(9,4);
        verifyInputs(10,4);
        verifyInputs(9,5)
    }

    def movingLine(): MultiMesh3d.MultiMesh3d = region rc {
        let zero = MultiMesh3d.Signal.F(0.0);
        let one = MultiMesh3d.Signal.F(1.0);
        let make = MultiMesh3d.animated(rc, {mesh=box(), count=259, material=glass(),
            color=_ -> Color.rgb(1.0,1.0,1.0), seed=Int32.toFloat64}, (item, frame) -> {
                let x = item(i -> i);
                let time = frame(t -> t);
                _ -> {position=(x+time,zero,zero), rotation=(zero,zero,zero), scale=(one,one,one)}
            });
        make(())(4.0)
    }

    @Test
    def testAnimatedPatchAcrossBlockBoundary(): Unit \ Assert =
        let mm = MultiMesh3d.withTransformsIn({start=255,end=257},worldAt,movingLine());
        let rows = MultiMesh3d.fieldsOf(mm)#transforms;
        let x = i -> Vector.get(i*12+3,rows);
        Assert.assertEq(expected=(258.0,505.0,507.0,261.0,262.0), (x(254),x(255),x(256),x(257),x(258)))

    @Test
    def testAnimatedReplacementKeepsStyleAndNewBounds(): Unit \ Assert =
        let original = movingLine();
        let mm = MultiMesh3d.withTransforms(worldAt,original);
        let actual = MultiMesh3d.fieldsOf(mm);
        let expectedMesh = MultiMesh3d.fieldsOf(crowd(259));
        Assert.assertEq(expected=(expectedMesh#transforms,boundsOf(crowd(259)),MultiMesh3d.fieldsOf(original)#colors,false,true),
            (actual#transforms,boundsOf(mm),actual#colors,actual#castShadows,Option.nonEmpty(MultiMesh3d.Backend.blocksOf(mm)#cpuMotion)))

    /// 時刻と操作だけが変わる時は seed のブロックを共有し、CPU からは動いた行列を読める。
    @Test
    def testAnimatedInstancesShareSeeds(): Unit \ {Assert, IO} = region rc {
        let zero = MultiMesh3d.Signal.F(0.0);
        let one = MultiMesh3d.Signal.F(1.0);
        let animate = MultiMesh3d.animated(rc, {mesh=box(), count=257, material=glass(), color=_ -> Color.rgb(0.8,0.7,0.6),
            seed=i -> {x=Int32.toFloat64(i), y=2.0, z=3.0}}, (item, frame) -> {
                let x = item(s -> s#x);
                let y = item(s -> s#y);
                let z = item(s -> s#z);
                let time = frame(f -> f#time);
                let turn = frame(f -> f#turn);
                moving -> {position=(if (moving) x+time else x,y,z),
                    rotation=(zero,if (moving) turn else zero,zero), scale=(one,one,one+one)}
            });
        let sample = animate(true);
        let first = sample({time=0.0,turn=0.0});
        let next = sample({time=4.0,turn=0.5});
        let last = mm -> unchecked_cast(Vector.get(1,MultiMesh3d.Backend.blocksOf(mm)#transforms)#rows as Object);
        let expectedMesh = MultiMesh3d.build(box(),257,i -> Mat4.trs(Vec3.v3(Int32.toFloat64(i)+4.0,2.0,3.0),Vec3.v3(0.0,0.5,0.0),Vec3.v3(1.0,1.0,2.0)));
        Assert.assertEq(expected=(true,true,false,MultiMesh3d.fieldsOf(expectedMesh)#transforms),
            (Objects.equals(last(first),last(next)),Option.isEmpty(MultiMesh3d.Backend.blocksOf(next)#bounds),
             MultiMesh3d.Backend.blocksOf(next)#castShadows,MultiMesh3d.fieldsOf(next)#transforms));
        let shadow = MultiMesh3d.withCastShadows(true, next);
        Assert.assertTrue(Option.nonEmpty(MultiMesh3d.Backend.blocksOf(shadow)#cpuMotion));
        Assert.assertEq(expected = MultiMesh3d.fieldsOf(next)#transforms, MultiMesh3d.fieldsOf(shadow)#transforms);
        let fixed = animate(false);
        let a = fixed({time=0.0,turn=0.0});
        let b = fixed({time=3.0,turn=0.8});
        Assert.assertTrue(Objects.equals(last(a),last(b)) and not Option.isEmpty(MultiMesh3d.Backend.blocksOf(a)#bounds))
    }

    /// 境目をまたぐ範囲を更新しても元の行列は変わらず、範囲外のブロックは参照を共有する。
    @Test
    def testPatchAcrossBlocks(): Unit \ {Assert, IO} =
        let base = crowd(1025);
        let world = (i: Int32) -> Mat4.translate(Vec3.v3(0.0, Int32.toFloat64(i), -5.0));
        let updated = base |> MultiMesh3d.withTransformsIn({ start = 511, end = 513 }, world);
        let expectedMesh = MultiMesh3d.build(box(), 1025, i -> if (i == 511 or i == 512) world(i) else worldAt(i));
        let rows = (mm: MultiMesh3d.MultiMesh3d) -> MultiMesh3d.fieldsOf(mm)#transforms;
        let block = (mm: MultiMesh3d.MultiMesh3d, i: Int32) -> unchecked_cast(Vector.get(i, MultiMesh3d.Backend.blocksOf(mm)#transforms)#rows as Object);
        Assert.assertTrue(Objects.equals(block(base, 0), block(updated, 0)));
        Assert.assertTrue(Objects.equals(block(base, 3), block(updated, 3)));
        Assert.assertTrue(Objects.equals(block(base, 4), block(updated, 4)));
        Assert.assertEq(expected = rows(crowd(1025)), rows(base));
        Assert.assertEq(expected = (rows(expectedMesh), boundsOf(expectedMesh)), (rows(updated), boundsOf(updated)))

    /// ブロックを 3 等分した余りが 0・1・2 のときも、行列の順序と境界が逐次更新と一致する。
    @Test
    def testFullUpdatePreservesBlockOrderAndBounds(): Unit \ Assert =
        foreach (n <- 8192 :: 8448 :: 8449 :: Nil) {
            let base = MultiMesh3d.build(box(), n, _ -> worldAt(0));
            let serial = base |> MultiMesh3d.withTransformsIn({ start = 1, end = n }, worldAt);
            let full = base |> MultiMesh3d.withTransforms(worldAt);
            let rows = (mm: MultiMesh3d.MultiMesh3d) -> MultiMesh3d.fieldsOf(mm)#transforms;
            Assert.assertEq(expected = (rows(serial), boundsOf(serial)), (rows(full), boundsOf(full)))
        }

    /// 先頭の区間で失敗しても呼び出し元が元の例外を受け取る。
    @Test
    def testParallelBuildPropagatesFailure(): Unit \ {Assert, IO} =
        let failure = new IllegalStateException("worldOf");
        let world = i -> if (i == 0) unsafe IO { throw failure } else worldAt(i);
        let caught = try { Ok(MultiMesh3d.build(box(), 8192, world)) } catch {
            case e: IllegalStateException => Err(e)
        };
        Assert.assertTrue(match caught {
            case Err(e) => Objects.equals(e, failure)
            case Ok(_) => false
        })

    @Test
    def testCollectKeepsOrder(): Unit \ {Assert, IO} =
        List.forEach(n -> {
            let ns = List.range(0, n);
            let build = i -> MultiMesh3d.build(box(), i, worldAt);
            let parts = ns |> List.map(i -> () -> List#{build(i), build(i + 1)});
            let counts = MultiMesh3d.collect(parts) |> List.map(MultiMesh3d.countOf);
            Assert.assertEq(expected = List.flatMap(i -> List#{i, i + 1}, ns), counts)
        }, List#{0, 1, 2, 3, 4, 5, 11})

    @Test
    def testCollectPropagatesFailure(): Unit \ {Assert, IO} =
        let failure = new IllegalStateException("group");
        let caught = try {
            Ok(MultiMesh3d.collect(List#{() -> Nil, () -> unsafe IO { throw failure }, () -> Nil}))
        } catch {
            case e: IllegalStateException => Err(e)
        };
        Assert.assertTrue(match caught {
            case Err(e) => Objects.equals(e, failure)
            case Ok(_) => false
        })

    /// 部品別に build した時と同じ順番・変換・境界になり、空の群れも作れる。
    @Test
    def testSharedParts(): Unit \ {Assert, IO} =
        let mesh = box();
        let offset = Mat4.translate(Vec3.v3(0.5, 1.0, 2.0));
        let parts = n -> MultiMesh3d.buildParts(n, worldAt, part ->
            List#{part(mesh, (_, m) -> m), part(mesh, (_, m) -> Mat4.mul(m, offset))});
        List.forEach(n -> {
            let expected = List#{MultiMesh3d.build(mesh, n, worldAt),
                                  MultiMesh3d.build(mesh, n, i -> Mat4.mul(worldAt(i), offset))};
            let snapshot = group -> {
                let fields = MultiMesh3d.fieldsOf(group);
                (MultiMesh3d.countOf(group), boundsOf(group), fields#transforms)
            };
            Assert.assertEq(expected = List.map(snapshot, expected), List.map(snapshot, parts(n)))
        }, List#{-1, 0, 1, 257, 513, 8192, 8195})

    /// 最後の 1 体を外へ動かし、元へ戻すと全体の境界も元へ戻る。
    @Test
    def testLastBlockShrinks(): Unit \ {Assert, IO} =
        let base = crowd(513);
        let far = base |> MultiMesh3d.withTransformsIn({ start = 512, end = 999 }, _ -> Mat4.translate(Vec3.v3(50000.0, 0.0, 0.0)));
        let back = far |> MultiMesh3d.withTransformsIn({ start = 512, end = 513 }, worldAt);
        Assert.assertTrue(boundsOf(far) != boundsOf(base));
        Assert.assertEq(expected = (513, boundsOf(base)), (MultiMesh3d.countOf(back), boundsOf(back)))

    @Test
    def testVisibleBlocksKeepTailColors(): Unit \ Assert =
        let mesh = MultiMesh3d.build(box(), 513, i -> Mat4.translate(Vec3.v3(Int32.toFloat64(i), 0.0, 0.0)))
            |> MultiMesh3d.withColors(i -> Color.rgb(Int32.toFloat64(i) / 512.0, 0.5, 1.0))
            |> MultiMesh3d.withMaterial(glass());
        let kept = MultiMesh3d.Backend.visibleBlocks(b -> b#min#x > 500.0, mesh);
        Assert.assertEq(expected = Some((1, 1.0)), Option.map(mm ->
            (MultiMesh3d.countOf(mm), MultiMesh3d.colorAt(MultiMesh3d.fieldsOf(mm)#colors, 0)#r), kept))

    @Test
    def testVisibleBlocksPreserveDisjointRgbAndSource(): Unit \ Assert =
        let mesh = MultiMesh3d.build(box(), 1026, i -> Mat4.translate(Vec3.v3(Int32.toFloat64(i), 0.0, 0.0)))
            |> MultiMesh3d.withColors(i -> Color.rgb(Int32.toFloat64(i) / 2048.0, 0.25, 0.75));
        let kept = MultiMesh3d.Backend.visibleBlocks(b -> b#max#x < 300.0 or
            (b#min#x > 500.0 and b#max#x < 800.0) or b#min#x > 1000.0, mesh);
        let rgb = (mm, i) -> {
            let c = MultiMesh3d.colorAt(MultiMesh3d.Backend.blocksOf(mm)#colors, i);
            (c#r, c#g, c#b)
        };
        Assert.assertEq(expected = (Some((514, rgb(mesh, 0), rgb(mesh, 512), rgb(mesh, 1025))), (0.125, 0.25, 0.75)),
            (Option.map(mm -> (MultiMesh3d.countOf(mm), rgb(mm, 0), rgb(mm, 256), rgb(mm, 513)), kept), rgb(mesh, 256)))

    def glass(): Scene3d.Material3d =
        Scene3d.material({ name = "glass", cycleRate = 0.0, bindings = Nil,
                           out = ShaderDoc.Out.Fill({ shade = ShaderDoc.Shade.Solid({ r = 0.2, g = 0.5, b = 0.9 }), alpha = ShaderDoc.Field.Const(0.5) }) })
            |> Scene3d.withAlphaBlend(true)

    /// 体の数は build の数・並びは 1 体 12 個で、i 体目の行列の上の 3 行と同じ。
    @Test
    def testBuildKeepsTheTopThreeRows(): Unit \ Assert =
        let mm = crowd(5);
        let rows = (i: Int32) -> Mat4.asRows(worldAt(i)) |> Vector.toList |> List.take(12);
        let held = (i: Int32) -> MultiMesh3d.fieldsOf(mm)#transforms |> Vector.toList |> List.drop(i * 12) |> List.take(12);
        Assert.assertEq(expected = (5, rows(0), rows(4)), (MultiMesh3d.countOf(mm), held(0), held(4)))

    /// 0 体と負の数は 0 体・境界は無い。
    @Test
    def testZeroOrNegativeCountIsEmpty(): Unit \ Assert =
        Assert.assertEq(expected = (0, 0, true), (MultiMesh3d.countOf(crowd(0)), MultiMesh3d.countOf(crowd(-3)), Option.isEmpty(MultiMesh3d.fieldsOf(crowd(0))#bounds)))

    /// 群れ全体の境界は、どの体の形の角も中に含む。
    @Test
    def testBoundsHoldEveryCorner(): Unit \ Assert =
        let mm = crowd(7);
        let corners = List.range(0, 7) |> List.flatMap(i -> Mesh3d.cornersOf(Mesh3d.bounds(box())) |> List.map(Mat4.apply(worldAt(i))));
        let inside = (b: Mesh3d.Bounds, p: Vec3.Vec3) ->
            p#x >= b#min#x and p#y >= b#min#y and p#z >= b#min#z and p#x <= b#max#x and p#y <= b#max#y and p#z <= b#max#z;
        let held = MultiMesh3d.fieldsOf(mm)#bounds |> Option.map(b -> List.forAll(inside(b), corners));
        Assert.assertEq(expected = Some(true), held)

    /// 原点から離れた形を反転・拡縮しても、境界の中心は形の中心を変換した点になる。
    @Test
    def testBoundsWithOffsetCenter(): Unit \ Assert =
        let points = Vec3.v3(2.0, 4.0, 10.0) :: Vec3.v3(4.0, 4.0, 10.0) :: Vec3.v3(4.0, 8.0, 14.0) :: Nil;
        let mesh = Mesh3d.fromPolygons({ points = points, color = Color.rgb(1.0, 1.0, 1.0) } :: Nil);
        let world = Mat4.trs(Vec3.v3(10.0, 20.0, 30.0), Vec3.v3(0.0, 0.0, 0.0), Vec3.v3(1.0, -2.0, 2.0));
        // 中心 (3, 6, 12) は (13, 8, 54) に移り、半径は 3 × 3 = 9。
        let mm = MultiMesh3d.build(mesh, 1, _ -> world);
        Assert.assertEq(expected = Some((4.0, -1.0, 45.0, 22.0, 17.0, 63.0)), boundsOf(mm))

    /// 半透明の材質は、blend を落とした材質で持ち、頼まれた事を残す。不透明の材質はそのまま。
    @Test
    def testBlendIsDroppedOnceAndRemembered(): Unit \ Assert =
        let seeThrough = MultiMesh3d.fieldsOf(crowd(2) |> MultiMesh3d.withMaterial(glass()));
        let opaque = MultiMesh3d.fieldsOf(crowd(2) |> MultiMesh3d.withMaterial(Scene3d.withAlphaBlend(false, glass())));
        let blendOf = (r: MultiMesh3d.MultiMeshFields) -> r#material |> Option.map(m -> Scene3d.materialFieldsOf(m)#blend);
        Assert.assertEq(expected = (Some(false), true, Some(false), false), (blendOf(seeThrough), seeThrough#blendRequested, blendOf(opaque), opaque#blendRequested))

    /// 1 体ずつに作り直した物は、行列・色・材質が build と withColors と withMaterial のとおり。
    @Test
    def testToInstancesRebuildsEachOne(): Unit \ Assert =
        let colorOf = (i: Int32) -> Color.rgb(0.1 * Int32.toFloat64(i), 0.5, 1.0);
        let mm = crowd(3) |> MultiMesh3d.withColors(colorOf) |> MultiMesh3d.withMaterial(glass());
        let fields = MultiMesh3d.toInstances(mm) |> List.map(Scene3d.instanceFieldsOf);
        let worlds = fields |> List.map(f -> Mat4.asRows(f#world));
        let tints = fields |> List.map(f -> (f#tint#r, f#tint#g, f#tint#b));
        let blends = fields |> List.map(f -> f#material |> Option.map(m -> Scene3d.materialFieldsOf(m)#blend));
        Assert.assertEq(expected = (List.range(0, 3) |> List.map(i -> Mat4.asRows(worldAt(i))), List.range(0, 3) |> List.map(colorOf) |> List.map(c -> (c#r, c#g, c#b)), List.repeat(3, Some(false))),
                        (worlds, tints, blends))

    /// 場面の描く物の全部は、instances・集まりの物・MultiMesh の体の順。
    @Test
    def testInstancesOfPutsMultiMeshesLast(): Unit \ Assert =
        let camera = { eye = Vec3.zero(), yaw = 0.0, pitch = 0.0, fovY = 1.0, near = 0.1, far = 100.0, lensShift = Vec2.zero(), roll = 0.0 };
        let one = Scene3d.meshInstance(box(), Mat4.translate(Vec3.v3(9.0, 9.0, 9.0)));
        let group = Scene3d.staticGroup("g", ("a", one) :: Nil);
        let scene = { instances = one :: Nil, groups = group :: Nil, multiMeshes = crowd(2) :: Nil | Scene3d.scene(camera, Vec2.v2(64.0, 64.0)) };
        let worlds = Scene3d.instancesOf(scene) |> List.map(i -> Vector.get(3, Mat4.asRows(Scene3d.instanceFieldsOf(i)#world)));
        Assert.assertEq(expected = 9.0 :: 9.0 :: -5.0 :: -3.0 :: Nil, worlds)

    /// MultiMesh だけの場面は描く物がある（影を落とす光が場面を見る）。0 体の MultiMesh だけなら無い。
    @Test
    def testMultiMeshOnlySceneHasDrawnInstance(): Unit \ Assert =
        let camera = { eye = Vec3.zero(), yaw = 0.0, pitch = 0.0, fovY = 1.0, near = 0.1, far = 100.0, lensShift = Vec2.zero(), roll = 0.0 };
        let sceneWith = (mm: MultiMesh3d.MultiMesh3d) -> { multiMeshes = mm :: Nil | Scene3d.scene(camera, Vec2.v2(64.0, 64.0)) };
        Assert.assertEq(expected = (true, false), (Scene3d.Backend.hasDrawnInstance(sceneWith(crowd(1))), Scene3d.Backend.hasDrawnInstance(sceneWith(crowd(0)))))

    def castsOf(is: List[Scene3d.Instance3d]): List[Bool] = is |> List.map(i -> Scene3d.instanceFieldsOf(i)#castShadows)

    /// 群れは既定で影を落とし、withCastShadows(false) で偽になる。withColors・withMaterial を通しても値が残る。
    @Test
    def testCastShadowsDefaultsToTrueAndSurvivesOtherSetters(): Unit \ Assert =
        let quiet = crowd(2) |> MultiMesh3d.withCastShadows(false);
        let through = quiet |> MultiMesh3d.withColors(_ -> Color.rgb(1.0, 0.0, 0.0)) |> MultiMesh3d.withMaterial(glass());
        Assert.assertEq(expected = (true, false, false), (MultiMesh3d.fieldsOf(crowd(2))#castShadows, MultiMesh3d.fieldsOf(quiet)#castShadows, MultiMesh3d.fieldsOf(through)#castShadows))

    /// 偽は 1 体（headOf）・1 体ずつの作り直し（toInstances）・場面が開いた全 instance（instancesOf）の全部に届く。真は今どおり全部真。
    @Test
    def testCastShadowsReachesHeadAndEveryInstance(): Unit \ Assert =
        let quiet = crowd(3) |> MultiMesh3d.withCastShadows(false);
        let camera = { eye = Vec3.zero(), yaw = 0.0, pitch = 0.0, fovY = 1.0, near = 0.1, far = 100.0, lensShift = Vec2.zero(), roll = 0.0 };
        let opened = (mm: MultiMesh3d.MultiMesh3d) -> Scene3d.instancesOf({ multiMeshes = mm :: Nil | Scene3d.scene(camera, Vec2.v2(64.0, 64.0)) });
        Assert.assertEq(expected = (List.repeat(1, false), List.repeat(3, false), List.repeat(3, false), List.repeat(3, true)),
                        (castsOf(MultiMesh3d.headOf(quiet) :: Nil), castsOf(MultiMesh3d.toInstances(quiet)), castsOf(opened(quiet)), castsOf(MultiMesh3d.toInstances(crowd(3)))))

    def boundsOf(mm: MultiMesh3d.MultiMesh3d): Option[(Float64, Float64, Float64, Float64, Float64, Float64)] =
        MultiMesh3d.fieldsOf(mm)#bounds |> Option.map(b -> (b#min#x, b#min#y, b#min#z, b#max#x, b#max#y, b#max#z))

    /// 色を共有したまま影と材質の指定を保ち、境界は移動先に合わせて作り直す。
    @Test
    def testTransformUpdateRetainsStyle(): Unit \ {Assert, IO} =
        let mm = crowd(4) |> MultiMesh3d.withColors(i -> Color.rgb(0.2, Int32.toFloat64(i), 1.0))
            |> MultiMesh3d.withMaterial(glass()) |> MultiMesh3d.withCastShadows(false);
        let changed = mm |> MultiMesh3d.withTransforms(_ -> Mat4.identity());
        let colorsOf = (m: MultiMesh3d.MultiMesh3d) -> Option.getWithDefault(Vector.empty(), MultiMesh3d.fieldsOf(m)#colors);
        let r = MultiMesh3d.fieldsOf(changed);
        let expected = MultiMesh3d.build(box(), 4, _ -> Mat4.identity());
        Assert.assertTrue(Objects.equals(unchecked_cast(colorsOf(mm) as Object), unchecked_cast(colorsOf(changed) as Object)));
        Assert.assertEq(expected = (MultiMesh3d.fieldsOf(expected)#transforms, boundsOf(expected), false, true, Some(false)),
            (r#transforms, boundsOf(changed), r#castShadows, r#blendRequested, Option.map(m -> Scene3d.materialFieldsOf(m)#blend, r#material)))

    /// 範囲の外は評価しない。部分更新を重ねて境界を広げた後、元の境界に戻せる。
    @Test
    def testTransformRange(): Unit \ Assert =
        let base = crowd(5);
        let move = (i: Int32) -> if (i == 3 or i == 4) worldAt(100 + i) else bug!("unexpected index");
        let far = base |> MultiMesh3d.withTransformsIn({start = 3, end = 10}, move);
        let restored = far |> MultiMesh3d.withTransformsIn({start = 3, end = 5}, worldAt)
            |> MultiMesh3d.withTransformsIn({start = -1, end = 0}, move)
            |> MultiMesh3d.withTransformsIn({start = 2, end = 1}, move);
        let rows = (m: MultiMesh3d.MultiMesh3d) -> (MultiMesh3d.fieldsOf(m)#transforms, boundsOf(m));
        let expected = MultiMesh3d.build(box(), 5, i -> if (i < 3) worldAt(i) else move(i));
        Assert.assertEq(expected = (rows(crowd(5)), rows(expected), rows(crowd(5))), (rows(base), rows(far), rows(restored)))

    /// withCastShadows を掛け直しても transforms と colors の参照は変わらない（描き手の控えの鍵）。
    @Test
    def testCastShadowsKeepsVectorReferences(): Unit \ {Assert, IO} =
        let mm = crowd(2) |> MultiMesh3d.withColors(_ -> Color.rgb(1.0, 0.0, 0.0));
        let again = mm |> MultiMesh3d.withCastShadows(false) |> MultiMesh3d.withCastShadows(true);
        let same = (a: Vector[Float64], b: Vector[Float64]) -> Objects.equals(unchecked_cast(a as Object), unchecked_cast(b as Object));
        let colorsOf = (m: MultiMesh3d.MultiMesh3d) -> Option.getWithDefault(Vector.empty(), MultiMesh3d.fieldsOf(m)#colors);
        Assert.assertEq(expected = (true, true), (same(MultiMesh3d.fieldsOf(mm)#transforms, MultiMesh3d.fieldsOf(again)#transforms), same(colorsOf(mm), colorsOf(again))))
}
