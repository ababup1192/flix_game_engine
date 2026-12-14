/// Noise — 2D の画素の道具。コードで絵を作る時の、むらのある値（地形・霧・石肌）を返す CPU の noise。
/// Scene3d.NormalMap・SfxSynth.noise（音）とは別の物。ShaderEval と GPU のシェーダーのノイズは、格子点の乱数にこの hash2Unit と同じ値を使う。
/// 整数の hash（PCG）と float の四則・floor・sqrt だけで書くので、PC（JVM）とブラウザ（wasm）で同じ値になる。
/// WhyNot: `fract(sin(x) * 43758.5)` の hash を使わない — sin が JVM と wasm で最下位ビットずれ、GPU とも一致しない。
/// 座標は Int32 に収まる範囲（±2^31 未満）で使う。
pub mod Noise {

    /// 格子点 (x, y) と seed から決まる 32 bit の hash（PCG）。同じ入力は PC でもブラウザでも同じ値。
    pub def hash2(x: Int32, y: Int32, seed: Int32): Int32 =
        pcg(y + pcg(x + pcg(seed)))

    /// hash2 を 0 以上 1 未満の値にしたもの（下 8 bit を捨てた 24 bit を 2^24 で割る）。画素ごとのばらつきの元。
    pub def hash2Unit(x: Int32, y: Int32, seed: Int32): Float64 =
        cornerUnit(y, pcg(x + pcg(seed)))

    /// 値のノイズ（0..1）。整数の格子点に hash2Unit の値を置き、間を 3x²−2x³ のなめらかな重みでつなぐ。
    /// 格子点の上ではその点の hash2Unit そのものになる。
    pub def value(x: Float64, y: Float64, seed: Int32): Float64 =
        let fx0 = Float64.floor(x);
        let fy0 = Float64.floor(y);
        let ix = if (fx0 >= -2147483648.0 and fx0 <= 2147483647.0) Float64.truncateToInt32(fx0) else 0;
        let iy = if (fy0 >= -2147483648.0 and fy0 <= 2147483647.0) Float64.truncateToInt32(fy0) else 0;
        let tx = fade(x - fx0);
        let ty = fade(y - fy0);
        let s = pcg(seed);
        let left = pcg(ix + s);
        let right = pcg(ix + 1 + s);
        let top = mix(cornerUnit(iy, left), cornerUnit(iy, right), tx);
        let bottom = mix(cornerUnit(iy + 1, left), cornerUnit(iy + 1, right), tx);
        mix(top, bottom, ty)

    /// value を octaves 枚（1 以上）重ねた noise（0..1）。1 枚ごとに座標を 2 倍・強さを半分にし、強さの合計で割って 0..1 に収める。
    /// 枚ごとに seed を 1 ずつずらす。octaves が 1 未満なら 1 枚。
    /// 重ねるほど値は 0.5 付近に寄る。色を段に分ける時は、使う側で値を広げ直す（端の色が出にくい）。
    pub def fbm(x: Float64, y: Float64, octaves: Int32, seed: Int32): Float64 =
        fbmLoop(x, y, Int32.max(1, octaves), seed, 0, 1.0, 0.0, 0.0)

    /// fbm の 1 枚ずつの足し込み（i 枚目・scale = 2^i・sum = 重ねた値・norm = 強さの合計）。
    def fbmLoop(x: Float64, y: Float64, octaves: Int32, seed: Int32, i: Int32, scale: Float64, sum: Float64, norm: Float64): Float64 =
        if (i >= octaves) sum / norm
        else {
            let amp = 1.0 / scale;
            fbmLoop(x, y, octaves, seed, i + 1, scale * 2.0, sum + amp * value(x * scale, y * scale, seed + i), norm + amp)
        }

    /// 周期つきの value（0..1）。格子の番号を period（横・縦の格子の数・1 未満は 1）で折り返して hash に渡すので、
    /// x と x + period#x（y も同じ）が同じ値になり、敷き詰めても・横に流しても継ぎ目が出ない。負の座標も同じ周期で数える。
    /// 0 <= x < period#x の範囲では value と同じ値。x + period#x は浮動小数の丸めで最下位ビットが揃わない事がある（格子の上や 2 の冪の刻みでは揃う）。
    /// ShaderDoc の fbmTile の period と同じ意味（GPU 側は float の補間なので格子点以外の値は丸めの差が出る）。
    pub def valueTile(x: Float64, y: Float64, period: {x = Int32, y = Int32}, seed: Int32): Float64 =
        valueWrapped(x, y, Int32.max(1, period#x), Int32.max(1, period#y), seed)

    /// valueTile を octaves 枚（1 以上）重ねた周期つきの fbm（0..1）。fbm と同じく枚ごとに座標を 2 倍・強さを半分・seed を 1 ずつずらし、
    /// 枚ごとに周期も 2 倍にするので、どの枚も x と x + period#x で巡る。period が 2^(octaves−1) 倍して Int32 に収まる大きさで使う。
    /// 0 <= x < period#x の範囲では fbm と同じ値。
    pub def fbmTile(x: Float64, y: Float64, octaves: Int32, period: {x = Int32, y = Int32}, seed: Int32): Float64 =
        fbmTileLoop(x, y, Int32.max(1, octaves), Int32.max(1, period#x), Int32.max(1, period#y), seed, 0, 1.0, 1, 0.0, 0.0)

    /// fbmTile の 1 枚ずつの足し込み（cells = 2^i・px・py は 1 枚目の周期）。
    def fbmTileLoop(x: Float64, y: Float64, octaves: Int32, px: Int32, py: Int32, seed: Int32, i: Int32, scale: Float64, cells: Int32, sum: Float64, norm: Float64): Float64 =
        if (i >= octaves) sum / norm
        else {
            let amp = 1.0 / scale;
            fbmTileLoop(x, y, octaves, px, py, seed, i + 1, scale * 2.0, cells * 2,
                        sum + amp * valueWrapped(x * scale, y * scale, px * cells, py * cells, seed + i), norm + amp)
        }

    /// 周期（px・py は 1 以上）で格子の番号を折り返す value。
    def valueWrapped(x: Float64, y: Float64, px: Int32, py: Int32, seed: Int32): Float64 =
        let fx0 = Float64.floor(x);
        let fy0 = Float64.floor(y);
        let ix = Int32.modulo(toCell(fx0), px);
        let iy = Int32.modulo(toCell(fy0), py);
        let ix1 = Int32.modulo(ix + 1, px);
        let iy1 = Int32.modulo(iy + 1, py);
        let tx = fade(x - fx0);
        let ty = fade(y - fy0);
        let s = pcg(seed);
        let left = pcg(ix + s);
        let right = pcg(ix1 + s);
        let top = mix(cornerUnit(iy, left), cornerUnit(iy, right), tx);
        let bottom = mix(cornerUnit(iy1, left), cornerUnit(iy1, right), tx);
        mix(top, bottom, ty)

    /// セル状のノイズ（0..1）。各セルに 1 つ置いた点のうち、一番近い点までの距離（1 を超えたら 1）。点の上で 0・セルの境で大きい。
    pub def worley(x: Float64, y: Float64, seed: Int32): Float64 =
        Float64.min(1.0, PortableMath.sqrt(worleyLoop(x, y, toCell(x), toCell(y), pcg(seed), pcg(Int32.bitwiseXor(seed, 0x5bd1e995)), 0, 4.0)))

    /// worley の隣 9 セルの走査（i = 0〜8 が左上から右下。best = ここまでの距離の 2 乗の最小・sx と sy = 点の x と y の hash の seed の段 pcg(seed) と pcg(seed ^ 0x5bd1e995)）。
    /// セルの点は hash2Unit(gx, gy, seed) と hash2Unit(gx, gy, seed ^ 0x5bd1e995) で、2 つの hash が同じ 1 段目をセルごとに引き直さない。
    def worleyLoop(x: Float64, y: Float64, cx: Int32, cy: Int32, sx: Int32, sy: Int32, i: Int32, best: Float64): Float64 =
        if (i >= 9) best
        else {
            let gx = cx + Int32.remainder(i, 3) - 1;
            let gy = cy + i / 3 - 1;
            let dx = Int32.toFloat64(gx) + cornerUnit(gy, pcg(gx + sx)) - x;
            let dy = Int32.toFloat64(gy) + cornerUnit(gy, pcg(gx + sy)) - y;
            worleyLoop(x, y, cx, cy, sx, sy, i + 1, Float64.min(best, dx * dx + dy * dy))
        }

    /// buildField で作る場の種類。それぞれ、同じ名前の 1 点版（value・fbm・worley・valueTile・fbmTile）と同じ値を返す。
    pub enum FieldKind {
        /// value。
        case Value
        /// fbm（重ねる枚数。1 未満は 1 枚）。
        case Fbm(Int32)
        /// worley。
        case Worley
        /// valueTile（格子の数 = 周期。1 未満は 1）。
        case ValueTile({x = Int32, y = Int32})
        /// fbmTile（重ねる枚数・最初の枚の周期。枚数 1 未満は 1・周期 1 未満は 1）。
        case FbmTile(Int32, {x = Int32, y = Int32})
    }

    /// 座標 (xs[i], ys[j]) の値を、種類に対応する 1 点版（Noise.value・fbm・worley・valueTile・fbmTile）に同じ座標と seed を渡した値と 1 ビットも違わずに並べた配列（行優先・添字 j * width + i）。
    /// width = xs の長さ・height = ys の長さ。どちらかが 0 なら空の配列。width * height が Int32 にあふれたら bug!（呼ぶ側の前提違反）。
    /// xs・ys は呼ぶ側が自分の式で 1 回作る（昇順でなくてよい。同じ格子の中に並ぶほど hash を引き直さずに済み速い）。
    /// 画素ごとに value / fbm を呼ぶと画素ごとに格子の角の hash を引き直す。画面いっぱいの場はこの口で 1 回作って Array.get で引く。
    /// WhyNot: 表の大きさを格子の数で取らない — cell が細かい時や fbm の上の枚で格子の数が画素より増え、メモリが先に尽きる。列の数（width）までに収める。
    pub def buildField[r: Region](rc: Region[r], kind: FieldKind, xs: Array[Float64, r], ys: Array[Float64, r], seed: Int32): Array[Float64, r] \ Read[r] + Write[r] =
        let w = Array.length(xs);
        let h = Array.length(ys);
        if (Int32.toInt64(w) * Int32.toInt64(h) > 2147483647i64) bug!("Noise.buildField: width * height が Int32 を超えた")
        else {
            let out = Array.repeat(rc, w * h, 0.0);
            if (w > 0 and h > 0) {
                match kind {
                    case FieldKind.Value => planeInto(rc, out, xs, ys, w, h, seed, 1.0, false, false, 1, 1)
                    case FieldKind.Fbm(octaves) => fbmInto(rc, out, xs, ys, w, h, seed, Int32.max(1, octaves), false, 1, 1)
                    case FieldKind.Worley => worleyInto(rc, out, xs, ys, w, h, seed)
                    case FieldKind.ValueTile(period) => planeInto(rc, out, xs, ys, w, h, seed, 1.0, false, true, Int32.max(1, period#x), Int32.max(1, period#y))
                    case FieldKind.FbmTile(octaves, period) => fbmInto(rc, out, xs, ys, w, h, seed, Int32.max(1, octaves), true, Int32.max(1, period#x), Int32.max(1, period#y))
                }
            } else ();
            out
        }

    /// fbm の場。枚ごとに座標を scale 倍・強さを 1 / scale・seed を 1 ずつずらして足し込み（1 点版の fbmLoop と足す順が同じ）、最後に強さの合計で割る。
    /// wrap の時は枚ごとに周期も 2 倍にする（1 点版の fbmTile の px * cells と同じ。Int32 のあふれ方も同じ）。
    def fbmInto[r: Region](rc: Region[r], out: Array[Float64, r], xs: Array[Float64, r], ys: Array[Float64, r], w: Int32, h: Int32, seed: Int32, octaves: Int32,
                        wrap: Bool, px: Int32, py: Int32): Unit \ Read[r] + Write[r] =
        let sx = Array.repeat(rc, w, 0.0);
        let sy = Array.repeat(rc, h, 0.0);
        let norm = octavesLoop(rc, out, xs, ys, sx, sy, w, h, seed, octaves, wrap, px, py, 0, 1.0, 1, 0.0);
        divideAll(out, norm, 0, w * h)

    def octavesLoop[r: Region](rc: Region[r], out: Array[Float64, r], xs: Array[Float64, r], ys: Array[Float64, r], sx: Array[Float64, r], sy: Array[Float64, r],
                            w: Int32, h: Int32, seed: Int32, octaves: Int32, wrap: Bool, px: Int32, py: Int32, i: Int32, scale: Float64, cells: Int32, norm: Float64): Float64 \ Read[r] + Write[r] =
        if (i >= octaves) norm
        else {
            let amp = 1.0 / scale;
            scaleInto(xs, sx, scale, 0);
            scaleInto(ys, sy, scale, 0);
            planeInto(rc, out, sx, sy, w, h, seed + i, amp, true, wrap, px * cells, py * cells);
            octavesLoop(rc, out, xs, ys, sx, sy, w, h, seed, octaves, wrap, px, py, i + 1, scale * 2.0, cells * 2, norm + amp)
        }

    def scaleInto[r: Region](src: Array[Float64, r], dst: Array[Float64, r], scale: Float64, i: Int32): Unit \ Read[r] + Write[r] =
        if (i >= Array.length(src)) ()
        else {
            Array.put(Array.get(i, src) * scale, i, dst);
            scaleInto(src, dst, scale, i + 1)
        }

    def divideAll[r: Region](out: Array[Float64, r], norm: Float64, i: Int32, n: Int32): Unit \ Read[r] + Write[r] =
        if (i >= n) ()
        else {
            Array.put(Array.get(i, out) / norm, i, out);
            divideAll(out, norm, i + 1, n)
        }

    /// value 1 枚ぶんの場を out へ書く（accumulate なら out[k] + amp * v を足す・でなければ v を置く）。
    /// 1 点版の value を、x だけ・y だけで決まる部分（floor・fade・pcg(ix + s)）を列・行ごとに 1 回、角の値を hash に渡す番号が同じ間は使い回して並べ替えた物（式と演算の順は同じ）。
    /// wrap なら格子の番号を周期（px・py は 1 以上）で折り返す（1 点版の valueWrapped）。
    def planeInto[r: Region](rc: Region[r], out: Array[Float64, r], sx: Array[Float64, r], sy: Array[Float64, r], w: Int32, h: Int32, seed: Int32, amp: Float64, accumulate: Bool,
                          wrap: Bool, px: Int32, py: Int32): Unit \ Read[r] + Write[r] =
        let s = pcg(seed);
        let colLeft = Array.repeat(rc, w, 0);
        let colRight = Array.repeat(rc, w, 0);
        let colT = Array.repeat(rc, w, 0.0);
        columnsLoop(sx, colLeft, colRight, colT, s, wrap, px, w, 0);
        let topL = Array.repeat(rc, w, 0.0);
        let topR = Array.repeat(rc, w, 0.0);
        let botL = Array.repeat(rc, w, 0.0);
        let botR = Array.repeat(rc, w, 0.0);
        rowsLoop(out, sy, colLeft, colRight, colT, topL, topR, botL, botR, w, h, amp, accumulate, wrap, py, 0, 0, 0, false)

    /// 列 i の hash の元（pcg(ix + s)・pcg(ix + 1 + s)）と、横の重み tx。
    def columnsLoop[r: Region](sx: Array[Float64, r], colLeft: Array[Int32, r], colRight: Array[Int32, r], colT: Array[Float64, r], s: Int32, wrap: Bool, px: Int32, w: Int32, i: Int32): Unit \ Read[r] + Write[r] =
        if (i >= w) ()
        else {
            let x = Array.get(i, sx);
            let fx0 = Float64.floor(x);
            let ix = if (wrap) Int32.modulo(toCell(fx0), px) else toCell(fx0);
            let ix1 = if (wrap) Int32.modulo(ix + 1, px) else ix + 1;
            Array.put(pcg(ix + s), i, colLeft);
            Array.put(pcg(ix1 + s), i, colRight);
            Array.put(fade(x - fx0), i, colT);
            columnsLoop(sx, colLeft, colRight, colT, s, wrap, px, w, i + 1)
        }

    /// 行 j。上の角の番号 iy が前の行と同じなら角をそのまま使い、前の行の下の番号（iy1。折り返す時は iy + 1 とは限らない）と同じなら下の角を上へ移して新しい下の角だけ作る（配列を入れ替えて渡す）。
    def rowsLoop[r: Region](out: Array[Float64, r], sy: Array[Float64, r], colLeft: Array[Int32, r], colRight: Array[Int32, r], colT: Array[Float64, r],
                         topL: Array[Float64, r], topR: Array[Float64, r], botL: Array[Float64, r], botR: Array[Float64, r],
                         w: Int32, h: Int32, amp: Float64, accumulate: Bool, wrap: Bool, py: Int32, j: Int32, prevIy: Int32, prevIy1: Int32, started: Bool): Unit \ Read[r] + Write[r] =
        if (j >= h) ()
        else {
            let y = Array.get(j, sy);
            let fy0 = Float64.floor(y);
            let iy = if (wrap) Int32.modulo(toCell(fy0), py) else toCell(fy0);
            let iy1 = if (wrap) Int32.modulo(iy + 1, py) else iy + 1;
            let ty = fade(y - fy0);
            if (started and iy == prevIy) {
                rowPixels(out, colT, topL, topR, botL, botR, w, ty, amp, accumulate, j * w, 0);
                rowsLoop(out, sy, colLeft, colRight, colT, topL, topR, botL, botR, w, h, amp, accumulate, wrap, py, j + 1, iy, iy1, true)
            } else if (started and iy == prevIy1) {
                cornersInto(topL, topR, colLeft, colRight, iy1, w, 0);
                rowPixels(out, colT, botL, botR, topL, topR, w, ty, amp, accumulate, j * w, 0);
                rowsLoop(out, sy, colLeft, colRight, colT, botL, botR, topL, topR, w, h, amp, accumulate, wrap, py, j + 1, iy, iy1, true)
            } else {
                cornersInto(topL, topR, colLeft, colRight, iy, w, 0);
                cornersInto(botL, botR, colLeft, colRight, iy1, w, 0);
                rowPixels(out, colT, topL, topR, botL, botR, w, ty, amp, accumulate, j * w, 0);
                rowsLoop(out, sy, colLeft, colRight, colT, topL, topR, botL, botR, w, h, amp, accumulate, wrap, py, j + 1, iy, iy1, true)
            }
        }

    /// 行番号 row の左右の角の値（toUnit(pcg(row + 列の hash の元))）。隣の列と hash の元が同じなら、前の列の角を写して pcg を引かない。
    def cornersInto[r: Region](dstL: Array[Float64, r], dstR: Array[Float64, r], colLeft: Array[Int32, r], colRight: Array[Int32, r], row: Int32, w: Int32, i: Int32): Unit \ Read[r] + Write[r] =
        if (i >= w) ()
        else {
            let left = Array.get(i, colLeft);
            let right = Array.get(i, colRight);
            let l = if (i > 0 and left == Array.get(i - 1, colLeft)) Array.get(i - 1, dstL)
                    else if (i > 0 and left == Array.get(i - 1, colRight)) Array.get(i - 1, dstR)
                    else cornerUnit(row, left);
            let rt = if (i > 0 and right == Array.get(i - 1, colRight)) Array.get(i - 1, dstR) else cornerUnit(row, right);
            Array.put(l, i, dstL);
            Array.put(rt, i, dstR);
            cornersInto(dstL, dstR, colLeft, colRight, row, w, i + 1)
        }

    /// 1 行ぶんの画素（上の角 tl・tr と下の角 bl・br を tx で混ぜ、ty で混ぜる）。
    def rowPixels[r: Region](out: Array[Float64, r], colT: Array[Float64, r], tl: Array[Float64, r], tr: Array[Float64, r], bl: Array[Float64, r], br: Array[Float64, r],
                          w: Int32, ty: Float64, amp: Float64, accumulate: Bool, base: Int32, i: Int32): Unit \ Read[r] + Write[r] =
        if (i >= w) ()
        else {
            let tx = Array.get(i, colT);
            let top = mix(Array.get(i, tl), Array.get(i, tr), tx);
            let bottom = mix(Array.get(i, bl), Array.get(i, br), tx);
            let v = mix(top, bottom, ty);
            if (accumulate) Array.put(Array.get(base + i, out) + amp * v, base + i, out)
            else Array.put(v, base + i, out);
            rowPixels(out, colT, tl, tr, bl, br, w, ty, amp, accumulate, base, i + 1)
        }

    /// worley の場。1 点版の worleyLoop を、セルの点（格子の番号と seed だけで決まる）を列ごとに 3 × 3 セルぶん、3 行の帯で持って使い回す形に並べた物（9 近傍の順・式は同じ）。
    /// 表の大きさは width の定数倍で、格子の数に依らない。
    def worleyInto[r: Region](rc: Region[r], out: Array[Float64, r], xs: Array[Float64, r], ys: Array[Float64, r], w: Int32, h: Int32, seed: Int32): Unit \ Read[r] + Write[r] =
        let cells = Array.repeat(rc, w, 0);
        cellsLoop(xs, cells, w, 0);
        let aX = Array.repeat(rc, 3 * w, 0.0);
        let aY = Array.repeat(rc, 3 * w, 0.0);
        let bX = Array.repeat(rc, 3 * w, 0.0);
        let bY = Array.repeat(rc, 3 * w, 0.0);
        let cX = Array.repeat(rc, 3 * w, 0.0);
        let cY = Array.repeat(rc, 3 * w, 0.0);
        worleyRows(out, xs, ys, cells, aX, aY, bX, bY, cX, cY, w, h, seed, 0, 0, false)

    /// 列 i の中心のセルの番号（toCell(x)）。
    def cellsLoop[r: Region](xs: Array[Float64, r], cells: Array[Int32, r], w: Int32, i: Int32): Unit \ Read[r] + Write[r] =
        if (i >= w) ()
        else {
            Array.put(toCell(Array.get(i, xs)), i, cells);
            cellsLoop(xs, cells, w, i + 1)
        }

    /// 行 j。中心のセル行 cy が前の行と同じなら帯をそのまま使い、1 進んだら 3 行を 1 つずらして新しい 1 行だけ作る（配列を入れ替えて渡す）。
    def worleyRows[r: Region](out: Array[Float64, r], xs: Array[Float64, r], ys: Array[Float64, r], cells: Array[Int32, r],
                           aX: Array[Float64, r], aY: Array[Float64, r], bX: Array[Float64, r], bY: Array[Float64, r], cX: Array[Float64, r], cY: Array[Float64, r],
                           w: Int32, h: Int32, seed: Int32, j: Int32, prevCy: Int32, started: Bool): Unit \ Read[r] + Write[r] =
        if (j >= h) ()
        else {
            let y = Array.get(j, ys);
            let cy = toCell(y);
            if (started and cy == prevCy) {
                worleyPixels(out, xs, y, aX, aY, bX, bY, cX, cY, j * w, w, 0);
                worleyRows(out, xs, ys, cells, aX, aY, bX, bY, cX, cY, w, h, seed, j + 1, cy, true)
            } else if (started and cy == prevCy + 1) {
                pointsInto(aX, aY, cells, cy + 1, seed, w, 0);
                worleyPixels(out, xs, y, bX, bY, cX, cY, aX, aY, j * w, w, 0);
                worleyRows(out, xs, ys, cells, bX, bY, cX, cY, aX, aY, w, h, seed, j + 1, cy, true)
            } else {
                pointsInto(aX, aY, cells, cy - 1, seed, w, 0);
                pointsInto(bX, bY, cells, cy, seed, w, 0);
                pointsInto(cX, cY, cells, cy + 1, seed, w, 0);
                worleyPixels(out, xs, y, aX, aY, bX, bY, cX, cY, j * w, w, 0);
                worleyRows(out, xs, ys, cells, aX, aY, bX, bY, cX, cY, w, h, seed, j + 1, cy, true)
            }
        }

    /// セル行 gy の点（x・y を、格子の番号に足した値）を列ごとに 3 セル（cx − 1・cx・cx + 1）ぶん置く（添字 i * 3 + c）。
    /// 隣の列と中心のセルが同じなら 3 セルを写し、1 進んだなら 2 セルを写して右の 1 セルだけ作る。
    def pointsInto[r: Region](dstX: Array[Float64, r], dstY: Array[Float64, r], cells: Array[Int32, r], gy: Int32, seed: Int32, w: Int32, i: Int32): Unit \ Read[r] + Write[r] =
        if (i >= w) ()
        else {
            let cx = Array.get(i, cells);
            let prevSame = i > 0 and cx == Array.get(i - 1, cells);
            let prevNext = i > 0 and cx == Array.get(i - 1, cells) + 1;
            let b = i * 3;
            if (prevSame) {
                copyCell(dstX, dstY, b - 3, b);
                copyCell(dstX, dstY, b - 2, b + 1);
                copyCell(dstX, dstY, b - 1, b + 2)
            } else if (prevNext) {
                copyCell(dstX, dstY, b - 2, b);
                copyCell(dstX, dstY, b - 1, b + 1);
                cellPoint(dstX, dstY, cx + 1, gy, seed, b + 2)
            } else {
                cellPoint(dstX, dstY, cx - 1, gy, seed, b);
                cellPoint(dstX, dstY, cx, gy, seed, b + 1);
                cellPoint(dstX, dstY, cx + 1, gy, seed, b + 2)
            };
            pointsInto(dstX, dstY, cells, gy, seed, w, i + 1)
        }

    def copyCell[r: Region](dstX: Array[Float64, r], dstY: Array[Float64, r], src: Int32, dst: Int32): Unit \ Read[r] + Write[r] =
        Array.put(Array.get(src, dstX), dst, dstX);
        Array.put(Array.get(src, dstY), dst, dstY)

    /// セル (gx, gy) の点。1 点版の worleyLoop の dx・dy の「toFloat64(gx) + hash2Unit(...)」までと同じ式。
    def cellPoint[r: Region](dstX: Array[Float64, r], dstY: Array[Float64, r], gx: Int32, gy: Int32, seed: Int32, at: Int32): Unit \ Write[r] =
        Array.put(Int32.toFloat64(gx) + hash2Unit(gx, gy, seed), at, dstX);
        Array.put(Int32.toFloat64(gy) + hash2Unit(gx, gy, Int32.bitwiseXor(seed, 0x5bd1e995)), at, dstY)

    /// 1 行ぶんの画素。帯の 3 行（上・中・下）を 1 点版の順（i = 0〜8）で走査して一番近い点までの距離（1 を超えたら 1）を置く。
    def worleyPixels[r: Region](out: Array[Float64, r], xs: Array[Float64, r], y: Float64,
                             aX: Array[Float64, r], aY: Array[Float64, r], bX: Array[Float64, r], bY: Array[Float64, r], cX: Array[Float64, r], cY: Array[Float64, r],
                             base: Int32, w: Int32, i: Int32): Unit \ Read[r] + Write[r] =
        if (i >= w) ()
        else {
            let x = Array.get(i, xs);
            let b = i * 3;
            let best = nearestInRow(cX, cY, b, x, y, nearestInRow(bX, bY, b, x, y, nearestInRow(aX, aY, b, x, y, 4.0)));
            Array.put(Float64.min(1.0, PortableMath.sqrt(best)), base + i, out);
            worleyPixels(out, xs, y, aX, aY, bX, bY, cX, cY, base, w, i + 1)
        }

    /// 点 b・b + 1・b + 2（左・中・右のセル）への距離の 2 乗の最小（best は前の行までの最小）。
    def nearestInRow[r: Region](px: Array[Float64, r], py: Array[Float64, r], b: Int32, x: Float64, y: Float64, best: Float64): Float64 \ Read[r] =
        let dx0 = Array.get(b, px) - x;
        let dy0 = Array.get(b, py) - y;
        let dx1 = Array.get(b + 1, px) - x;
        let dy1 = Array.get(b + 1, py) - y;
        let dx2 = Array.get(b + 2, px) - x;
        let dy2 = Array.get(b + 2, py) - y;
        Float64.min(Float64.min(Float64.min(best, dx0 * dx0 + dy0 * dy0), dx1 * dx1 + dy1 * dy1), dx2 * dx2 + dy2 * dy2)

    /// 格子の番号（floor した値。Int32 に収まらない座標は 0）。
    /// WhyNot: tryToInt32 の Option を使わない — 画素ごとに通り、ブラウザ版（wasm）では Option の割り当てが時間に出る。NaN は比較が偽で 0。
    def toCell(v: Float64): Int32 = Num.floorInt(v)

    /// PCG の出力段（O'Neill の pcg_hash）。Int32 の掛け算はあふれて丸まるので、JVM と wasm で同じビットになる。
    /// WhyNot: Int32.logicalRightShift を使わない — 名前つきの引数の record を作って分岐を通る def で、画素ごとに何度も呼ぶ pcg ではブラウザ版（wasm）の時間の 4 割が
    /// そこに出た。算術シフトに下位ビットの mask を掛けても同じビットになる。
    def pcg(v: Int32): Int32 =
        let state = v * 747796405 + -1403630843;
        let shift = Int32.bitwiseAnd(Int32.rightShift(state, 28), 15) + 4;
        let moved = Int32.bitwiseAnd(Int32.rightShift(state, shift), Int32.leftShift(1, 32 - shift) - 1);
        let word = Int32.bitwiseXor(moved, state) * 277803737;
        Int32.bitwiseXor(Int32.bitwiseAnd(Int32.rightShift(word, 22), 1023), word)

    /// pcg(a + b) を 0 以上 1 未満の値にしたもの（下 8 bit を捨てた 24 bit を 2^24 で割る）。pcg と同じ式を 1 つの def に書き下してある。
    /// WhyNot: toUnit(pcg(a + b)) と 3 つの def に分けない — Flix の def は呼ぶたびに戻り値の入れ物を作り、value 1 回で 4 つの角にこれを通るので、
    /// ブラウザ版（wasm）の起動の塗りで定数の差が時間に出た。
    def cornerUnit(a: Int32, b: Int32): Float64 =
        let state = (a + b) * 747796405 + -1403630843;
        let shift = Int32.bitwiseAnd(Int32.rightShift(state, 28), 15) + 4;
        let moved = Int32.bitwiseAnd(Int32.rightShift(state, shift), Int32.leftShift(1, 32 - shift) - 1);
        let word = Int32.bitwiseXor(moved, state) * 277803737;
        let h = Int32.bitwiseXor(Int32.bitwiseAnd(Int32.rightShift(word, 22), 1023), word);
        Int32.toFloat64(Int32.bitwiseAnd(Int32.rightShift(h, 8), 16777215)) / 16777216.0

    def fade(t: Float64): Float64 = t * t * (3.0 - 2.0 * t)

    def mix(a: Float64, b: Float64, t: Float64): Float64 = a + (b - a) * t
}
