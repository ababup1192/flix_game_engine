// ShaderEval.Internal.Lattice — 格子のノイズ（hash・worley・value noise・fbm）の CPU 版。GLSL・WGSL の prelude と同じ形で、格子点の乱数はビットまで同じ。

/// ShaderEval の中身。ゲームからは呼ばない。
pub mod ShaderEval.Internal.Lattice {
    // 近傍 3x3 セルは (-1,-1) (0,-1) (1,-1) (-1,0) … の順（j が外・i が内）に回る。最小を取る順が
    // 変わると同じ距離のときに選ぶ方が変わりうるので、この順を変えない。

    pub def hash1(px: Float64, py: Float64, seed: Int32): Float64 =
        Noise.hash2Unit(latticeCell(px), latticeCell(py), seed)

    /// 格子の番号（floor した値の Int32）。Int32 に入らない値は 0（Noise.value と同じ）。
    pub def latticeCell(f: Float64): Int32 =
        let fl = Float64.floor(f);
        if (fl >= -2147483648.0 and fl <= 2147483647.0) Float64.truncateToInt32(fl) else 0

    pub def worleyF1F2(px: Float64, py: Float64, seed: Int32): (Float64, Float64) =
        let ipx = Float64.floor(px);
        let ipy = Float64.floor(py);
        let fpx = Num.fract(px);
        let fpy = Num.fract(py);
        // 近傍 3x3 セルを走査して最近 F1・次近 F2 を求める。
        def cell(k, f1, f2) =
            if (k >= 9) (f1, f2)
            else {
                let gx = Int32.toFloat64(Int32.remainder(k, 3) - 1);
                let gy = Int32.toFloat64(k / 3 - 1);
                let cx = ipx + gx;
                let cy = ipy + gy;
                let ox = hash1(cx, cy, seed);
                let oy = hash1(cx, cy, Int32.bitwiseXor(seed, 0x5bd1e995));
                let rx = (gx + ox) - fpx;
                let ry = (gy + oy) - fpy;
                let d = Num.sqrt(rx * rx + ry * ry);
                if (d < f1) cell(k + 1, d, f1)
                else if (d < f2) cell(k + 1, f1, d)
                else cell(k + 1, f1, f2)
            };
        cell(0, 8.0, 8.0)

    pub def valueNoise(px: Float64, py: Float64, seed: Int32): Float64 =
        let ipx = Float64.floor(px);
        let ipy = Float64.floor(py);
        let fx = Num.fract(px);
        let fy = Num.fract(py);
        let wx = fx * fx * (3.0 - 2.0 * fx);
        let wy = fy * fy * (3.0 - 2.0 * fy);
        // `+ 0.0` は消さない（-0.0 を +0.0 に変える足し算で、元の Vec2.add と同じ値にする）。
        let a = hash1(ipx, ipy, seed);
        let b = hash1(ipx + 1.0, ipy + 0.0, seed);
        let c = hash1(ipx + 0.0, ipy + 1.0, seed);
        let d = hash1(ipx + 1.0, ipy + 1.0, seed);
        Num.lerp(Num.lerp(a, b, wx), Num.lerp(c, d, wx), wy)

    // オクターブを 0 から順に足す（画素ごとに呼ばれるので、リストを作らずに回す）。
    pub def fbm(px: Float64, py: Float64, octaves: Int32, seed: Int32): Float64 =
        def octave(i, sum, amp, freq) =
            if (i >= octaves) sum
            else octave(i + 1, sum + amp * valueNoise(px * freq, py * freq, seed + i * 13),
                        amp * 0.5, freq * 2.0);
        octave(0, 0.0, 0.5, 1.0)

    // 格子点を整数の period（1 以上）で折り返す value noise（GLSL prelude の sg_valueNoiseTile と同じ構造）。
    // 剰余は floor 側（負の格子も 0..period-1 へ入る）。
    pub def valueNoiseTile(px: Float64, py: Float64, periodX: Int32, periodY: Int32, seed: Int32): Float64 =
        let ipx = Float64.floor(px);
        let ipy = Float64.floor(py);
        let fx = Num.fract(px);
        let fy = Num.fract(py);
        let wx = fx * fx * (3.0 - 2.0 * fx);
        let wy = fy * fy * (3.0 - 2.0 * fy);
        let x0 = Int32.modulo(latticeCell(ipx), periodX);
        let x1 = Int32.modulo(latticeCell(ipx) + 1, periodX);
        let y0 = Int32.modulo(latticeCell(ipy), periodY);
        let y1 = Int32.modulo(latticeCell(ipy) + 1, periodY);
        let a = Noise.hash2Unit(x0, y0, seed);
        let b = Noise.hash2Unit(x1, y0, seed);
        let c = Noise.hash2Unit(x0, y1, seed);
        let d = Noise.hash2Unit(x1, y1, seed);
        Num.lerp(Num.lerp(a, b, wx), Num.lerp(c, d, wx), wy)

    // i 枚目の period は 2^i 倍（GLSL の sg_fbmTile と同じ）。
    pub def fbmTile(px: Float64, py: Float64, periodX: Int32, periodY: Int32, octaves: Int32, seed: Int32): Float64 =
        def octave(i, sum, amp, freq) =
            if (i >= octaves) sum
            else octave(i + 1, sum + amp * valueNoiseTile(px * freq, py * freq, periodX * Float64.truncateToInt32(freq),
                                                          periodY * Float64.truncateToInt32(freq), seed + i * 13),
                        amp * 0.5, freq * 2.0);
        octave(0, 0.0, 0.5, 1.0)
}
