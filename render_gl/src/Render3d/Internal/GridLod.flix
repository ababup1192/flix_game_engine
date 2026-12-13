pub mod Render3d.Internal.GridLod {
    type alias Source = { indices = Vector[Int32], positions = Vector[Float64], normals = Vector[Float64], colors = Vector[Float64], count = Int32 }

    /// 軸に沿う平面の四角形が行順に並ぶメッシュの遠景用インデックス。対象外は Nil。
    // WhyNot: UV・接線やスキンの補間を変えると、面の形が同じでも描いた結果が変わる。
    pub def indicesOf(mesh: Mesh3d.Mesh3d): List[Int32] =
        let indices = Mesh3d.indices(mesh);
        let n = Vector.length(indices);
        if (n < 36 or Int32.remainder(n, 6) != 0 or Option.nonEmpty(Mesh3d.uvs(mesh)) or
            Option.nonEmpty(Mesh3d.uvs2(mesh)) or Option.nonEmpty(Mesh3d.skinJoints(mesh))) Nil
        else grids({ indices = indices, positions = Mesh3d.positions(mesh), normals = Mesh3d.normals(mesh),
                     colors = Mesh3d.colors(mesh), count = n / 6 }, 0, Nil)

    def indexAt(s: Source, quad: Int32, offset: Int32): Int32 = Vector.get(quad * 6 + offset, s#indices)

    def same(values: Vector[Float64], a: Int32, b: Int32): Bool =
        RenderUtil.f32(Vector.get(3 * a, values)) == RenderUtil.f32(Vector.get(3 * b, values)) and
        RenderUtil.f32(Vector.get(3 * a + 1, values)) == RenderUtil.f32(Vector.get(3 * b + 1, values)) and
        RenderUtil.f32(Vector.get(3 * a + 2, values)) == RenderUtil.f32(Vector.get(3 * b + 2, values))

    def direction(s: Source, a: Int32, b: Int32): Int32 =
        let p = s#positions;
        let sign = (k: Int32) -> {
            let x = RenderUtil.f32(Vector.get(3 * a + k, p));
            let y = RenderUtil.f32(Vector.get(3 * b + k, p));
            if (x < y) 1 else if (x > y) -1 else if (x == y) 0 else 4
        };
        match (sign(0), sign(1), sign(2)) {
            case (x, 0, 0) if Int32.abs(x) == 1 => x
            case (0, y, 0) if Int32.abs(y) == 1 => 2 * y
            case (0, 0, z) if Int32.abs(z) == 1 => 3 * z
            case _ => 0
        }

    def lengthFrom(s: Source, start: Int32, stride: Int32, corner: Int32, n: Int32): Int32 =
        let next = start + n * stride;
        if (next >= s#count or not same(s#positions, indexAt(s, next, 0), indexAt(s, next - stride, corner))) n
        else lengthFrom(s, start, stride, corner, n + 1)

    def valid(s: Source, start: Int32, width: Int32, end: Int32, u: Int32, v: Int32, i: Int32): Bool =
        if (i >= end) true
        else {
            let origin = indexAt(s, start, 0);
            let a = indexAt(s, i, 0);
            let b = indexAt(s, i, 1);
            let c = indexAt(s, i, 2);
            let d = indexAt(s, i, 5);
            let uniform = (j: Int32) -> same(s#colors, origin, j) and same(s#normals, origin, j);
            let joined = (prev: Int32, offset: Int32, vertex: Int32) -> same(s#positions, indexAt(s, prev, offset), vertex);
            if (indexAt(s, i, 3) != a or indexAt(s, i, 4) != c or
                direction(s, a, b) != v or direction(s, d, c) != v or direction(s, a, d) != u or direction(s, b, c) != u or
                not (uniform(a) and uniform(b) and uniform(c) and uniform(d)) or
                (Int32.remainder(i - start, width) != 0 and not (joined(i - 1, 5, a) and joined(i - 1, 2, b))) or
                (i >= start + width and not (joined(i - width, 1, a) and joined(i - width, 2, d)))) false
            else valid(s, start, width, end, u, v, i + 1)
        }

    // WhyNot: 外周を角の 4 頂点に減らすと、隣の面の辺と丸めがずれて隙間ができる。
    def fan(s: Source, start: Int32, width: Int32, height: Int32): List[Int32] =
        let center = indexAt(s, start + (height / 2) * width + width / 2, 0);
        let last = start + width * height - 1;
        let edge = (k: Int32) -> {
            let (quad, a, b) =
                if (k < height) (start + k * width, 0, 1)
                else if (k < height + width) (last - width + 1 + k - height, 1, 2)
                else if (k < height * 2 + width) (last - (k - height - width) * width, 2, 5)
                else (start + 2 * (height + width) - k - 1, 5, 0);
            center :: indexAt(s, quad, a) :: indexAt(s, quad, b) :: Nil
        };
        List.range(0, 2 * (height + width)) |> List.map(edge) |> List.flatten

    def grids(s: Source, start: Int32, acc: List[List[Int32]]): List[Int32] =
        if (start >= s#count) List.flatten(List.reverse(acc))
        else {
            let width = lengthFrom(s, start, 1, 5, 1);
            let height = lengthFrom(s, start, width, 1, 1);
            let end = start + width * height;
            let u = direction(s, indexAt(s, start, 0), indexAt(s, start, 5));
            let v = direction(s, indexAt(s, start, 0), indexAt(s, start, 1));
            if (end > s#count or width + height >= width * height or u == 0 or v == 0 or Int32.abs(u) == Int32.abs(v) or
                not valid(s, start, width, end, u, v, start)) Nil
            else grids(s, end, fan(s, start, width, height) :: acc)
        }
}
