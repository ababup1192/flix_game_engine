/// モーフ名と重みの組を、複数のパーツで共有できる。
pub mod Plugin.MorphMixer {
    use fge::{Mesh3d, Num}
    use Plugin.MorphTarget

    pub type alias Preset = List[(String, Float64)]

    /// 一方だけにある名前は重み 0 から補間。同じ名前が複数ある場合は加算する。
    pub def transition(a: Preset, b: Preset, t: Float64): Preset =
        let u = Num.clamp(0.0, 1.0, t);
        let add = (k: Float64, weights: Map[String, Float64], preset: Preset) ->
            List.foldLeft((acc, pair) -> {
                let (name, w) = pair;
                let old = Map.get(name, acc) |> Option.getWithDefault(0.0);
                Map.insert(name, old + k*w, acc)
            }, weights, preset);
        add(u, add(1.0 - u, Map.empty(), a), b) |> Map.toList

    /// 他のパーツ専用の名前は無視する。実行時に毎回メッシュを作り直さず、
    /// 決まったポーズはロード時に合成して再利用できる。
    pub def blend(mesh: Mesh3d.Mesh3d, targets: Map[String, MorphTarget.Target], weights: Preset): Result[String, Mesh3d.Mesh3d] =
        if (List.exists(pair -> Float64.isNan(snd(pair)) or Float64.isInfinite(snd(pair)), weights))
            Err("MorphMixer: モーフの重みが有限の値ではありません")
        else {
            let layers = weights |> List.filterMap(pair ->
                Map.get(fst(pair), targets) |> Option.map(delta -> (snd(pair), delta)));
            MorphTarget.blend(mesh, layers)
        }
}
