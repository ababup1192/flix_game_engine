// Scene3d.Internal.BakedLayout — ベイクした影（Scene3d.BakedShadows）の絵の並べ方。形の面（island）を texel の矩形に切り、1 つの置いた物の矩形の塊（block）へ詰め、2 本目の uv に写す。
// ベイクする側（engine_tools の ShadowmaskBake）と遊ぶ側（Scene3d.withBakedShadows）が同じ形から同じ並べ方を作るので、ここだけが並べ方を決める。

/// 軸にそろった平らな面だけを扱う（ボクセルの箱）。面は、頂点の番号が前の三角形とつながる限り続く三角形の連なり（四角 1 枚・多角形 1 つ）。
pub mod Scene3d.Internal.BakedLayout {

    /// 面 1 枚。vertices = 頂点の番号・axis = 法線の軸（0 = x・1 = y・2 = z）・plane = その軸の座標・sign = 法線の向き（±1）・
    /// uMin と vMin = 面の中の座標の最小・w と h = texel の数（面の縁を覆う数。1 以上）。
    /// 面の中の座標 (u, v) は coordsOf の約束（x の面は (z, y)・y の面は (x, z)・z の面は (x, y)）。
    pub type alias Island = { vertices = List[Int32], axis = Int32, plane = Float64, sign = Float64, uMin = Float64, vMin = Float64, w = Int32, h = Int32 }

    /// 塊の中の面の矩形の左上（余白を含む）。
    pub type alias Placement = { x = Int32, y = Int32 }

    def coordsOf(axis: Int32, x: Float64, y: Float64, z: Float64): (Float64, Float64) =
        if (axis == 0) (z, y) else if (axis == 1) (x, z) else (x, y)

    /// 面の中の座標 (u, v) の world の点。
    def pointOf(axis: Int32, plane: Float64, u: Float64, v: Float64): (Float64, Float64, Float64) =
        if (axis == 0) (plane, v, u) else if (axis == 1) (u, plane, v) else (u, v, plane)

    /// 面の外向きの法線。
    pub def normalOf(i: Island): (Float64, Float64, Float64) =
        if (i#axis == 0) (i#sign, 0.0, 0.0) else if (i#axis == 1) (0.0, i#sign, 0.0) else (0.0, 0.0, i#sign)

    /// 面の texel (i, j) の中心の world の点（余白の texel は縁の texel と同じ値にするので、呼ぶ側が 0..w − 1・0..h − 1 に寄せてから渡す）。
    pub def texelPointOf(texel: Float64, island: Island, i: Int32, j: Int32): (Float64, Float64, Float64) =
        pointOf(island#axis, island#plane, island#uMin + (Int32.toFloat64(i) + 0.5) * texel, island#vMin + (Int32.toFloat64(j) + 0.5) * texel)

    /// 形（world に置いた頂点の位置と法線・番号）の面の並び。軸にそろっていない面・平らでない面・2 つの面に入る頂点（2 本目の uv を 1 つしか持てない）は Err。
    pub def islandsOf(texel: Float64, positions: Vector[Float64], normals: Vector[Float64], indices: Vector[Int32]): Result[String, List[Island]] =
        let parts = partsOf(indices);
        let count = parts |> List.sumWith(List.length);
        if (Set.size(parts |> List.flatten |> List.toSet) != count) Err("Scene3d.BakedLayout: 2 つの面に入る頂点がある（離れた三角形が頂点の番号を分け合う）— ベイクする物は面ごとに頂点を持つ形にする")
        else parts |> List.foldLeft((acc, part) -> match acc {
            case Err(e)   => Err(e)
            case Ok(done) => islandOf(texel, positions, normals, part) |> Result.map(found -> match found { case Some(island) => island :: done case None => done })
        }, Ok(Nil)) |> Result.map(List.reverse)

    /// 三角形を前から見て、頂点の番号が今の面とつながらない三角形から次の面にした、面ごとの頂点の番号。
    // WhyNot: 位置が同じ頂点で面をつなげない — 隣り合う同じ平面の四角を 1 枚にすると、頂点ごとの光（AO）と同じ並べ方を取り違える物が出る。ボクセルの形は四角ごとに頂点を持つので、番号でつなげば四角 1 枚になる。
    def partsOf(indices: Vector[Int32]): List[List[Int32]] =
        let triangles = Vector.length(indices) / 3;
        let (current, done) = List.range(0, triangles) |> List.foldLeft((acc, t) -> {
            let (now, finished) = acc;
            let a = Vector.get(3 * t, indices);
            let b = Vector.get(3 * t + 1, indices);
            let c = Vector.get(3 * t + 2, indices);
            let touches = List.isEmpty(now) or List.memberOf(a, now) or List.memberOf(b, now) or List.memberOf(c, now);
            if (touches) (addNew(a, addNew(b, addNew(c, now))), finished)
            else (addNew(a, addNew(b, addNew(c, Nil))), now :: finished)
        }, (Nil, Nil));
        List.reverse(if (List.isEmpty(current)) done else current :: done)

    def addNew(x: Int32, xs: List[Int32]): List[Int32] = if (List.memberOf(x, xs)) xs else x :: xs

    def axisOf(nx: Float64, ny: Float64, nz: Float64): Int32 =
        let ax = Float64.abs(nx);
        let ay = Float64.abs(ny);
        let az = Float64.abs(nz);
        if (ax >= ay and ax >= az) 0 else if (ay >= az) 1 else 2

    def component(axis: Int32, x: Float64, y: Float64, z: Float64): Float64 = if (axis == 0) x else if (axis == 1) y else z

    // WhyNot: 面積 0 の面（法線が 0）を Err にしない — 厚みを 0 にした箱の側面は何も描かれず、2 本目の uv が要らない。
    def islandOf(texel: Float64, positions: Vector[Float64], normals: Vector[Float64], part: List[Int32]): Result[String, Option[Island]] = match List.head(part) {
        case None        => Err("Scene3d.BakedLayout: 空の面")
        case Some(first) =>
            let at = (v: Int32) -> (Vector.get(3 * v, positions), Vector.get(3 * v + 1, positions), Vector.get(3 * v + 2, positions));
            let (nx, ny, nz) = (Vector.get(3 * first, normals), Vector.get(3 * first + 1, normals), Vector.get(3 * first + 2, normals));
            let axis = axisOf(nx, ny, nz);
            let along = component(axis, nx, ny, nz);
            let (fx, fy, fz) = at(first);
            let plane = component(axis, fx, fy, fz);
            let flat = List.forAll(v -> { let (x, y, z) = at(v); Float64.abs(component(axis, x, y, z) - plane) < 1.0e-3 }, part);
            if (nx * nx + ny * ny + nz * nz < 0.25) Ok(None)
            else if (Float64.abs(along) < 0.999) Err("Scene3d.BakedLayout: 軸にそろっていない面がある（頂点 ${first} の法線 (${nx}, ${ny}, ${nz})）— ベイクする物はボクセルのような軸にそろった面の形にする")
            else if (not flat) Err("Scene3d.BakedLayout: 平らでない面がある（頂点 ${first} を含む面）")
            else {
                let coords = part |> List.map(v -> { let (x, y, z) = at(v); coordsOf(axis, x, y, z) });
                let uMin = coords |> List.map(fst) |> List.minimum |> Option.getWithDefault(0.0);
                let uMax = coords |> List.map(fst) |> List.maximum |> Option.getWithDefault(0.0);
                let vMin = coords |> List.map(snd) |> List.minimum |> Option.getWithDefault(0.0);
                let vMax = coords |> List.map(snd) |> List.maximum |> Option.getWithDefault(0.0);
                Ok(Some({ vertices = part, axis = axis, plane = plane, sign = if (along >= 0.0) 1.0 else -1.0, uMin = uMin, vMin = vMin,
                          w = texelsOf(uMax - uMin, texel), h = texelsOf(vMax - vMin, texel) }))
            }
    }

    /// 長さ extent を覆う texel の数（1 以上。わずかな誤差で 1 つ増やさない）。
    def texelsOf(extent: Float64, texel: Float64): Int32 =
        Int32.max(1, Float64.truncateToInt32(Float64.ceil(extent / texel - 1.0e-4)))

    /// 面の矩形（余白 margin texel を足した大きさ）。
    def rectWidthOf(i: Island, margin: Int32): Int32 = i#w + 2 * margin

    def rectHeightOf(i: Island, margin: Int32): Int32 = i#h + 2 * margin

    /// 塊の幅: 一番幅広い面の矩形が入り、ほぼ正方形になる幅（atlasWidth を超えない）。入らない面があれば Err。
    pub def blockWidthOf(islands: List[Island], margin: Int32, atlasWidth: Int32): Result[String, Int32] =
        let widest = islands |> List.map(i -> rectWidthOf(i, margin)) |> List.maximum |> Option.getWithDefault(1);
        let area = islands |> List.foldLeft((acc, i) -> acc + rectWidthOf(i, margin) * rectHeightOf(i, margin), 0);
        let square = Float64.truncateToInt32(Float64.ceil(Num.sqrt(1.2 * Int32.toFloat64(area))));
        if (widest > atlasWidth) Err("Scene3d.BakedLayout: 面の矩形の幅 ${widest} が絵の幅 ${atlasWidth} に入らない — texel を粗くするか、形を割る")
        else Ok(Int32.min(atlasWidth, Int32.max(widest, square)))

    /// 面を前から幅 blockWidth の段へ詰めた矩形の左上（面と同じ並び）と、塊の高さ。
    // WhyNot: 面を大きい順に並べ替えて詰めない — 並べ替えは形の同じ頂点の並びから同じ結果を作る約束を、面の大きさの同点の順に依らせる。前から詰めれば入力の順で決まる。
    pub def layoutOf(islands: List[Island], blockWidth: Int32, margin: Int32): (List[Placement], Int32) =
        let (_, rowY, rowHeight, placed) = islands |> List.foldLeft((acc, i) -> {
            let (x0, y0, rowHeight0, out) = acc;
            let cw = rectWidthOf(i, margin);
            let ch = rectHeightOf(i, margin);
            let wrap = x0 > 0 and x0 + cw > blockWidth;
            let x1 = if (wrap) 0 else x0;
            let y1 = if (wrap) y0 + rowHeight0 else y0;
            let rowHeight1 = if (wrap) 0 else rowHeight0;
            (x1 + cw, y1, Int32.max(rowHeight1, ch), { x = x1, y = y1 } :: out)
        }, (0, 0, 0, Nil));
        (List.reverse(placed), rowY + rowHeight)

    /// 頂点ごとの 2 本目の uv（絵の左上が (0, 0)）。面に入っていない頂点は (0, 0)。originX と originY = 塊の左上の画素。
    /// texel の中心は画素の座標で整数 + 0.5 になるので、面の縁は余白の手前の画素の端に当たる。
    pub def uv2Of(vertexCount: Int32, positions: Vector[Float64], islands: List[Island], placements: List[Placement], origin: (Int32, Int32),
                  atlas: (Int32, Int32), texel: Float64, margin: Int32): Vector[Float64] = region rc {
        let (originX, originY) = origin;
        let (atlasWidth, atlasHeight) = atlas;
        let out = Array.repeat(rc, vertexCount * 2, 0.0);
        List.zip(islands, placements) |> List.forEach(pair -> {
            let (island, p) = pair;
            island#vertices |> List.forEach(v -> {
                let (u, w) = coordsOf(island#axis, Vector.get(3 * v, positions), Vector.get(3 * v + 1, positions), Vector.get(3 * v + 2, positions));
                let px = Int32.toFloat64(originX + p#x + margin) + (u - island#uMin) / texel;
                let py = Int32.toFloat64(originY + p#y + margin) + (w - island#vMin) / texel;
                Array.put(px / Int32.toFloat64(atlasWidth), 2 * v, out);
                Array.put(py / Int32.toFloat64(atlasHeight), 2 * v + 1, out)
            })
        });
        Array.toVector(out)
    }

    /// 形の位置 positions（形の座標）を world の行列 rows（Mat4.asRows）で写した位置。
    pub def worldPositionsOf(rows: Vector[Float64], positions: Vector[Float64]): Vector[Float64] =
        let count = Vector.length(positions) / 3;
        Vector.range(0, count * 3) |> Vector.map(k -> {
            let v = k / 3;
            let row = Int32.remainder(k, 3);
            let (x, y, z) = (Vector.get(3 * v, positions), Vector.get(3 * v + 1, positions), Vector.get(3 * v + 2, positions));
            Vector.get(row * 4, rows) * x + Vector.get(row * 4 + 1, rows) * y + Vector.get(row * 4 + 2, rows) * z + Vector.get(row * 4 + 3, rows)
        })

    /// 形の法線 normals を normalMatrix の行 rows で写した長さ 1 の法線。
    pub def worldNormalsOf(rows: Vector[Float64], normals: Vector[Float64]): Vector[Float64] =
        let count = Vector.length(normals) / 3;
        let one = (v: Int32) -> {
            let (x, y, z) = (Vector.get(3 * v, normals), Vector.get(3 * v + 1, normals), Vector.get(3 * v + 2, normals));
            let wx = Vector.get(0, rows) * x + Vector.get(1, rows) * y + Vector.get(2, rows) * z;
            let wy = Vector.get(4, rows) * x + Vector.get(5, rows) * y + Vector.get(6, rows) * z;
            let wz = Vector.get(8, rows) * x + Vector.get(9, rows) * y + Vector.get(10, rows) * z;
            let len = Num.sqrt(wx * wx + wy * wy + wz * wz);
            let inv = if (len < 1.0e-12) 0.0 else 1.0 / len;
            (wx * inv, wy * inv, wz * inv)
        };
        Vector.range(0, count * 3) |> Vector.map(k -> { let (x, y, z) = one(k / 3); let r = Int32.remainder(k, 3); if (r == 0) x else if (r == 1) y else z })
}
