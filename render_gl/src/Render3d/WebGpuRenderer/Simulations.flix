// Render3d.WebGpuRenderer.Simulations — WebGPU の 3D の描き手が見た目の仕事（MultiMesh3d.Internal.withSimulation）を描く所。
// WebGpuRenderer の中身（ゲームは呼ばない）。prepare の頭で compute を積み、宣言の MultiMesh を体の数だけの印（MultiMesh3d.Internal.asExternalInstances）に置き換える。
// 計画と行は普通の MultiMesh として扱い、1 体ごとの値の buffer の印の場所だけ CPU で詰めずに、compute の出口から copyBufferToBuffer で写す。
// WhyNot: 出口の buffer を頂点の buffer の 1 番に直に差す draw にしない — 計画（Render3d.ScenePlan）・行（SceneList）・行を流す所（Encode.rowDrawerOf）・
//   影の pass のどれもが 1 本の 1 体ごとの値の buffer を前提にしていて、差し替えを全部に通すことになる。写すのは 8,000 体で 1 MB・GPU の中だけ。
pub mod Render3d.WebGpuRenderer.Simulations {
    import fge.webgpu.Buffer
    import fge.webgpu.CommandEncoder
    import java.nio.ByteBuffer
    import java.nio.FloatBuffer
    use Render3d.Batch.{MeshBatch}
    use Render3d.Internal.SimulationHooks.{SimulationHooks}
    use Render3d.ShadowMaps.{ShadowPass}
    use Render3d.WebGpuRenderer.{Host, Renderer, RendererData}
    use Render3d.WebGpuRenderer.Internal.State.{stagingOf}

    /// 描き手が持つ受け口の入れ物。hooks = 受け口・zeros = 印の体の数ごとの 0 の並びと、使った世代。
    pub type alias Slots = { hooks = SimulationHooks, zeros = Ref[Map[Int32, (Vector[Float64], Int64)], Global] }

    /// CPU で詰めずに出口から写す 1 体ごとの値の場所。id = 宣言の id・first = 詰めた並びの中の頭の体の番号・count = 体の数。
    pub type alias Reserved = { id = String, first = Int32, count = Int32 }

    /// 受け口 hooks の入れ物（受け口の無い描き手は None）。
    pub def freshSlots(hooks: Option[SimulationHooks]): Option[Slots] \ IO = unsafe { Read[Global], Write[Global] } as IO {
        hooks |> Option.map(h -> { hooks = h, zeros = Ref.fresh(Global, Map.empty()) })
    }

    /// cmds の見た目の仕事を compute の pass へ積み、宣言の MultiMesh を印に置き換えた cmds を返す（宣言の無い cmds は同じ値のまま）。
    /// 受け口の無い描き手（ブラウザの WebLayer.withProject3d）は描かずに 1 回知らせる。
    pub def prepareSimulations(r: Renderer, host: Host, cmds: List[Scene3d.RenderCmd]): List[Scene3d.RenderCmd] \ IO = unsafe { Read[Global], Write[Global] } as IO {
        let RendererData.RendererData({planner = planner, gen = gen, simulations = simulations | _}) = r;
        if (not Render3d.Internal.SimulationHooks.hasSimulations(cmds)) cmds
        else match simulations {
            case None =>
                Render3d.ScenePlan.warnOnce(planner, "@simulation-feature-missing",
                    "scene3d: @simulation-feature-missing 見た目の仕事の群れはこの入口では描かない");
                cmds
            case Some(slots) =>
                if (slots#hooks#encode(host#encoder(), Render3d.Internal.SimulationHooks.requestsOf(cmds))) host#notePass() else ();
                let now = Array.get(0, gen);
                Render3d.Internal.SimulationHooks.mapSimulations(mm -> {
                    let count = MultiMesh3d.Internal.simulationOf(mm) |> Option.flatMap(sim -> {
                        let f = Simulation3d.Internal.fieldsOf(sim);
                        slots#hooks#instancesOf(f#id) |> Option.map(found -> Int32.min(f#count, found#count))
                    }) |> Option.getWithDefault(0);
                    MultiMesh3d.Internal.asExternalInstances(zerosOf(slots, now, count), mm)
                }, cmds)
        }
    }

    /// count 体分の 0 の並び（数ごとに使い回す・endFrame で今のコマに使わなかった数を手放す）。
    def zerosOf(slots: Slots, gen: Int64, count: Int32): Vector[Float64] \ IO = unsafe { Read[Global], Write[Global] } as IO {
        if (count <= 0) Vector.empty()
        else {
            let zeros = match Map.get(count, Ref.get(slots#zeros)) {
                case Some((v, _)) => v
                case None         => Vector.repeat(count * 12, 0.0)
            };
            Ref.put(Map.insert(count, (zeros, gen), Ref.get(slots#zeros)), slots#zeros);
            zeros
        }
    }

    /// 画面のコマの終わり: 受け口のコマを締め、世代 gen に使わなかった 0 の並びを手放す。
    pub def endFrame(r: Renderer, gen: Int64): Unit \ IO = unsafe { Read[Global], Write[Global] } as IO {
        let RendererData.RendererData({simulations = simulations | _}) = r;
        simulations |> Option.forEach(slots -> {
            slots#hooks#endFrame();
            Ref.put(Map.filter(match (_, used) -> used >= gen, Ref.get(slots#zeros)), slots#zeros)
        })
    }

    pub def release(r: Renderer): Unit \ IO = unsafe { Read[Global], Write[Global] } as IO {
        let RendererData.RendererData({simulations = simulations | _}) = r;
        simulations |> Option.forEach(slots -> {
            slots#hooks#release();
            Ref.put(Map.empty(), slots#zeros)
        })
    }

    /// mm の体を next の番号から out へ詰めて番号を振った batch を返す。印（prepareSimulations が置き換えた物）は詰めずに場所だけ空け、reserved に足す。
    /// ほかは Render3d.InstanceValues.numberMultiMesh。
    pub def numberMultiMesh(r: Renderer, out: FloatBuffer, next: Array[Int32, Global], reserved: MutList[Reserved, Global], mm: MultiMesh3d.MultiMesh3d): MeshBatch \ IO = unsafe { Read[Global], Write[Global] } as IO {
        let RendererData.RendererData({gen = gen | _}) = r;
        let {scratch = scratch, multiCarry = multiCarry | _} = stagingOf(r);
        let count = MultiMesh3d.countOf(mm);
        match MultiMesh3d.Internal.simulationOf(mm) {
            case Some(sim) if count > 0 =>
                let first = Array.get(0, next);
                discard out.position(out.position() + count * Render3d.InstanceValues.floatsPerInstance());
                Array.put(first + count, 0, next);
                MutList.push({ id = Simulation3d.Internal.fieldsOf(sim)#id, first = first, count = count }, reserved);
                { head = { fields = Scene3d.instanceFieldsOf(MultiMesh3d.headOf(mm)), pose = None, poseRow = 0, culled = false }, count = count, first = first }
            case _ => Render3d.InstanceValues.numberMultiMesh(out, scratch, Int32.maxValue(), next, multiCarry, Array.get(0, gen), mm)
        }
    }

    /// data の頭から bytes を buffer の at（バイト）へ書く。reserved の場所（写すので CPU の値は要らない）は飛ばす。reserved は番号の若い順（numberMultiMesh が詰めた順）。
    pub def writeInstances(r: Renderer, buffer: Buffer, at: Int32, data: ByteBuffer, bytes: Int32, reserved: List[Reserved]): Unit \ IO =
        let RendererData.RendererData({gpu = gpu | _}) = r;
        let unit = Render3dWgsl.instanceBytes();
        let (tail, spans) = List.foldLeft((acc, res) -> {
            let (cursor, out) = acc;
            let start = res#first * unit;
            (start + res#count * unit, (cursor, start) :: out)
        }, (0, Nil), reserved);
        ((tail, bytes) :: spans) |> List.forEach(match (begin, end) ->
            if (end > begin) gpu.writeBuffer(buffer, Int32.toInt64(at + begin), data, begin, end - begin) else ())

    /// reserved の場所へ受け口の出口を写す（場面の pass と影の pass より前の encoder に積む）。instanceBase = 場面の値を送った位置（体の番号）。
    pub def encodeCopies(r: Renderer, encoder: CommandEncoder, instances: Buffer, instanceBase: Int32, reserved: List[Reserved]): Unit \ IO =
        let RendererData.RendererData({simulations = simulations | _}) = r;
        let unit = Int32.toInt64(Render3dWgsl.instanceBytes());
        simulations |> Option.forEach(slots -> reserved |> List.forEach(res -> slots#hooks#instancesOf(res#id) |> Option.forEach(found -> {
            let n = Int32.toInt64(Int32.min(res#count, found#count));
            if (n > 0i64) encoder.copyBufferToBuffer(found#buffer, 0i64, instances, Int32.toInt64(instanceBase + res#first) * unit, n * unit) else ()
        })))

    /// passes のうち、行の体が reserved の場所に掛かる面は鍵（contents）を外して毎コマ描く。
    // WhyNot: 鍵を作る側（Render3d.ShadowMaps.withContentKeys）を直さない — 印の場所は CPU で詰めないので、鍵は 0 か前のコマの値から作られて同じになり、群れの影が止まる。
    //   群れは毎刻み動くので、鍵が当たって描き直しを省ける時はほぼ無い。
    pub def withoutKeysOver(reserved: List[Reserved], passes: List[ShadowPass]): List[ShadowPass] \ IO =
        if (List.isEmpty(reserved)) passes
        else passes |> List.map(p -> if (coversReserved(reserved, p#list, 0, Render3d.SceneList.rowCountOf(p#list))) { contents = None | p } else p)

    def coversReserved(reserved: List[Reserved], list: Render3d.SceneList.SceneList, row: Int32, end: Int32): Bool \ IO =
        if (row >= end) false
        else if (rowOverlaps(reserved, list, row)) true
        else coversReserved(reserved, list, row + 1, end)

    // WhyNot: VertexColor の行だけ見る — 群れの MultiMesh は色つきの頂点の行にしかならず、材質・骨の行の体の番号は印の場所と重ならない。
    def rowOverlaps(reserved: List[Reserved], list: Render3d.SceneList.SceneList, row: Int32): Bool \ IO =
        if (Render3d.SceneList.kindAt(list, row) != Render3d.SceneList.SceneRowKind.VertexColor) false
        else {
            let first = Render3d.SceneList.firstInstanceAt(list, row);
            let last = first + Render3d.SceneList.countAt(list, row);
            List.exists(res -> first < res#first + res#count and res#first < last, reserved)
        }
}
