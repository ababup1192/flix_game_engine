pub mod Plugin.ProfileMesh {
    use fge::{Color, Mesh3d, Num, Vec3}

    /// 楕円の中心と半径ベクトル。上に進む時は u を +X、v を +Z に向ける。
    pub type alias Section = { center = Vec3.Vec3, u = Vec3.Vec3, v = Vec3.Vec3 }

    /// 下から (高さ, 半径) を並べて Y 軸の周りに回す。半径が 0 以下の断面は軸上の点になる。
    /// 端は開いたまま。同じ高さに半径 0 の点を追加すると平らに閉じる。
    pub def revolve(profile: List[(Float64, Float64)], segments: Int32, color: Color): List[Mesh3d.Polygon] =
        let sections = List.map(pair -> {
            let (y, radius) = pair;
            let r = if (radius > 0.0) radius else 0.0;
            { center = Vec3.v3(0.0, y, 0.0), u = Vec3.v3(r, 0.0, 0.0), v = Vec3.v3(0.0, 0.0, r) }
        }, profile);
        loft(sections, segments, color)

    /// 断面を順につなぐ。曲げる時は cross(v, u) を進行方向にそろえる。分割の最小値は 3。
    pub def loft(sections: List[Section], segments: Int32, color: Color): List[Mesh3d.Polygon] = match sections {
        case Nil => Nil
        case first :: rest =>
            let n = if (segments < 3) 3 else segments;
            let angles = List.map(i -> {
                let a = if (i + 1 == n) 0.0 else Num.tau() * Int32.toFloat64(i + 1) / Int32.toFloat64(n);
                (Num.cos(a), Num.sin(a))
            }, List.range(0, n));
            let (_, faces) = List.foldLeft((state, section) -> {
                let (prev, acc) = state;
                let (_, _, result) = List.foldLeft((row, angle) -> {
                    let (a, b, polys) = row;
                    let c = point(section, angle);
                    let d = point(prev, angle);
                    (d, c, triangle(a, c, d, color, triangle(a, b, c, color, polys)))
                }, (Vec3.add(prev#center, prev#u), Vec3.add(section#center, section#u), acc), angles);
                (section, result)
            }, (first, Nil), rest);
            List.reverse(faces)
    }

    def point(section: Section, angle: (Float64, Float64)): Vec3.Vec3 =
        let (x, z) = angle;
        Vec3.add(section#center, Vec3.add(Vec3.mul(section#u, x), Vec3.mul(section#v, z)))

    // WhyNot: 断面を傾けると四隅が同じ平面に乗らない。極では片方の三角形しか面積を持たない。
    def triangle(a: Vec3.Vec3, b: Vec3.Vec3, c: Vec3.Vec3, color: Color, acc: List[Mesh3d.Polygon]): List[Mesh3d.Polygon] =
        let normal = Vec3.cross(Vec3.sub(b, a), Vec3.sub(c, a));
        if (Vec3.dot(normal, normal) > 0.0) { points = a :: b :: c :: Nil, color = color } :: acc
        else acc
}
