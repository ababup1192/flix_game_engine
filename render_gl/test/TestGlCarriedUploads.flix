// TestGlCarriedUploads — GL の描き手が持ち越した集まり（staticGroup）の行を、2 コマ目から行ごとに確かめずに上げても、
// 形と材質の絵を今のコマで使った物にし、捨てられた絵は次のコマで上げ直し、描いた物の数が 1 コマ目と同じ事を、記録の GL（Render3d.FakeGl）で固定する。
mod Render3d.TestGlCarriedUploads {
    use Render3d.FakeGl.{charsTexture, cmdOf, dest, freshRecorded, freshState, paintNumbered, plainTriangle, recordingGl, sceneOf, stderrOf}

    import fge.gl.GlContext

    /// u の右の角まで絵を貼った三角形。
    def uvTriangle(u: Float64): Mesh3d.Mesh3d = match Mesh3d.withUvs(Vector#{ 0.0, 0.0, u, 0.0, 0.0, 1.0 }, plainTriangle()) {
        case Ok(m)  => m
        case Err(e) => bug!(e)
    }

    def wallAt(u: Float64, x: Float64): Scene3d.Instance3d =
        Scene3d.meshInstance(uvTriangle(u), Mat4.translate(Vec3.v3(x, 0.0, 0.0))) |> Scene3d.withMaterial(Scene3d.texturedMaterial("chars", ShaderDoc.FilterMode.Nearest))

    /// 絵つきの物 2 つと頂点の色の物 1 つの集まりの場面。
    // WhyNot: 2 つの絵つきの物を同じ形にしない — GL は 2 回以上使う形のある集まりを仮の控えで描いて 2 コマ目に作り直し（Render3d.StaticRows.quickPlannerOf）、
    //   仮の控えの形が置き場に残るので、持ち越した形を 3 コマ目に使ったか、を確かめられない。
    def town(): Scene3d.RenderCmd =
        let group = Scene3d.staticGroup("town", ("a", wallAt(1.0, 0.0)) :: ("b", wallAt(0.5, 2.0)) :: ("c", Scene3d.meshInstance(plainTriangle(), Mat4.identity())) :: Nil);
        cmdOf({ groups = group :: Nil | sceneOf(Nil) })

    /// 同じ描き手で世代 gens の順に town を 1 コマずつ描く。
    def paintFrames(gl: GlContext,state: Render3d.GlState.State, gens: List[Int64]): Unit \ IO =
        discard stderrOf(() -> gens |> List.forEach(gen -> paintNumbered(gl, state, gen, charsTexture, dest(), town() :: Nil)))

    def meshGens(state: Render3d.GlState.State): List[Int64] \ IO =
        Render3d.MeshTable.createdOf(state#meshes) |> Map.valuesOf |> List.map(match (_, _, used) -> used)

    def textureGens(state: Render3d.GlState.State): List[Int64] \ IO =
        Render3d.TextureTable3d.createdOf(state#textures3d) |> Map.valuesOf |> List.map(match (_, _, used) -> used)

    // 3 コマ描くと、集まりの形はどれも 3 コマ目に使った物になる。
    @Test
    def testCarriedMeshesStayUsedAfterSkippedChecks(): Unit \ {Assert, IO} =
        let state = freshState();
        paintFrames(recordingGl(freshRecorded()), state, 1i64 :: 2i64 :: 3i64 :: Nil);
        Assert.assertEq(expected = (true, true), (not List.isEmpty(meshGens(state)), List.forAll(g -> g == 3i64, meshGens(state))))

    // 3 コマ描くと、集まりの材質の絵はどれも 3 コマ目に使った物になる。
    @Test
    def testCarriedTexturesStayUsedAfterSkippedChecks(): Unit \ {Assert, IO} =
        let state = freshState();
        paintFrames(recordingGl(freshRecorded()), state, 1i64 :: 2i64 :: 3i64 :: Nil);
        Assert.assertEq(expected = (true, true), (not List.isEmpty(textureGens(state)), List.forAll(g -> g == 3i64, textureGens(state))))

    // 置き場が集まりの絵を捨てた次のコマは、その絵を作り直して使った物にする。
    @Test
    def testDroppedCarriedTextureIsUploadedAgain(): Unit \ {Assert, IO} =
        let state = freshState();
        let gl = recordingGl(freshRecorded());
        paintFrames(gl, state, 1i64 :: 2i64 :: Nil);
        discard Render3d.TextureTable3d.sweep(state#textures3d, _ -> (), 10i64, { count = 0, size = 0i64 }, Set.empty());
        let dropped = List.length(textureGens(state));
        paintFrames(gl, state, 11i64 :: Nil);
        Assert.assertEq(expected = (0, true), (dropped, List.exists(g -> g == 11i64, textureGens(state))))

    // 2 コマ目（行ごとに確かめないコマ）も、1 コマ目と同じ数の物を描いた物として数える。
    @Test
    def testSkippedChecksCountTheSameDrawnInstances(): Unit \ {Assert, IO} =
        let state = freshState();
        let gl = recordingGl(freshRecorded());
        paintFrames(gl, state, 1i64 :: Nil);
        let first = Render3d.Counts.takeCounts(state#counts);
        paintFrames(gl, state, 2i64 :: Nil);
        let second = Render3d.Counts.takeCounts(state#counts);
        Assert.assertEq(expected = (first#drawn, first#instances), (second#drawn, second#instances))
}
