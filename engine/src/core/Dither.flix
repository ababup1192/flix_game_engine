/// Dither — 2D の画素の道具。コードで絵を作る時の、少ない段数・少ない色へ丸める時の「ならし」（Bayer の並びのディザ）と色の丸め。
/// Scene3d.DitherPattern・Scene3d.Psx.ditherAt（3D の描き手が画面の色へ足す量）とは別の物。表の元はこの mod で、Psx と Render3dShaders もここを呼ぶ。
/// 座標は負でも正しく数える（x と y は 2 の冪の下位ビットを取るので、負の側も正の側と同じ周期で並ぶ）。
/// WhyNot: PxTerrain の Bayer（abs の剰余）には寄せない — 負の側の並びが変わり、描き出し済みの地形の絵が変わる。
pub mod Dither {

    /// 4×4 の Bayer のしきい値（(行列の値 + 0.5) ÷ 16 で 1/32〜31/32）。上の行が y = 0。4 画素の周期。
    pub def bayer4(x: Int32, y: Int32): Float64 =
        (Int32.toFloat64(bayer4Index(x, y)) + 0.5) / 16.0

    /// 8×8 の Bayer のしきい値（(行列の値 + 0.5) ÷ 64）。8 画素の周期。
    pub def bayer8(x: Int32, y: Int32): Float64 =
        (Int32.toFloat64(bayer8Index(x, y)) + 0.5) / 64.0

    /// ならしに使う Bayer 行列の大きさ（Bayer4 = 4 画素周期・Bayer8 = 8 画素周期でなめらか）。
    pub enum BayerSize {
        case Bayer4
        case Bayer8
    }

    /// 0..1 の値 v（範囲の外は端に寄せる）を levels 段（2 以上）のどれかに丸めた段の番号（0〜levels − 1）。
    /// 段の間の値は画素 (x, y) の size のしきい値（bayer4 / bayer8）で上下の段へ振り分け、平らな値でも細かい模様になる。levels が 2 未満なら 0。
    /// WhyNot: Float64.max / min / floor と bayer4 / bayer8 の割り算を使わない — 画素ごとに呼ばれ、ブラウザ版（wasm）では Math の呼び出しと Float64 の往復が時間に出る。しきい値は 2 の冪を掛けて整数と比べても同じ結果（ビット単位で厳密）。
    pub def toLevels(v: Float64, levels: Int32, size: BayerSize, x: Int32, y: Int32): Int32 =
        if (levels < 2) 0
        else {
            let clamped = if (v < 0.0) 0.0 else if (v > 1.0) 1.0 else v;
            let scaled = clamped * Int32.toFloat64(levels - 1);
            let base = Float64.truncateToInt32(scaled);
            let frac = scaled - Int32.toFloat64(base);
            let bump = match size {
                case BayerSize.Bayer4 => if (frac * 32.0 > Int32.toFloat64(2 * bayer4Index(x, y) + 1)) 1 else 0
                case BayerSize.Bayer8 => if (frac * 128.0 > Int32.toFloat64(2 * bayer8Index(x, y) + 1)) 1 else 0
            };
            Int32.min(levels - 1, base + bump)
        }

    /// palette（ARGB）のうち color（ARGB）に一番近い色。近さは RGB の差の 2 乗の和（alpha は見ない）で、同じ近さなら先の色。
    /// palette が空なら color のまま。
    pub def nearest(palette: Vector[Int32], color: Int32): Int32 =
        nearestFrom(palette, color, 0, color, Int32.maxValue())

    /// palette の i 番目以降から一番近い色を探す（best・bestDistance = ここまでの勝ち）。画素ごとに呼ばれるので、タプルを作らず末尾再帰で回す。
    def nearestFrom(palette: Vector[Int32], color: Int32, i: Int32, best: Int32, bestDistance: Int32): Int32 =
        if (i >= Vector.length(palette)) best
        else {
            let candidate = Vector.get(i, palette);
            let d = rgbDistance(candidate, color);
            if (d < bestDistance) nearestFrom(palette, color, i + 1, candidate, d)
            else nearestFrom(palette, color, i + 1, best, bestDistance)
        }

    /// 4×4 の行列の値。2×2 の行列 [[0, 2], [3, 1]] を 2 段重ねた形（下位ビットが細かい模様）。
    def bayer4Index(x: Int32, y: Int32): Int32 =
        4 * bayer2Index(Int32.bitwiseAnd(x, 1), Int32.bitwiseAnd(y, 1))
            + bayer2Index(Int32.bitwiseAnd(Int32.rightShift(x, 1), 1), Int32.bitwiseAnd(Int32.rightShift(y, 1), 1))

    def bayer8Index(x: Int32, y: Int32): Int32 =
        4 * bayer4Index(x, y)
            + bayer2Index(Int32.bitwiseAnd(Int32.rightShift(x, 2), 1), Int32.bitwiseAnd(Int32.rightShift(y, 2), 1))

    /// 2×2 の行列 [[0, 2], [3, 1]] の (bx, by)（0 か 1）。
    def bayer2Index(bx: Int32, by: Int32): Int32 = 2 * bx + 3 * by - 4 * bx * by

    def rgbDistance(a: Int32, b: Int32): Int32 =
        let dr = channel(16, a) - channel(16, b);
        let dg = channel(8, a) - channel(8, b);
        let db = channel(0, a) - channel(0, b);
        dr * dr + dg * dg + db * db

    def channel(shift: Int32, argb: Int32): Int32 =
        Int32.bitwiseAnd(Int32.logicalRightShift(dist = shift, argb), 255)
}
