// 太陽の影の地図の控えに入れる動かない板の見分け（Render3d.WebGpuShadowBoards）を、GPU を開かずに固定する（bundle を積む drawHeld は通さない）。
// 板の値を送る place は buffer を作らず空を返す（見分けは buffer を読まない）。
mod Render3d.TestWebGpuShadowBoards {
    import fge.webgpu.Buffer
    import fge.webgpu.TextureFormat
    import fge.webgpu.WebGpu
    use Render3d.WebGpuShadowBoards.{Boards, Inputs}

    def camera(): Camera3d.Camera3d = { eye = Vec3.zero(), yaw = 0.0, pitch = 0.0, fovY = 1.0, near = 1.0, far = 100.0, lensShift = Vec2.zero(), roll = 0.0 }

    /// 幅 32・高さ 16 の全体の登録の絵 "sprite"（番号 7）。
    def registered(): Scene3dRenderer.RegisteredTexture = { texId = 7, width = 32.0, height = 16.0, renderTarget = false, flipped = false, version = "" }

    def textureOf(name: String): Option[Scene3dRenderer.RegisteredTexture] \ IO = checked_ecast(if (name == "sprite") Some(registered()) else None)

    def inputsAt(gen: Int64): Inputs \ IO =
        let tables = { meshes = Render3d.MeshTable.fresh(), textures = Render3d.TextureTable3d.fresh(), layouts = Render3d.MaterialValues.freshLayouts(), gen = gen,
                       gpuMip = false, textureOf = textureOf, flipsTargetV = false };
        { textureOf = textureOf, hasGroup = _ -> checked_ecast(true), place = _ -> checked_ecast(unchecked_cast(null as Buffer)),
          context = Render3d.SceneList.contextOf(tables, Render3d.FakeGl.sceneOf(Nil)), gen = gen }

    def boards(): Boards \ IO = Render3d.WebGpuShadowBoards.fresh(unchecked_cast(null as WebGpu), unchecked_cast(null as TextureFormat))

    /// 絵 "sprite" の (u, 0) から 16 × 16 を貼る、x に立てた影を落とす板。
    def board(x: Float64, u: Float64): Scene3d.Billboard3d =
        Scene3d.billboard("sprite", { position = { x = u, y = 0.0 }, size = { x = 16.0, y = 16.0 } }, Vec3.v3(x, 0.0, 0.0), { x = 0.2, y = 0.2 })
            |> Scene3d.withCastShadows(true)

    def sceneOf(bs: List[Scene3d.Billboard3d]): Scene3d.Scene3dCmd = { billboards = bs | Scene3d.scene(camera(), { x = 64.0, y = 64.0 }) }

    /// 場面 id の太陽の地図へ毎コマ描く板（光の箱は clip の箱そのもの・板の横の向きは x）。
    def dynamicOf(b: Boards, id: String, gen: Int64, scene: Scene3d.Scene3dCmd): List[Scene3d.BillboardFields] \ IO =
        Render3d.WebGpuShadowBoards.sunBoardsOf(b, id, inputsAt(gen), Frustum.ofClipMatrix(Mat4.identity()), scene, Vec3.v3(1.0, 0.0, 0.0))

    /// 場面 id の動かない板の集まりの (板の中身の鍵の数, 控えに描く板の影の行の板の数)。
    def heldOf(b: Boards, id: String): (Int32, Int32) \ IO = unsafe { Read[Global], Write[Global] } as IO {
        match Map.get(id, Ref.get(b#trackers)) |> Option.flatMap(t -> Ref.get(t#held)) {
            case None    => (0, 0)
            case Some(h) =>
                let list = h#list;
                let boardsIn = List.range(Render3d.SceneList.firstBillboardRowOf(list), Render3d.SceneList.rowCountOf(list))
                    |> List.map(row -> Render3d.SceneList.countAt(list, row)) |> List.sum;
                (Set.size(h#keys), boardsIn)
        }
    }

    /// 同じ持ち越した集まりの、板の並びの違う 2 つの場面（描き先の中の番号 0 と 1）を毎コマ描くと、見分けは場面ごとに分かれ、
    /// どちらの控えにもその場面の板だけが入る（1 つ目は 2 枚・2 つ目は 1 枚）。どちらの地図にも毎コマ描く板は残らず、集まりの鍵は違う。
    @Test
    def testTwoScenesSharingAGroupKeepTheirOwnBoards(): Unit \ {Assert, IO} =
        let b = boards();
        let idA = Render3d.WebGpuShadowBoards.idOf("g", (0, 0));
        let idB = Render3d.WebGpuShadowBoards.idOf("g", (0, 1));
        let sceneA = sceneOf(board(0.1, 0.0) :: board(0.2, 0.0) :: Nil);
        let sceneB = sceneOf(board(0.3, 0.0) :: Nil);
        let last = List.range(0, 200) |> List.foldLeft((_, g) -> {
            let gen = Int32.toInt64(g);
            (dynamicOf(b, idA, gen, sceneA), dynamicOf(b, idB, gen, sceneB))
        }, (Nil, Nil));
        let (dynA, dynB) = last;
        Assert.assertEq(expected = ((2, 2), (1, 1), 0, 0, true),
                        (heldOf(b, idA), heldOf(b, idB), List.length(dynA), List.length(dynB),
                         Render3d.WebGpuShadowBoards.keyOf(b, idA) != Render3d.WebGpuShadowBoards.keyOf(b, idB)))

    /// 同じ絵の板のうち、1 枚だけ貼る範囲が 10 コマごとに替わる（コマ送り）と、その板は控えに入れず、同じ絵のほかの板は入れる
    /// （絵全体を volatile にしない — atlas にまとめた絵でもほかの板は入る）。
    @Test
    def testAnimatedBoardDoesNotBlockOthersOnTheSameTexture(): Unit \ {Assert, IO} =
        let b = boards();
        let id = Render3d.WebGpuShadowBoards.idOf("g", (0, 0));
        let dyn = List.range(0, 200) |> List.foldLeft((_, g) -> {
            let u = if (Int32.remainder(g / 10, 2) == 0) 0.0 else 16.0;
            dynamicOf(b, id, Int32.toInt64(g), sceneOf(board(0.1, u) :: board(0.2, 0.0) :: Nil))
        }, Nil);
        Assert.assertEq(expected = ((1, 1), 1), (heldOf(b, id), List.length(dyn)))

    /// 貼る範囲が 1 回だけ替わった板（並べ替え・場面の切り替えの 1 コマ）は、その後同じなら控えに入る（いつまでも volatile にしない）。
    @Test
    def testOneChangeDoesNotMakeABoardVolatile(): Unit \ {Assert, IO} =
        let b = boards();
        let id = Render3d.WebGpuShadowBoards.idOf("g", (0, 0));
        let dyn = List.range(0, 200) |> List.foldLeft((_, g) ->
            dynamicOf(b, id, Int32.toInt64(g), sceneOf(board(0.1, if (g < 5) 0.0 else 16.0) :: Nil)), Nil);
        Assert.assertEq(expected = ((1, 1), 0), (heldOf(b, id), List.length(dyn)))
}
