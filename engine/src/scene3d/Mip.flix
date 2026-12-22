// Mip — 3D の材質が読む絵の段（mipmap）と、読む段の番号（lod）の式。GL（render_gl の Render3d）と CPU（ShaderEval）が
// 同じ関数で段を作り、同じ式で lod を求める。

/// 絵の段と lod の式。
pub mod Mip {
    import java.lang.Math
    import java.lang.{Float => JFloat}

    /// 段を作る時の、4 つのテクセルの色の平均の仕方。SrgbCurve = 8bit の値を sRGB の曲線の値と見て、線形の量へ戻して平均し、
    /// 8bit の sRGB の値へ戻す（色の絵）・Raw = 8bit の値のまま平均する（法線マップ・数の絵）。α はどちらも 8bit の値のまま平均する。
    pub enum Average with Eq, ToString {
        case SrgbCurve
        case Raw
    }

    /// テクスチャ 1 枚ぶんの画素（ARGB・正立・行優先）。Tex ノードが CPU 側で標本する素材。
    /// GL の pass ターゲットは上下逆格納だが描き出しの pass 画像は正立なので、CPU 側は反転しない
    /// （反転の吸収は GL の uTexFlip だけが持つ既存の非対称と同型）。
    pub type alias TexData = { width = Int32, height = Int32, pixels = Vector[Int32] }

    /// 絵 tex の段の列（段 0 = tex・1 × 1 まで）。次の段の辺は floor(n / 2)（1 未満にはしない）で、
    /// 次の段のテクセル (i, j) は前の段の (2i..2i+1, 2j..2j+1) の 4 つの平均（前の段の外へはみ出す列と行は端のテクセルを繰り返す）。
    /// Raw と α は ARGB の成分ごとに (和 + 2) / 4 の切り捨て。SrgbCurve の rgb は 4 つの線形の量の平均を、
    /// Texture3d.linearToSrgb × 255 の四捨五入と同じ 8bit の値へ戻す（白と黒の市松の 1 段上は 188）。
    // WhyNot: GL の glGenerateMipmap に任せない — 縮め方がドライバ任せで、CPU の描き出しと段の中身がそろわない。
    // WhyNot: sRGB の式を Mip に写さない — 式は Texture3d に 1 つだけ置く（今の呼び手は 3D の描き手だけで、2D の絵は段を作らない）。
    // WhyNot: テクセルごとに pow を呼ばない — GL は描く糸の中で最初に貼る時に段を作るので、2048² の絵でそのコマがつっかえる。
    //   8bit の値は 256 通りなので、戻す表と 8bit へ戻すしきい値を 1 回作って引く。
    // WhyNot: 段ごとに Vector と List.range のクロージャーで回さない — 画素ごとに箱が作られ、1024² の絵 1 枚で 20 ms かかる
    //   （たまにしか出ない物を初めて描くコマが跳ねる）。中間の段は配列のまま次の段へ渡す。
    pub def build(average: Average, tex: TexData): List[TexData] = region rc {
        let tables = tablesOf(rc, average);
        if (isLastLevel(tex#width, tex#height)) tex :: Nil
        else tex :: halveAll(rc, tables, tex#width, tex#height, Vector.toArray(rc, tex#pixels))
    }

    def isLastLevel(w: Int32, h: Int32): Bool = w <= 0 or h <= 0 or (w == 1 and h == 1)

    def halveAll(rc: Region[r], tables: Tables[r], w: Int32, h: Int32, src: Array[Int32, r]): List[TexData] \ Read[r] + Write[r] =
        let (nw, nh) = halfSize(w, h);
        let out = halveArray(rc, tables, w, h, src);
        let level = { width = nw, height = nh, pixels = Array.toVector(out) };
        if (isLastLevel(nw, nh)) level :: Nil else level :: halveAll(rc, tables, nw, nh, out)

    /// tex の長い辺が maxSide 以下になるまで、Raw の段と同じ縮め方で半分にした絵（もう収まっていれば tex のまま）。
    /// Raw の段の列の頭を落とした物と同じ画素になる（読み込みの時に大きすぎる絵を縮める・取り込みの最大サイズと同じ）。
    // WhyNot: 色の絵を SrgbCurve で縮めない — 読み込みの時は絵の使い方（色か法線か）を知らない。
    pub def shrinkTo(maxSide: Int32, tex: TexData): TexData =
        if (fitsIn(maxSide, tex#width, tex#height)) tex
        else region rc {
            let (w, h, pixels) = shrinkArray(rc, tablesOf(rc, Average.Raw), maxSide, tex#width, tex#height, Vector.toArray(rc, tex#pixels));
            { width = w, height = h, pixels = Array.toVector(pixels) }
        }

    def fitsIn(maxSide: Int32, w: Int32, h: Int32): Bool =
        Int32.max(w, h) <= Int32.max(1, maxSide) or (w <= 1 and h <= 1)

    def shrinkArray(rc: Region[r], tables: Tables[r], maxSide: Int32, w: Int32, h: Int32, src: Array[Int32, r]): (Int32, Int32, Array[Int32, r]) \ Read[r] + Write[r] =
        if (fitsIn(maxSide, w, h)) (w, h, src)
        else {
            let (nw, nh) = halfSize(w, h);
            shrinkArray(rc, tables, maxSide, nw, nh, halveArray(rc, tables, w, h, src))
        }

    /// rgb の平均の材料。srgb = 偽なら 8bit の値のまま平均する（Raw）。真なら toLinear = 8bit の値 → 線形の量の表と、
    /// edges = 8bit へ戻すしきい値（k − 1 番 = 8bit の値 k の下の端を線形の量にした値）で平均する（SrgbCurve）。
    /// starts = 線形の量の 0〜1 を bucketCount() 等分した区間 b の左の端 b / bucketCount() 以下のしきい値の数（数え始める位置）。
    type alias Tables[r: Region] = { srgb = Bool, toLinear = Array[Float64, r], edges = Array[Float64, r], starts = Array[Int32, r] }

    def tablesOf(rc: Region[r], average: Average): Tables[r] \ Read[r] + Write[r] = match average {
        case Average.Raw       => { srgb = false, toLinear = Array.empty(rc, 0), edges = Array.empty(rc, 0), starts = Array.empty(rc, 0) }
        case Average.SrgbCurve =>
            let edges = Vector.range(1, 256) |> Vector.map(k -> Texture3d.srgbToLinear((Int32.toFloat64(k) - 0.5) / 255.0)) |> Vector.toArray(rc);
            let starts = Vector.range(0, bucketCount() + 1)
                |> Vector.map(b -> countFrom(Int32.toFloat64(b) / Int32.toFloat64(bucketCount()), edges, 0)) |> Vector.toArray(rc);
            { srgb = true,
              toLinear = Vector.range(0, 256) |> Vector.map(v -> Texture3d.srgbToLinear(Int32.toFloat64(v) / 255.0)) |> Vector.toArray(rc),
              edges = edges, starts = starts }
    }

    /// 線形の量の 0〜1 を分ける区間の数（2 の冪なので、区間の端は Float64 で丸めずに表せる）。
    def bucketCount(): Int32 = 4096

    def halfSize(w: Int32, h: Int32): (Int32, Int32) = (Int32.max(1, w / 2), Int32.max(1, h / 2))

    /// w × h の src の 1 段上（halfSize の大きさ）。
    def halveArray(rc: Region[r], tables: Tables[r], w: Int32, h: Int32, src: Array[Int32, r]): Array[Int32, r] \ Read[r] + Write[r] =
        let (nw, nh) = halfSize(w, h);
        let out = Array.empty(rc, nw * nh);
        let size = { w = w, h = h, nw = nw, nh = nh };
        fillRows(nw, nh, out, (start, end) -> halveRows(tables, size, src, out, start, end))

    /// 1 段の画素がこの数より少なければ、行を分けずに 1 本で縮める。
    // WhyNot: 小さい段まで分けない — 糸を立てて待ち合わせる費用が、縮める計算を超える。
    def parallelTexels(): Int32 = 65536

    /// nh 行を fill(始まり, 終わりの次) で全部埋めた out。大きい段は行の範囲に分けて同時に埋める（範囲ごとに書く行が別なので、画素は 1 本で埋めた時と同じ）。
    // WhyNot: 1 本の糸だけで縮めない — 2048² の絵が何十枚もある 3D のゲームでは、起動の先作りの時間の半分以上がここになる。
    // WhyNot: 埋めた行の数を捨てない — 純粋と見なした式は、値を使わないとコンパイラーが消してよい。
    // WhyNot: par の最後に区間を置かない — 末尾の式はほかの結果を待った後で評価される（MultiMesh3d の mapOrdered と同じ）。
    def fillRows(nw: Int32, nh: Int32, out: Array[a, r], fill: (Int32, Int32) -> Unit \ Read[r] + Write[r]): Array[a, r] \ Read[r] + Write[r] =
        if (nw * nh < parallelTexels() or nh < 8 or not MultiMesh3d.Internal.Parallel.enabled()) { fill(0, nh); out }
        else {
            let part = k -> {
                let start = k * nh / 8;
                let end = (k + 1) * nh / 8;
                unchecked_cast({ fill(start, end); end - start } as _ \ {})
            };
            let filled = par (a <- part(0); b <- part(1); c <- part(2); d <- part(3); e <- part(4); f <- part(5); g <- part(6); h <- part(7); _ <- ())
                yield a + b + c + d + e + f + g + h;
            filledOrBug(filled, nh, out)
        }

    /// 埋めた行の数 filled が nh とそろった out。
    def filledOrBug(filled: Int32, nh: Int32, out: Array[a, r]): Array[a, r] =
        if (filled == nh) out else bug!("Mip.fillRows: 埋めた行の数が合わない")

    def halveRows(tables: Tables[r], size: { w = Int32, h = Int32, nw = Int32, nh = Int32 }, src: Array[Int32, r], out: Array[Int32, r], j: Int32, end: Int32): Unit \ Read[r] + Write[r] =
        if (j >= end) ()
        else {
            let row0 = Int32.min(2 * j, size#h - 1) * size#w;
            let row1 = Int32.min(2 * j + 1, size#h - 1) * size#w;
            let cols = { w = size#w, row0 = row0, row1 = row1, nw = size#nw, outRow = j * size#nw };
            halveCols(tables#srgb, { toLinear = tables#toLinear, edges = tables#edges, starts = tables#starts }, cols, src, out, 0);
            halveRows(tables, size, src, out, j + 1, end)
        }

    // WhyNot: 画素ごとにレコードのフィールドを引かず、平均の仕方を関数で渡さない — フィールドは名前で探し、関数の値は呼ぶたびに
    //   作り直すので、内側のループでは毎回の手間になる。行ごとに 1 回だけ取り出して素の引数で回す。
    def halveCols(srgb: Bool, t: { toLinear = Array[Float64, r], edges = Array[Float64, r], starts = Array[Int32, r] },
                  cols: { w = Int32, row0 = Int32, row1 = Int32, nw = Int32, outRow = Int32 }, src: Array[Int32, r], out: Array[Int32, r], i: Int32): Unit \ Read[r] + Write[r] =
        halveColsFrom(srgb, t#toLinear, t#edges, t#starts, cols#w, cols#row0, cols#row1, cols#nw, cols#outRow, src, out, i)

    def halveColsFrom(srgb: Bool, toLinear: Array[Float64, r], edges: Array[Float64, r], starts: Array[Int32, r], w: Int32, row0: Int32, row1: Int32,
                      nw: Int32, outRow: Int32, src: Array[Int32, r], out: Array[Int32, r], i: Int32): Unit \ Read[r] + Write[r] =
        if (i >= nw) ()
        else {
            let x0 = Int32.min(2 * i, w - 1);
            let x1 = Int32.min(2 * i + 1, w - 1);
            let a = Array.get(row0 + x0, src);
            let b = Array.get(row0 + x1, src);
            let c = Array.get(row1 + x0, src);
            let d = Array.get(row1 + x1, src);
            let pixel = if (srgb) srgbPixel(toLinear, edges, starts, a, b, c, d) else rawPixel(a, b, c, d);
            Array.put(pixel, outRow + i, out);
            halveColsFrom(srgb, toLinear, edges, starts, w, row0, row1, nw, outRow, src, out, i + 1)
        }

    /// 4 つの ARGB の成分ごとの平均（8bit の値のまま）。
    def rawPixel(a: Int32, b: Int32, c: Int32, d: Int32): Int32 =
        Int32.bitwiseOr(Int32.bitwiseOr(rawMeanOf(24, a, b, c, d), rawMeanOf(16, a, b, c, d)),
                        Int32.bitwiseOr(rawMeanOf(8, a, b, c, d), rawMeanOf(0, a, b, c, d)))

    /// 4 つの ARGB の平均（α は 8bit の値のまま・rgb は線形の量の平均を 8bit の sRGB の値へ）。
    def srgbPixel(toLinear: Array[Float64, r], edges: Array[Float64, r], starts: Array[Int32, r], a: Int32, b: Int32, c: Int32, d: Int32): Int32 \ Read[r] + Write[r] =
        Int32.bitwiseOr(Int32.bitwiseOr(rawMeanOf(24, a, b, c, d), srgbMeanOf(toLinear, edges, starts, 16, a, b, c, d)),
                        Int32.bitwiseOr(srgbMeanOf(toLinear, edges, starts, 8, a, b, c, d), srgbMeanOf(toLinear, edges, starts, 0, a, b, c, d)))

    /// 4 つの ARGB の、shift ビット目から 8 ビットの色の成分の、線形の量の平均を 8bit の sRGB の値へ戻して同じ位置に置いた値。
    def srgbMeanOf(toLinear: Array[Float64, r], edges: Array[Float64, r], starts: Array[Int32, r], shift: Int32, a: Int32, b: Int32, c: Int32, d: Int32): Int32 \ Read[r] + Write[r] =
        let m = (Array.get(channelOf(shift, a), toLinear) + Array.get(channelOf(shift, b), toLinear)
                 + Array.get(channelOf(shift, c), toLinear) + Array.get(channelOf(shift, d), toLinear)) / 4.0;
        let bucket = Int32.min(bucketCount(), Int32.max(0, Float64.truncateToInt32(m * Int32.toFloat64(bucketCount()))));
        Int32.leftShift(countFrom(m, edges, Array.get(bucket, starts)), shift)

    /// 並び edges（小さい順）の k 番から先で x 以下の物を数え足した数（k 番より前は x 以下と分かっている時に呼ぶ）。
    // WhyNot: 255 本のしきい値を毎回二分探索しない — 平均は画素ごとにばらつき、分かれ道の読みが外れ続けて 1024² の絵 1 枚に 30 ms かかる。
    //   区間の左の端までの数から数え始めれば、ほとんどの画素は 1〜2 本比べて済む（同じ比べで決めるので、答えは二分探索と同じ）。
    def countFrom(x: Float64, edges: Array[Float64, r], k: Int32): Int32 \ Read[r] + Write[r] =
        if (k < Array.length(edges) and Array.get(k, edges) <= x) countFrom(x, edges, k + 1) else k

    // WhyNot: Int32.logicalRightShift で取り出さない — 呼ぶたびに引数のレコードを作る。下の 8 ビットだけを残すので、符号を引きずる rightShift で同じ値になる。
    def channelOf(shift: Int32, x: Int32): Int32 = Int32.bitwiseAnd(Int32.rightShift(x, shift), 255)

    /// 4 つの ARGB の、shift ビット目から 8 ビットの成分の平均（(和 + 2) / 4 の切り捨て）を同じ位置に置いた値。
    def rawMeanOf(shift: Int32, a: Int32, b: Int32, c: Int32, d: Int32): Int32 =
        Int32.leftShift((channelOf(shift, a) + channelOf(shift, b) + channelOf(shift, c) + channelOf(shift, d) + 2) / 4, shift)

    /// half の絵（width × height・halves = 1 画素 r, g, b, α の half の bit・行優先）の段の列 (幅, 高さ, half の bit)（段 0 = 元の絵・1 × 1 まで）。
    /// 段の辺と 4 つの選び方は build と同じ（はみ出す列と行は端のテクセルを繰り返す）。値は 4 つの線形の量の平均を half に丸めた物。
    /// GL・WebGPU・CPU が同じ段を読む（HDR の環境マップと lightmap）。
    // WhyNot: 段ごとに Vector とクロージャーで回さない — build の WhyNot と同じ。中間の段は配列のまま次の段へ渡す。
    pub def buildRgba16Float(width: Int32, height: Int32, halves: Vector[Int16]): List[(Int32, Int32, Vector[Int16])] = region rc {
        if (isLastLevel(width, height)) (width, height, halves) :: Nil
        else (width, height, halves) :: halveHalfAll(rc, width, height, Vector.toArray(rc, halves))
    }

    def halveHalfAll(rc: Region[r], w: Int32, h: Int32, src: Array[Int16, r]): List[(Int32, Int32, Vector[Int16])] \ Read[r] + Write[r] =
        let (nw, nh) = halfSize(w, h);
        let out = Array.empty(rc, nw * nh * 4);
        let filled = fillRows(nw, nh, out, (start, end) -> halveHalfRows(w, h, nw, src, out, start, end));
        let level = (nw, nh, Array.toVector(filled));
        if (isLastLevel(nw, nh)) level :: Nil else level :: halveHalfAll(rc, nw, nh, out)

    def halveHalfRows(w: Int32, h: Int32, nw: Int32, src: Array[Int16, r], out: Array[Int16, r], j: Int32, end: Int32): Unit \ Read[r] + Write[r] =
        if (j >= end) ()
        else {
            let row0 = Int32.min(2 * j, h - 1) * w;
            let row1 = Int32.min(2 * j + 1, h - 1) * w;
            halveHalfCols(w, row0, row1, nw, j * nw, src, out, 0);
            halveHalfRows(w, h, nw, src, out, j + 1, end)
        }

    def halveHalfCols(w: Int32, row0: Int32, row1: Int32, nw: Int32, outRow: Int32, src: Array[Int16, r], out: Array[Int16, r], i: Int32): Unit \ Read[r] + Write[r] =
        if (i >= nw) ()
        else {
            let x0 = Int32.min(2 * i, w - 1);
            let x1 = Int32.min(2 * i + 1, w - 1);
            halfMean(src, out, (outRow + i) * 4, (row0 + x0) * 4, (row0 + x1) * 4, (row1 + x0) * 4, (row1 + x1) * 4, 0);
            halfMean(src, out, (outRow + i) * 4, (row0 + x0) * 4, (row0 + x1) * 4, (row1 + x0) * 4, (row1 + x1) * 4, 1);
            halfMean(src, out, (outRow + i) * 4, (row0 + x0) * 4, (row0 + x1) * 4, (row1 + x0) * 4, (row1 + x1) * 4, 2);
            halfMean(src, out, (outRow + i) * 4, (row0 + x0) * 4, (row0 + x1) * 4, (row1 + x0) * 4, (row1 + x1) * 4, 3);
            halveHalfCols(w, row0, row1, nw, outRow, src, out, i + 1)
        }

    /// 4 つのテクセル（a〜d は頭の位置）の成分 c の線形の量の平均を half に丸めて out の at + c へ。
    def halfMean(src: Array[Int16, r], out: Array[Int16, r], at: Int32, a: Int32, b: Int32, e: Int32, d: Int32, c: Int32): Unit \ Read[r] + Write[r] =
        let value = (i: Int32) -> Float32.toFloat64(JFloat.float16ToFloat(Array.get(i + c, src)));
        Array.put(JFloat.floatToFloat16(RenderUtil.f32((value(a) + value(b) + value(e) + value(d)) / 4.0)), at + c, out)

    /// 絵を読む座標の、画面の右隣と下隣の画素との差（uv の単位）。
    pub type alias Derivatives = { dudx = Float64, dvdx = Float64, dudy = Float64, dvdy = Float64 }

    /// 読む段の番号（GL と CPU で同じ式）。差の各成分から floor(d + 0.5) を引き（REPEAT で座標が 1 跳ぶ継ぎ目の画素で
    /// 段が急に上がらないようにする）、ρ = max(|(du/dx·w, dv/dx·h)|, |(du/dy·w, dv/dy·h)|)・lod = clamp(log2(ρ), 0, levels − 1)。
    /// width・height は段 0 の寸法・levels は段の数（1 なら 0）。
    // WhyNot: round で差し引かない — GLSL の round は 0.5 をどちらへ丸めるかが実装任せで、GL と CPU がそろわない。
    pub def lodOf(d: Derivatives, width: Int32, height: Int32, levels: Int32): Float64 =
        let wrapped = (x: Float64) -> x - Float64.floor(x + 0.5);
        let (w, h) = (Int32.toFloat64(width), Int32.toFloat64(height));
        let lengthOf = (a: Float64, b: Float64) -> Num.sqrt(a * a + b * b);
        let rho = Float64.max(lengthOf(wrapped(d#dudx) * w, wrapped(d#dvdx) * h), lengthOf(wrapped(d#dudy) * w, wrapped(d#dvdy) * h));
        if (levels <= 1 or rho <= 1.0) 0.0
        else Float64.min(Int32.toFloat64(levels - 1), log2(rho))

    def log2(x: Float64): Float64 = unchecked_cast((Math.log(x) / Math.log(2.0)) as _ \ {})
}
