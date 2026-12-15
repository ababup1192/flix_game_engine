// 3D の描き手の 1 コマの数と CPU の区間（Render3d.Counts）。GL を呼ばずに State だけで決まる所。
mod Render3d.TestCounts {
    import java.lang.System
    use Render3d.Counts.{BatchBreak, Counter, Phase}

    def freshState(): Render3d.GlState.State \ IO = Render3d.GlRenderer.fresh({ megabytes = 64, count = 64 }, Render3d.DrawMode.Instanced, Render3d.ShaderLibrary.withoutRecording(Render3dShaders.makeRuntimeProvider()))

    @Test
    def testNewCountersStartAtZero(): Unit \ {Assert, IO} =
        let c = Render3d.Counts.takeCounts(freshState()#counts);
        Assert.assertEq(expected = (0, 0, 0, 0, 0, 0, 0, Nil),
                        (c#meshUploads, c#meshEvictions, c#texture3dUploads, c#mipCopies, List.length(c#materialBuilds), c#jointUploads, c#targetRebuilds, c#cpuPhases))

    @Test
    def testCountedValuesAreTaken(): Unit \ {Assert, IO} =
        let s = Render3d.Counts.freshHolders();
        Render3d.Counts.count(s, Counter.JointUploads, 3);
        Render3d.Counts.count(s, Counter.MipCopies, 1);
        Render3d.Counts.countDrawCall(s, BatchBreak.Mesh);
        let c = Render3d.Counts.takeCounts(s);
        Assert.assertEq(expected = (3, 1, 1), (c#jointUploads, c#mipCopies, c#drawCalls))

    /// draw call を 3 つ（影の地図 1・ビルボード 2）数えると、理由ごとの数の合計が drawCalls と同じ 3 になる。
    @Test
    def testDrawCallsAreCountedByReason(): Unit \ {Assert, IO} =
        let s = Render3d.Counts.freshHolders();
        Render3d.Counts.countDrawCall(s, BatchBreak.ShadowPass);
        Render3d.Counts.countDrawCall(s, BatchBreak.Billboard);
        Render3d.Counts.countDrawCall(s, BatchBreak.Billboard);
        let c = Render3d.Counts.takeCounts(s);
        Assert.assertEq(expected = (3, "shadowPass 1 / billboard 2"),
                        (c#drawCalls, FrameDiagnostics.breaksText(FrameDiagnostics.scene3dBreakList(c#batchBreaks))))

    /// 材質の無い三角形 2 個（同じ形）と骨つきの三角形 1 個の場面は draw call 2 つで、形の batch が mesh・骨つきの batch が skinned。
    @Test
    def testPlainAndSkinnedBatchesAreCountedByReason(): Unit \ {Assert, IO} =
        let s = freshState();
        let gl = Render3d.FakeGl.recordingGl(Render3d.FakeGl.freshRecorded());
        let plain = Scene3d.meshInstance(Render3d.FakeGl.plainTriangle(), Mat4.identity());
        let skinned = Render3d.FakeGl.skinnedAt(Render3d.FakeGl.poseAt(0.0));
        Render3d.FakeGl.paint(gl, s, Render3d.FakeGl.cmdOf(Render3d.FakeGl.sceneOf(plain :: plain :: skinned :: Nil)) :: Nil);
        let c = Render3d.Counts.takeCounts(s#counts);
        Assert.assertEq(expected = (2, "skinned 1 / mesh 1"),
                        (c#drawCalls, FrameDiagnostics.breaksText(FrameDiagnostics.scene3dBreakList(c#batchBreaks))))

    @Test
    def testTakeCountsResetsToZero(): Unit \ {Assert, IO} =
        let s = Render3d.Counts.freshHolders();
        Render3d.Counts.count(s, Counter.MeshUploads, 2);
        Render3d.Counts.timed(s, Phase.Draw, () -> spin(1000i64));
        discard Render3d.Counts.takeCounts(s);
        let c = Render3d.Counts.takeCounts(s);
        Assert.assertEq(expected = (0, Nil), (c#meshUploads, c#cpuPhases))

    @Test
    def testNestedPhaseIsNotCountedTwice(): Unit \ {Assert, IO} = unsafe { Read[Global], Write[Global] } as IO {
        let now = Ref.fresh(Static, 0i64);
        let s = { clock = () -> unsafe { Read[Global], Write[Global] } as IO { Ref.get(now) } | Render3d.Counts.freshHolders() };
        let work = (ns: Int64) -> Ref.put(Ref.get(now) + ns, now);
        Render3d.Counts.timed(s, Phase.Draw, () -> { work(300i64); Render3d.Counts.timed(s, Phase.Split, () -> work(2000000i64)) });
        let c = Render3d.Counts.takeCounts(s);
        let ns = (name: String) -> List.find(p -> fst(p) == name, c#cpuPhases) |> Option.map(snd) |> Option.getWithDefault(0i64);
        Assert.assertEq(expected = (2000000i64, 300i64), (ns("split"), ns("draw")))
    }

    @Test
    def testMaterialBuildsAreTakenInOrder(): Unit \ {Assert, IO} =
        let s = Render3d.Counts.freshHolders();
        Render3d.Counts.noteMaterialBuild(s, "a", FrameDiagnostics.BuildReason.First);
        Render3d.Counts.noteMaterialBuild(s, "b", FrameDiagnostics.BuildReason.First);
        let c = Render3d.Counts.takeCounts(s);
        Assert.assertEq(expected = "a" :: "b" :: Nil, c#materialBuilds |> List.map(b -> b#name))

    @Test
    def testMaterialBuildsResetAfterTake(): Unit \ {Assert, IO} =
        let s = Render3d.Counts.freshHolders();
        Render3d.Counts.noteMaterialBuild(s, "a", FrameDiagnostics.BuildReason.First);
        discard Render3d.Counts.takeCounts(s);
        Assert.assertEq(expected = 0, List.length(Render3d.Counts.takeCounts(s)#materialBuilds))

    // ── 置いた物の内訳（instanceKinds） ──

    def opaqueItem(): Scene3d.Instance3d = Scene3d.meshInstance(Render3d.FakeGl.plainTriangle(), Mat4.identity())

    def glassItem(): Scene3d.Instance3d =
        let m = Scene3d.material({ name = "glass", cycleRate = 0.0, bindings = Nil,
                                   out = ShaderDoc.Out.Fill({ shade = ShaderDoc.Shade.Solid({ r = 0.5, g = 0.5, b = 0.5 }), alpha = ShaderDoc.Field.Const(1.0) }) });
        opaqueItem() |> Scene3d.withMaterial(Scene3d.withAlphaBlend(true, m))

    def skinnedItem(): Scene3d.Instance3d = Render3d.FakeGl.skinnedAt(Render3d.FakeGl.poseAt(0.0))

    /// 不透明 2・半透明 1・骨つき 1 の集まり。
    def town(): Scene3d.StaticGroup =
        Scene3d.staticGroup("town", ("a", opaqueItem()) :: ("b", opaqueItem()) :: ("c", glassItem()) :: ("d", skinnedItem()) :: Nil)

    /// 集まり g と、instances に不透明 1・半透明 1 を置いた場面。
    def sceneOver(g: Scene3d.StaticGroup): Scene3d.Scene3dCmd =
        { groups = g :: Nil | Render3d.FakeGl.sceneOf(opaqueItem() :: glassItem() :: Nil) }

    def kindsOf(scene: Scene3d.Scene3dCmd, on: Bool): FrameDiagnostics.InstanceKinds \ IO =
        let s = Render3d.Counts.freshHolders();
        Render3d.Counts.setEnabled(s, on);
        Render3d.StaticRows.countKinds(s, scene);
        Render3d.Counts.takeCounts(s)#instanceKinds

    // 集まりの持ち越す物は grouped・半透明と骨つきは groupedPerFrame・instances は loose（そのうち不透明で骨の無い物が looseBatchable）。
    @Test
    def testInstanceKindsSplitGroupedPerFrameAndLoose(): Unit \ {Assert, IO} =
        let k = kindsOf(sceneOver(town()), true);
        Assert.assertEq(expected = (2, 2, 2, 1, 0), (k#grouped, k#groupedPerFrame, k#loose, k#looseBatchable, k#multiMesh))

    // withoutItems で外した物は grouped から引かれ、instances に置き直せば loose に入る。
    @Test
    def testRemovedItemMovesFromGroupedToLoose(): Unit \ {Assert, IO} =
        let g = Scene3d.withoutItems(Set#{"a"}, town());
        let scene = { instances = opaqueItem() :: opaqueItem() :: glassItem() :: Nil | sceneOver(g) };
        let k = kindsOf(scene, true);
        Assert.assertEq(expected = (1, 2, 3, 2), (k#grouped, k#groupedPerFrame, k#loose, k#looseBatchable))

    // 診断を切っている間は looseBatchable だけ数えない（ほかの内訳は instances と同じく毎コマ数える）。
    @Test
    def testLooseBatchableIsOnlyCountedWhileDiagnosticsAreOn(): Unit \ {Assert, IO} =
        let scene = sceneOver(town());
        let off = kindsOf(scene, false);
        let on = kindsOf(scene, true);
        Assert.assertEq(expected = ((2, 2, 2, 0), (2, 2, 2, 1)),
                        ((off#grouped, off#groupedPerFrame, off#loose, off#looseBatchable), (on#grouped, on#groupedPerFrame, on#loose, on#looseBatchable)))

    // 内訳の和は、今までの instances の数え方（GL の itemCountOf + MultiMesh）と同じ。
    @Test
    def testKindsAddUpToTheOldInstanceCount(): Unit \ {Assert, IO} =
        let scene = sceneOver(Scene3d.withoutItems(Set#{"b"}, town()));
        let k = kindsOf(scene, true);
        Assert.assertEq(expected = Render3d.StaticRows.itemCountOf(scene) + Render3d.StaticRows.multiMeshCountOf(scene),
                        k#grouped + k#groupedPerFrame + k#loose + k#multiMesh)

    // 同じ集まりの値を続けて渡すと分ける関数は 1 回しか走らず、別の値の集まりは分け直す。
    @Test
    def testSameGroupIsSplitOnceThenHitsTheCache(): Unit \ {Assert, IO} = unsafe { Read[Global], Write[Global] } as IO {
        let cache = IdentityCache.fresh();
        let runs = Ref.fresh(Static, 0);
        let split = (_: Scene3d.StaticGroup) -> unsafe { Read[Global], Write[Global] } as IO { Ref.put(Ref.get(runs) + 1, runs); (7, 3) };
        let g = town();
        let first = Render3d.StaticRows.cachedSplit(cache, split, g);
        let again = Render3d.StaticRows.cachedSplit(cache, split, g);
        discard Render3d.StaticRows.cachedSplit(cache, split, town());
        Assert.assertEq(expected = ((7, 3), (7, 3), 2), (first, again, Ref.get(runs)))
    }

    // GL の描き手を通した内訳は、場面だけから出した内訳と同じ（WebGPU も同じ関数を通る）。
    @Test
    def testGlPaintCountsTheSameKinds(): Unit \ {Assert, IO} =
        let s = freshState();
        Render3d.Counts.setEnabled(s#counts, true);
        let gl = Render3d.FakeGl.recordingGl(Render3d.FakeGl.freshRecorded());
        let scene = sceneOver(town());
        Render3d.FakeGl.paint(gl, s, Render3d.FakeGl.cmdOf(scene) :: Nil);
        let c = Render3d.Counts.takeCounts(s#counts);
        let k = kindsOf(scene, true);
        let painted = c#instanceKinds;
        Assert.assertEq(expected = ((k#grouped, k#groupedPerFrame, k#loose, k#looseBatchable, k#multiMesh), 6),
                        ((painted#grouped, painted#groupedPerFrame, painted#loose, painted#looseBatchable, painted#multiMesh), c#instances))

    /// ns ナノ秒以上を過ごす。
    def spin(ns: Int64): Unit \ IO =
        spinUntil(System.nanoTime() + ns)

    def spinUntil(deadline: Int64): Unit \ IO =
        if (System.nanoTime() >= deadline) () else spinUntil(deadline)
}
