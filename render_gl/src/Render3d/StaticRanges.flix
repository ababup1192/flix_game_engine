mod Render3d.StaticRanges {
    /// 固定物の色の行のうち、1 体だけ描く大きな形。first は instances の番号。
    pub type alias Row = { first = Int32, blocks = List[Block], count = Int32 }
    pub type alias Block = { start = Int32, box = Mesh3d.Bounds }

    /// 全体を描く行は省く。残す行は (instances の番号, (先頭の index, index 数) の列)。空の列なら 1 枚も描かない。
    pub type alias Selection = List[(Int32, List[(Int32, Int32)])]

    /// 並べ替えず、三角形の境目で切る。骨や風で動く形の範囲を元の頂点から決めない。
    pub def rowOf(first: Int32, d: Render3d.MeshDraw): Option[Row] =
        let f = d#fields;
        let indices = Mesh3d.indices(f#mesh);
        let n = Vector.length(indices);
        let step = 3 * 2048;
        if (n < step or Int32.remainder(n, 3) != 0 or Option.nonEmpty(d#pose) or Option.nonEmpty(f#pose) or f#ditherOpacity != 1.0 or
            Scene3d.Backend.isBlendedFields(f) or Option.exists(m -> Option.nonEmpty(Scene3d.materialFieldsOf(m)#worldPositionOffset), f#material)) None
        else {
            let m = Mat4.asRows(f#world);
            if (not Vector.forAll(x -> Float64.abs(x) <= maxCoord(), m) or
                Vector.get(12, m) != 0.0 or Vector.get(13, m) != 0.0 or Vector.get(14, m) != 0.0 or Vector.get(15, m) != 1.0) None
            else {
                let ps = Mesh3d.positions(f#mesh);
                blocksOf(indices, ps, m, step, 0, Nil) |> Option.map(bs -> { first = first, blocks = bs, count = n })
            }
        }

    // WhyNot: 非有限値や桁の大きすぎる値は掛け算で Float32 の範囲を外れうる。行を丸ごと描く。
    def maxCoord(): Float64 = 1000000000000000.0

    def blocksOf(idx: Vector[Int32], ps: Vector[Float64], m: Vector[Float64], step: Int32, i: Int32, acc: List[Block]): Option[List[Block]] =
        if (i >= Vector.length(idx)) Some(List.reverse(acc))
        else {
            let end = i + Int32.min(step, Vector.length(idx) - i);
            let hi = maxCoord();
            match boundsOf(idx, ps, i, end, hi, hi, hi, -hi, -hi, -hi) {
                case None => None
                case Some(box) => blocksOf(idx, ps, m, step, end, { start = i, box = worldBox(m, box) } :: acc)
            }
        }

    def boundsOf(idx: Vector[Int32], ps: Vector[Float64], i: Int32, end: Int32, x0: Float64, y0: Float64, z0: Float64, x1: Float64, y1: Float64, z1: Float64): Option[Mesh3d.Bounds] =
        if (i >= end) Some({ min = Vec3.v3(x0, y0, z0), max = Vec3.v3(x1, y1, z1) })
        else {
            let k = Vector.get(i, idx);
            if (k < 0 or k >= Vector.length(ps) / 3) None
            else {
                let x = Vector.get(k * 3, ps); let y = Vector.get(k * 3 + 1, ps); let z = Vector.get(k * 3 + 2, ps);
                if (not (Float64.abs(x) <= maxCoord() and Float64.abs(y) <= maxCoord() and Float64.abs(z) <= maxCoord())) None
                else boundsOf(idx, ps, i + 1, end, Float64.min(x0,x), Float64.min(y0,y), Float64.min(z0,z), Float64.max(x1,x), Float64.max(y1,y), Float64.max(z1,z))
            }
        }

    // WhyNot: 変換後の座標の大きさだけで余白を決めない。大きな項が打ち消し合っても Float32 の丸めによるずれは残る。
    def worldBox(m: Vector[Float64], b: Mesh3d.Bounds): Mesh3d.Bounds =
        let axis = (i: Int32) -> {
            let a = Vector.get(i, m); let c = Vector.get(i + 1, m); let d = Vector.get(i + 2, m); let t = Vector.get(i + 3, m);
            let x = a * b#min#x; let u = a * b#max#x;
            let y = c * b#min#y; let v = c * b#max#y;
            let z = d * b#min#z; let w = d * b#max#z;
            let mag = (p,q) -> Float64.max(Float64.abs(p), Float64.abs(q));
            let pad = 0.01 + 0.00001 * (mag(x,u) + mag(y,v) + mag(z,w) + Float64.abs(t));
            (Float64.min(x,u) + Float64.min(y,v) + Float64.min(z,w) + t - pad,
             Float64.max(x,u) + Float64.max(y,v) + Float64.max(z,w) + t + pad)
        };
        let (x,u) = axis(0); let (y,v) = axis(4); let (z,w) = axis(8);
        { min = Vec3.v3(x,y,z), max = Vec3.v3(u,v,w) }

    /// 隣り合う区間をまとめ、元の描画順を保つ。全区間が見えるときは従来の draw を使う。
    pub def selectionOf(f: Frustum.Frustum, rows: List[Row]): Selection =
        let id = Mat4.identity();
        rows |> List.filterMap(r -> {
            let spans = visible(f, id, r#blocks, r#count, -1, Nil);
            match spans {
                case (0, n) :: Nil if n == r#count => None
                case _ => Some((r#first, spans))
            }
        })

    def visible(f: Frustum.Frustum, id: Mat4.Mat4, blocks: List[Block], end: Int32, start: Int32, acc: List[(Int32, Int32)]): List[(Int32, Int32)] =
        match blocks {
            case Nil => List.reverse(if (start < 0) acc else (start, end - start) :: acc)
            case b :: rest =>
                if (Frustum.intersectsBox(f, b#box#min, b#box#max, id))
                    visible(f, id, rest, end, if (start < 0) b#start else start, acc)
                else visible(f, id, rest, end, -1, if (start < 0) acc else (start, b#start - start) :: acc)
        }
}
