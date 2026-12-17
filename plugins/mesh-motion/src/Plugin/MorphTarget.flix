pub mod Plugin.MorphTarget {
    use fge::{Mesh3d, Vec3}

    pub type alias Target = { positions = Vector[Float64], normals = Vector[Float64] }

    def delta(a: Vector[Float64], b: Vector[Float64]): Vector[Float64] =
        Vector.range(0, Vector.length(a)) |> Vector.map(i -> Vector.get(i, b) - Vector.get(i, a))

    /// 同じ頂点順のメッシュからロード時に差分を作る。
    pub def between(base: Mesh3d.Mesh3d, shape: Mesh3d.Mesh3d): Result[String, Target] =
        if (Mesh3d.vertexCount(base) != Mesh3d.vertexCount(shape) or Mesh3d.indices(base) != Mesh3d.indices(shape))
            Err("MorphTarget: 頂点数かインデックスが一致しません")
        else Ok({ positions = delta(Mesh3d.positions(base), Mesh3d.positions(shape)), normals = delta(Mesh3d.normals(base), Mesh3d.normals(shape)) })

    def unitNormals(ns: Vector[Float64], fallback: Vector[Float64]): Vector[Float64] =
        let units = Vector.range(0, Vector.length(ns) / 3) |> Vector.map(i -> {
            let j = i * 3;
            let n = Vec3.v3(Vector.get(j, ns), Vector.get(j+1, ns), Vector.get(j+2, ns));
            if (Vec3.length(n) < 1.0e-12)
                Vec3.v3(Vector.get(j, fallback), Vector.get(j+1, fallback), Vector.get(j+2, fallback))
            else Vec3.normalized(n)
        });
        Vector.range(0, Vector.length(ns)) |> Vector.map(i -> {
            let n = Vector.get(i / 3, units);
            match Int32.remainder(i, 3) {
                case 0 => n#x
                case 1 => n#y
                case _ => n#z
            }
        })

    /// スキニング前のローカル座標で合成。UV に合わせて接線を再計算する。
    pub def blend(base: Mesh3d.Mesh3d, layers: List[(Float64, Target)]): Result[String, Mesh3d.Mesh3d] =
        let pos = Mesh3d.positions(base);
        let ns = Mesh3d.normals(base);
        let size = Vector.length(pos);
        let active = List.filter(pair -> fst(pair) != 0.0, layers);
        if (List.isEmpty(active)) Ok(base)
        else if (List.exists(pair -> Vector.length(snd(pair)#positions) != size or Vector.length(snd(pair)#normals) != size, active))
            Err("MorphTarget: 頂点差分の数が一致しません")
        else {
            let coords = Vector.range(0, size);
            let ps = Vector.map(i -> List.foldLeft((v, pair) -> v + fst(pair) * Vector.get(i, snd(pair)#positions), Vector.get(i, pos), active), coords);
            let normals = Vector.map(i -> List.foldLeft((v, pair) -> v + fst(pair) * Vector.get(i, snd(pair)#normals), Vector.get(i, ns), active), coords);
            let skin = match (Mesh3d.skinJoints(base), Mesh3d.skinWeights(base)) {
                case (Some(js), Some(ws)) => Some({ joints = js, weights = ws })
                case _ => None
            };
            let mesh = Mesh3d.fromArrays({ positions = ps, normals = unitNormals(normals, ns), indices = Mesh3d.indices(base), colors = Mesh3d.colors(base), skin = skin });
            let mapped = match Mesh3d.uvs(base) {
                case None => mesh
                case Some(uv) => Result.flatMap(m -> Mesh3d.withUvs(uv, m), mesh)
            };
            match Mesh3d.uvs2(base) {
                case None => mapped
                case Some(uv) => Result.flatMap(m -> Mesh3d.withUvs2(uv, m), mapped)
            }
        }
}
