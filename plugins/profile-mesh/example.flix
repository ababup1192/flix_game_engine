// use Plugin.ProfileMesh。回転体は ProfileMesh.revolve(profile, segments, color)。profile は (高さ, 半径) の List。
// 例は (0.0, 0.0) :: (0.0, r) :: (h, 0.0) :: Nil。途中の点を増やし輪郭を決める。半径0で閉じる。
// 曲線は ProfileMeshExample.strand(path, segments, color)。path は下から (Vec3.v3(x, y, z), 半径) の List。
// 複数の面を List.append(a, b) でつないで Mesh3d.fromPolygons へ渡す。異なる材質の同期は PopulationExample.parts。
mod ProfileMeshExample {
    use Plugin.ProfileMesh
    use fge::{Color, Mesh3d, Vec3}

    /// Y 方向に伸びる形。水平に伸ばす場合は loft で断面の向きも指定する。
    pub def strand(path: List[(Vec3.Vec3, Float64)], segments: Int32, color: Color): List[Mesh3d.Polygon] =
        let sections = List.map(pair -> {
            let (center, radius) = pair;
            let r = if (radius > 0.0) radius else 0.0;
            {center = center, u = Vec3.v3(r, 0.0, 0.0), v = Vec3.v3(0.0, 0.0, r)}
        }, path);
        ProfileMesh.loft(sections, segments, color)
}
