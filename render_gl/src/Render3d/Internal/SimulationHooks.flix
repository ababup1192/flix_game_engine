// Render3d.Internal.SimulationHooks — 描き手が見た目の仕事の宣言（Simulation3d・MultiMesh3d.Internal.withSimulation）を描く時に呼ぶ口。
// 実装は WebGPU の compute（Render3d.Internal.SimulationRunner）。

/// 描き手が持つ見た目の仕事の受け口（関数の組）。ゲームからは呼ばない。
/// encode(encoder, 宣言) = 宣言を compute の pass へ積む（積んだら真）・instancesOf(id) = id の出口の buffer・
/// resolve(mm) = mm を CPU で解いた普通の MultiMesh に置き換える（宣言の無い物はそのまま）・endFrame = 画面のコマの終わり・release = 全部手放す。
// WhyNot: 描き手が Runner と CPU の規則を直に持たない — 持つと Simulation3d を使わないゲームのブラウザ版の wasm にも kernel の字と CPU の規則が入る。
//   描き手は Option[SimulationHooks] だけを持ち、実体は使う入口だけが作る。
// WhyNot: 欄の名前を solve にしない — Flix の予約語（bin/lint-rules/flix-reserved.json）。
pub mod Render3d.Internal.SimulationHooks {
    import fge.webgpu.CommandEncoder
    import fge.webgpu.WebGpu
    import java.lang.System
    use Render3d.Internal.SimulationRunner.{Instances, Request, Runner}

    pub type alias SimulationHooks = {
        encode = (CommandEncoder, List[Request]) -> Bool \ IO,
        instancesOf = String -> Option[Instances] \ IO,
        resolve = MultiMesh3d.MultiMesh3d -> MultiMesh3d.MultiMesh3d \ IO,
        endFrame = Unit -> Unit \ IO,
        release = Unit -> Unit \ IO
    }

    /// WebGPU の受け口。compute の buffer と pipeline は初めて宣言を積む時に作る。resolve は宣言をそのまま返す（CPU で解く実体は別）。
    // WhyNot: 作る時に pipeline を作らない — デスクトップの入口はいつも受け口を渡すので、群れを描かない 3D のゲームの起動にも compute の組み立てが乗る。
    pub def webGpu(gpu: WebGpu): SimulationHooks \ IO = unsafe { Read[Global], Write[Global] } as IO {
        let held: Ref[Option[Runner], Static] = Ref.fresh(Static, None);
        let runnerOf = () -> unsafe { Read[Global], Write[Global] } as IO { match Ref.get(held) {
            case Some(r) => r
            case None =>
                let r = Render3d.Internal.SimulationRunner.create(gpu);
                Render3d.Internal.SimulationRunner.buildPipelines(r);
                Ref.put(Some(r), held);
                r
        } };
        { encode = (encoder, requests) ->
              if (List.isEmpty(requests)) false
              else { Render3d.Internal.SimulationRunner.encode(runnerOf(), encoder, nowSeconds(), requests); true },
          instancesOf = id -> unsafe { Read[Global], Write[Global] } as IO { Ref.get(held) |> Option.flatMap(r -> Render3d.Internal.SimulationRunner.instancesOf(r, id)) },
          resolve = mm -> mm,
          endFrame = () -> unsafe { Read[Global], Write[Global] } as IO { Ref.get(held) |> Option.forEach(r -> Render3d.Internal.SimulationRunner.endFrame(r, nowSeconds())) },
          release = () -> unsafe { Read[Global], Write[Global] } as IO {
              Ref.get(held) |> Option.forEach(Render3d.Internal.SimulationRunner.release);
              Ref.put(None, held)
          } }
    }

    /// cmds のどれかの場面が見た目の仕事の MultiMesh を持つか。
    pub def hasSimulations(cmds: List[Scene3d.RenderCmd]): Bool =
        List.exists(hasSimulation, cmds)

    /// cmd の場面が見た目の仕事の MultiMesh を持つか。
    def hasSimulation(cmd: Scene3d.RenderCmd): Bool = List.exists(isSimulation, cmd#scene#multiMeshes)

    /// 見た目の仕事の MultiMesh か。
    def isSimulation(mm: MultiMesh3d.MultiMesh3d): Bool = Option.nonEmpty(MultiMesh3d.Internal.simulationOf(mm))

    /// cmds の場面の見た目の仕事の MultiMesh を f で置き換える（持たない場面と、どの場面も持たない時の cmds は同じ値のまま）。
    pub def mapSimulations(f: MultiMesh3d.MultiMesh3d -> MultiMesh3d.MultiMesh3d \ ef, cmds: List[Scene3d.RenderCmd]): List[Scene3d.RenderCmd] \ ef =
        if (not hasSimulations(cmds)) cmds
        else List.zip(cmds, List.map(hasSimulation, cmds)) |> List.map(match (cmd, has) ->
            if (not has) cmd
            else { scene = { multiMeshes = List.map(mm -> if (isSimulation(mm)) f(mm) else mm, cmd#scene#multiMeshes) | cmd#scene } | cmd })

    /// cmds の見た目の仕事の宣言と、出口に書く emissionIntensity（材質の値・材質が無ければ 1）。
    pub def requestsOf(cmds: List[Scene3d.RenderCmd]): List[Request] =
        cmds |> List.flatMap(cmd -> cmd#scene#multiMeshes |> List.filterMap(mm -> MultiMesh3d.Internal.simulationOf(mm) |> Option.map(sim ->
            { sim = sim, emission = MultiMesh3d.Backend.blocksOf(mm)#material |> Option.map(m -> Scene3d.materialFieldsOf(m)#emissionIntensity) |> Option.getWithDefault(1.0) })))

    // WhyNot: 遊びの時計で手放す判定をしない — ポーズ中や時刻が戻った時に判定が止まる（SimulationRunner.endFrame と同じ）。
    def nowSeconds(): Float64 \ IO = Int64.toFloat64(System.nanoTime()) / 1.0e9
}
