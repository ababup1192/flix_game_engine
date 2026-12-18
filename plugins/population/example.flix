// 3Dスターターでは src/Scenery.flix の build で PopulationExample.build(mesh, material, count, position, color, motion) :: Nil を返す。
// 複数の材質を同期するときは PopulationExample.parts(部品リスト, 設定)。配置・回転・縮尺・位相を全パーツで共有する。
// mesh は原点に1個分。material は Scene3d.solidMaterial(基調色) または Scene3d.emissiveMaterial(発光色, 強さ)。position と color は番号を受け取る関数。
// 個体色をそのまま見せるならメッシュの頂点色と材質は白（Color.rgb(1.0, 1.0, 1.0)）。色が偏る時は開始視点に入る番号も確認。
// 周期的に配置や色を変えるときの余りは Int32.modulo(i, n)（n は正の個数）。
// 終点で戻るなら Plugin.Population.Motion.Loop(変位, Hz)、往復は Plugin.Population.Motion.Shuttle(変位, Hz)、等速移動は Plugin.Population.Motion.Drift(速度)。
// 連続搬送は parts で起点を揃え、Population.loopBetween(origin, finish, n, seconds) を渡す。位置だけずらすと全員が同時に戻る。
mod PopulationExample {
    use Plugin.Population
    use fge::{Color, Mesh3d, Scene3d, Vec3}

    pub def convoy(mesh: Mesh3d.Mesh3d, material: Scene3d.Material3d): Scene3d.Scene3dCmd -> Scene3d.Scene3dCmd =
        parts({mesh = mesh, material = material, color = _ -> Color.rgb(1.0, 1.0, 1.0)} :: Nil,
              Population.loopBetween(Vec3.v3(-8.0, 0.0, 0.0), Vec3.v3(8.0, 0.0, 0.0), 8, 12.0))

    pub def build(mesh: Mesh3d.Mesh3d, material: Scene3d.Material3d, count: Int32,
                  position: Int32 -> Vec3.Vec3, color: Int32 -> Color, motion: Population.Motion): Scene3d.Scene3dCmd -> Scene3d.Scene3dCmd =
        parts({mesh = mesh, material = material, color = color} :: Nil,
              {count = count, place = i -> Population.at(position(i)), motion = motion, bob = None})

    pub def parts(pieces: List[{mesh = Mesh3d.Mesh3d, material = Scene3d.Material3d, color = Int32 -> Color}],
                  config: {count = Int32, place = Int32 -> Population.Placement, motion = Population.Motion,
                           bob = Option[{amplitude = Float64, frequency = Float64}]}): Scene3d.Scene3dCmd -> Scene3d.Scene3dCmd =
        let samples = List.map(piece -> Population.animate({
            mesh = piece#mesh, material = piece#material, color = piece#color,
            count = config#count, place = config#place, motion = config#motion, bob = config#bob
        }), pieces);
        scene -> { multiMeshes = List.foldRight((sample, tail) -> sample(scene#time) :: tail, scene#multiMeshes, samples) | scene }
}
