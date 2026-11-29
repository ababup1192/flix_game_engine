// 3D の描き手の 1 コマの数と CPU の区間（Render3d.Counts）。GL を呼ばずに State だけで決まる所。
mod Render3d.TestCounts {
    import java.lang.System
    use Render3d.Counts.{BatchBreak, Counter, Phase}

    def freshState(): Render3d.State \ IO = Render3d.fresh({ megabytes = 64, count = 64 }, Render3d.DrawMode.Instanced, Render3d.ShaderLibrary.withoutRecording(Render3dShaders.makeRuntimeProvider()))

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
    def testNestedPhaseIsNotCountedTwice(): Unit \ {Assert, IO} =
        let now = Ref.fresh(Static, 0i64);
        let s = { clock = () -> Ref.get(now) | Render3d.Counts.freshHolders() };
        let work = (ns: Int64) -> Ref.put(Ref.get(now) + ns, now);
        Render3d.Counts.timed(s, Phase.Draw, () -> { work(300i64); Render3d.Counts.timed(s, Phase.Split, () -> work(2000000i64)) });
        let c = Render3d.Counts.takeCounts(s);
        let ns = (name: String) -> List.find(p -> fst(p) == name, c#cpuPhases) |> Option.map(snd) |> Option.getWithDefault(0i64);
        Assert.assertEq(expected = (2000000i64, 300i64), (ns("split"), ns("draw")))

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

    /// ns ナノ秒以上を過ごす。
    def spin(ns: Int64): Unit \ IO =
        spinUntil(System.nanoTime() + ns)

    def spinUntil(deadline: Int64): Unit \ IO =
        if (System.nanoTime() >= deadline) () else spinUntil(deadline)
}
