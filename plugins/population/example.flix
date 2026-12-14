// 3Dスターターでは src/Scenery.flix の build で PopulationExample.build(mesh, material, count, position, color, motion) :: Nil を返す。
// mesh は原点に1個分。material は Scene3d.solidMaterial(基調色) または Scene3d.emissiveMaterial(発光色, 強さ)。position と color は番号を受け取る関数。
// 個体色をそのまま見せるならメッシュの頂点色と材質は白（Color.rgb(1.0, 1.0, 1.0)）。色が偏る時は開始視点に入る番号も確認。
// 周期的に配置や色を変えるときの余りは Int32.modulo(i, n)（n は正の個数）。
// 終点で戻るなら Plugin.Population.Motion.Loop(変位, Hz)、往復は Plugin.Population.Motion.Shuttle(変位, Hz)、等速移動は Plugin.Population.Motion.Drift(速度)。
mod PopulationExample {
    use Plugin.Population
    use fge::{Color, Mesh3d, Scene3d, Vec3}

    pub def build(mesh: Mesh3d.Mesh3d, material: Scene3d.Material3d, count: Int32,
                  position: Int32 -> Vec3.Vec3, color: Int32 -> Color, motion: Population.Motion): Scene3d.Scene3dCmd -> Scene3d.Scene3dCmd =
        let sample = Population.animate({
            mesh = mesh, material = material, count = count, color = color,
            place = i -> Population.at(position(i)), motion = motion, bob = None
        });
        scene -> { multiMeshes = sample(scene#time) :: scene#multiMeshes | scene }
}
