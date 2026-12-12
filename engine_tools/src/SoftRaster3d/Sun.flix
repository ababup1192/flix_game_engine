// SoftRaster3d.Sun — CPU の描き手（SoftRaster3d）の太陽の光と影の判定。約束は Scene3d.Backend.directionalShadowOf の doc。
pub mod SoftRaster3d.Sun {

    /// 影の判定に要る値。matrix = 光の行列の 16 個（行優先）・mapSize・depthBias・pcfRadius・normalShift・strength・
    /// map = 地図（行 0 が NDC の y = −1 側）・view = 目の位置 3 つと前の向き 3 つ・distance・fadeWidth・softnessScale（Scene3d.SunShadowSetup）。
    pub enum Shadow {
        case Shadow(Vector[Float64], Int32, Float64, Int32, Float64, Float64, Vector[Float64], Vector[Float64], Float64, Float64, Float64)
    }

    /// 場面の太陽。点から太陽への向きの x・y・z・linear の color × intensity の r・g・b・影（無ければ None）。
    /// 太陽が無い場面は向きも色も 0（拡散も鏡面も 0 になる）。
    // WhyNot: Option[DirectionalLight] のまま画素ごとに読まない — レコードの欄は名前で引くので、画素の数だけ重くなる。
    pub enum Light {
        case Light(Float64, Float64, Float64, Float64, Float64, Float64, Option[Shadow])
    }

    /// 太陽の無い場面。
    pub def none(): Light = Light.Light(0.0, 0.0, 0.0, 0.0, 0.0, 0.0, None)

    /// 太陽 light（Scene3d.Backend.directionalLightOf の値）と影 shadow の太陽。light が None なら太陽なし。
    pub def of(light: Option[Scene3d.DirectionalLight], shadow: Option[Shadow]): Light = match light {
        case None    => none()
        case Some(l) =>
            let t = Scene3d.Backend.sunTermsOf(l);
            Light.Light(t#toward#x, t#toward#y, t#toward#z, t#color#x, t#color#y, t#color#z, shadow)
    }

    /// 太陽（toward = 点から太陽への向き・color = color × intensity。値はそのまま使う）。engine の開発用の口（gl-parity の式の行）。
    pub def raw(toward: Vec3.Vec3, color: Vec3.Vec3, shadow: Option[Shadow]): Light =
        Light.Light(toward#x, toward#y, toward#z, color#x, color#y, color#z, shadow)

    /// 影の判定の材料を組む（setup = Scene3d.Backend.directionalShadowOf・eye = カメラの目・map = 影の地図）。
    pub def shadowOf(setup: Scene3d.SunShadowSetup, eye: Vec3.Vec3, map: Vector[Float64]): Shadow =
        let f = setup#forward;
        Shadow.Shadow(SoftRaster3d.rowMajorOf(setup#matrix), setup#mapSize, setup#depthBias, setup#pcfRadius, setup#normalShift, setup#strength, map,
                      Vector#{ eye#x, eye#y, eye#z, f#x, f#y, f#z }, setup#distance, setup#fadeWidth, setup#softnessScale)

    /// 点から太陽への向きの x・y・z と、color × intensity の r・g・b。
    pub def terms(s: Light): (Float64, Float64, Float64, Float64, Float64, Float64) =
        let Light.Light(tx, ty, tz, cr, cg, cb, _) = s;
        (tx, ty, tz, cr, cg, cb)

    /// world の点 (px, py, pz) へ届く太陽の光に掛ける影の割合（式は LightModel3d の頭の sunLit）。(gx, gy, gz) = 点を地図の画素の幅だけずらす向きの
    /// 法線（法線マップを当てる前・裏の面は裏返した物）・(nx, ny, nz) = 光の計算に使う法線。影の地図が無い・太陽へ背を向けている・
    /// 影を薄める距離の外は 1。GL の sunLitAt（Render3dGlsl）と同じ式で、gl-parity の式の行が値をそろえて確かめる。
    // WhyNot: 太陽へ背を向けた点で地図を引かない — facing が 0 なので掛ける先が 0 で、pcf の (2r+1)² 回が無駄になる。
    pub def litAt(s: Light, px: Float64, py: Float64, pz: Float64, gx: Float64, gy: Float64, gz: Float64,
                  nx: Float64, ny: Float64, nz: Float64): Float64 = match s {
        case Light.Light(tx, ty, tz, _, _, _, Some(shadow)) =>
            if (nx * tx + ny * ty + nz * tz <= 0.0) 1.0 else shadowedLit(shadow, px, py, pz, gx, gy, gz)
        case _ => 1.0
    }

    def shadowedLit(shadow: Shadow, px: Float64, py: Float64, pz: Float64, gx: Float64, gy: Float64, gz: Float64): Float64 =
        let Shadow.Shadow(m, n, bias, pcf, shift, strength, map, view, distance, fadeWidth, softnessScale) = shadow;
        let depth = (px - Vector.get(0, view)) * Vector.get(3, view) + (py - Vector.get(1, view)) * Vector.get(4, view)
                    + (pz - Vector.get(2, view)) * Vector.get(5, view);
        let fade = Float64.max(0.0, Float64.min(1.0, (distance - depth) / fadeWidth));
        if (fade <= 0.0) 1.0
        else {
            let fraction = if (softnessScale > 0.0) pcssLitFractionAt(m, n, bias, softnessScale, map, shift, px, py, pz, gx, gy, gz)
                           else SoftRaster3d.shadowLitFractionAt(m, n, bias, pcf, map, shift, px, py, pz, gx, gy, gz);
            1.0 - strength * fade * (1.0 - fraction)
        }

    /// PCSS（距離に応じたぼけ: 16 タップ Vogel ディスクの blocker search + 可変半径 PCF。Render3d.SoftShadow.pcssSunLitAt と同じ式）。
    def pcssLitFractionAt(m: Vector[Float64], n: Int32, bias: Float64, softnessScale: Float64, map: Vector[Float64], shift: Float64,
                          px0: Float64, py0: Float64, pz0: Float64, gx: Float64, gy: Float64, gz: Float64): Float64 =
        let px = px0 + gx * shift;
        let py = py0 + gy * shift;
        let pz = pz0 + gz * shift;
        let row = k -> Vector.get(k * 4, m) * px + Vector.get(k * 4 + 1, m) * py + Vector.get(k * 4 + 2, m) * pz + Vector.get(k * 4 + 3, m);
        let w = row(3);
        let (sx, sy, sz) = if (w <= 0.0) (2.0, 2.0, 0.0) else (row(0) / w, row(1) / w, row(2) / w);
        if (sx < -1.0 or sx > 1.0 or sy < -1.0 or sy > 1.0) 1.0
        else {
            let depth = sz * 0.5 + 0.5 - bias;
            let cx = SoftRaster3d.Internal.mapTexel(n, sx);
            let cy = SoftRaster3d.Internal.mapTexel(n, sy);
            let h = Num.sin(px0 * 12.9898 + py0 * 78.233 + pz0 * 37.719) * 43758.5453;
            let angle = (h - Float64.floor(h)) * 6.2831853;
            let searchR = Float64.max(2.0, Float64.min(20.0, softnessScale * 0.08));
            let (blockerSum, blockers) = pcssBlockers(map, n, cx, cy, depth, angle, searchR, 0, 0.0, 0);
            if (blockers == 0) 1.0
            else {
                let avgBlocker = blockerSum / Int32.toFloat64(blockers);
                let penumbra = Float64.max(1.0, Float64.min(28.0, (depth - avgBlocker) * softnessScale));
                let lit = pcssCountLit(map, n, cx, cy, depth, angle, penumbra, 0, 0);
                Int32.toFloat64(lit) / 16.0
            }
        }

    def pcssSampleDepth(map: Vector[Float64], n: Int32, cx: Int32, cy: Int32, angle: Float64, radius: Float64, i: Int32): Float64 =
        let r = Num.sqrt((Int32.toFloat64(i) + 0.5) / 16.0) * radius;
        let theta = Int32.toFloat64(i) * 2.3999632 + angle;
        let ox = Float64.clampToInt32(min = -64, max = 64, nanValue = 0, Float64.floor(Num.cos(theta) * r + 0.5));
        let oy = Float64.clampToInt32(min = -64, max = 64, nanValue = 0, Float64.floor(Num.sin(theta) * r + 0.5));
        let tx = Int32.max(0, Int32.min(n - 1, cx + ox));
        let ty = Int32.max(0, Int32.min(n - 1, cy + oy));
        Vector.get(ty * n + tx, map)

    def pcssBlockers(map: Vector[Float64], n: Int32, cx: Int32, cy: Int32, depth: Float64, angle: Float64, radius: Float64,
                     i: Int32, acc: Float64, count: Int32): (Float64, Int32) =
        if (i >= 16) (acc, count)
        else {
            let d = pcssSampleDepth(map, n, cx, cy, angle, radius, i);
            if (d < depth) pcssBlockers(map, n, cx, cy, depth, angle, radius, i + 1, acc + d, count + 1)
            else pcssBlockers(map, n, cx, cy, depth, angle, radius, i + 1, acc, count)
        }

    def pcssCountLit(map: Vector[Float64], n: Int32, cx: Int32, cy: Int32, depth: Float64, angle: Float64, radius: Float64,
                     i: Int32, lit: Int32): Int32 =
        if (i >= 16) lit
        else {
            let d = pcssSampleDepth(map, n, cx, cy, angle, radius, i);
            pcssCountLit(map, n, cx, cy, depth, angle, radius, i + 1, if (depth <= d) lit + 1 else lit)
        }
}
