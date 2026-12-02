// SoftRaster3d.Internal.ScreenReflections — 映り込みを ScreenSpace にした材質が、不透明の写しの上で反射の線を辿る（CPU の描き手）。
// 式と表の値は ShaderGen.ssrSource（GLSL・WGSL）と同じ。写しの行は下が 0。
pub mod SoftRaster3d.Internal.ScreenReflections {

    /// 辿る入力。copy = 不透明の写し・view = 目の空間への行列・proj = 射影の行列（どちらも行優先 16 個。lens shift の項も入る。正射影は辿らない）。
    pub type alias Source = { copy = ShaderEval.HdrTexture, view = Vector[Float64], proj = Vector[Float64] }

    /// 世界の点 p・法線 n・roughness の画素で反射の線を辿り、(当たった所の写しの色（画面の値）の r, g, b, 確からしさ) を返す。
    /// 当たらない画素・画面の外・目の方へ戻る線・roughness が 0.3 を超える画素・正射影は確からしさ 0。1 m は場面の長さ 1。
    // WhyNot: 画素ごとの辿りを呼び手のラムダの中に置かない — 1 画素ぶんが大きく、呼び手の @DontInline の外へ畳まれると JIT が諦める。
    @DontInline
    pub def at(src: Source, p: (Float64, Float64, Float64), n: (Float64, Float64, Float64), roughness: Float64): (Float64, Float64, Float64, Float64) =
        if (Vector.get(15, src#proj) == 1.0 or roughness > ScreenEffects3d.Internal.ssrMaxRoughness()) none()
        else {
            let m = src#view;
            let row = (k: Int32, v: (Float64, Float64, Float64), w: Float64) -> {
                let (x, y, z) = v;
                Vector.get(k, m) * x + Vector.get(k + 1, m) * y + Vector.get(k + 2, m) * z + Vector.get(k + 3, m) * w
            };
            let pv = (row(0, p, 1.0), row(4, p, 1.0), row(8, p, 1.0));
            let nv = normalized((row(0, n, 0.0), row(4, n, 0.0), row(8, n, 0.0)));
            let incident = normalized(pv);
            let r = reflect(incident, nv);
            let (_, _, rz) = r;
            let away = smooth(0.0, ScreenEffects3d.Internal.ssrAwayFade(), -rz);
            if (away <= 0.0) none()
            else march(src, pv, r, away, 0, 0.0, ScreenEffects3d.Internal.ssrFirstStride())
        }

    def none(): (Float64, Float64, Float64, Float64) = (0.0, 0.0, 0.0, 0.0)

    def normalized(v: (Float64, Float64, Float64)): (Float64, Float64, Float64) =
        let (x, y, z) = v;
        let len = Float64.max(Num.sqrt(x * x + y * y + z * z), 1.0e-12);
        (x / len, y / len, z / len)

    def reflect(i: (Float64, Float64, Float64), n: (Float64, Float64, Float64)): (Float64, Float64, Float64) =
        let (ix, iy, iz) = i;
        let (nx, ny, nz) = n;
        let d = 2.0 * (nx * ix + ny * iy + nz * iz);
        (ix - d * nx, iy - d * ny, iz - d * nz)

    def smooth(lo: Float64, hi: Float64, x: Float64): Float64 =
        let t = Float64.max(0.0, Float64.min(1.0, (x - lo) / (hi - lo)));
        t * t * (3.0 - 2.0 * t)

    /// 線上の t の点の (写しの u, v, 目からの距離, その画素の写しの距離)。画面の外・目の後ろなら最後の値が -1。
    def probe(src: Source, t: Float64, pv: (Float64, Float64, Float64), r: (Float64, Float64, Float64)): (Float64, Float64, Float64, Float64) =
        let (px, py, pz) = pv;
        let (rx, ry, rz) = r;
        let (qx, qy, qz) = (px + rx * t, py + ry * t, pz + rz * t);
        let pr = src#proj;
        let clip = (k: Int32) -> Vector.get(k, pr) * qx + Vector.get(k + 1, pr) * qy + Vector.get(k + 2, pr) * qz + Vector.get(k + 3, pr);
        let cw = clip(12);
        let uv = (clip(0) / Float64.max(cw, 1.0e-4) * 0.5 + 0.5, clip(4) / Float64.max(cw, 1.0e-4) * 0.5 + 0.5);
        let (u, v) = uv;
        let seen = cw > 0.0 and u >= 0.0 and u <= 1.0 and v >= 0.0 and v <= 1.0;
        let w = ShaderEval.hdrWidthOf(src#copy);
        let h = ShaderEval.hdrHeightOf(src#copy);
        let tx = Int32.max(0, Int32.min(w - 1, Float64.tryToInt32(Float64.floor(u * Int32.toFloat64(w))) |> Option.getWithDefault(0)));
        let ty = Int32.max(0, Int32.min(h - 1, Float64.tryToInt32(Float64.floor(v * Int32.toFloat64(h))) |> Option.getWithDefault(0)));
        (u, v, Num.sqrt(qx * qx + qy * qy + qz * qz), if (seen) ShaderEval.hdrChannelOf(src#copy, (ty * w + tx) * 4 + 3) else -1.0)

    def march(src: Source, pv: (Float64, Float64, Float64), r: (Float64, Float64, Float64), away: Float64,
              k: Int32, t: Float64, step: Float64): (Float64, Float64, Float64, Float64) =
        if (k >= ScreenEffects3d.Internal.ssrSteps()) none()
        else {
            let nextT = t + step;
            let (_, _, dq, scene) = probe(src, nextT, pv, r);
            if (scene < 0.0) none()
            else if (dq > scene and scene < 60000.0 and dq - scene < ScreenEffects3d.Internal.ssrThickness() + step) {
                let hi = refine(src, pv, r, 0, t, nextT);
                let (u, v, _, _) = probe(src, hi, pv, r);
                let edge = smooth(0.0, ScreenEffects3d.Internal.ssrEdgeFade(), Float64.min(Float64.min(u, 1.0 - u), Float64.min(v, 1.0 - v)));
                let reach = 1.0 - smooth(ScreenEffects3d.Internal.ssrReachFade(), 1.0, Int32.toFloat64(k) / Int32.toFloat64(ScreenEffects3d.Internal.ssrSteps()));
                let (cr, cg, cb) = sampleColor(src#copy, u, v);
                (cr, cg, cb, edge * reach * away)
            }
            else march(src, pv, r, away, k + 1, nextT, step * ScreenEffects3d.Internal.ssrStrideGrowth())
        }

    /// 4 回の二分で、線上の lo（手前）と hi（奥へ入った点）の間の奥へ入る境を詰めて、hi を返す。
    def refine(src: Source, pv: (Float64, Float64, Float64), r: (Float64, Float64, Float64), j: Int32, lo: Float64, hi: Float64): Float64 =
        if (j >= ScreenEffects3d.Internal.ssrRefineSteps()) hi
        else {
            let mid = 0.5 * (lo + hi);
            let (_, _, dq, scene) = probe(src, mid, pv, r);
            if (scene >= 0.0 and dq > scene) refine(src, pv, r, j + 1, lo, mid) else refine(src, pv, r, j + 1, mid, hi)
        }

    /// 写しの (u, v) の色を Linear で読む（範囲の外は端の画素）。
    def sampleColor(tex: ShaderEval.HdrTexture, u: Float64, v: Float64): (Float64, Float64, Float64) =
        let w = ShaderEval.hdrWidthOf(tex);
        let h = ShaderEval.hdrHeightOf(tex);
        let x = u * Int32.toFloat64(w) - 0.5;
        let y = v * Int32.toFloat64(h) - 0.5;
        let (x0, y0) = (Float64.floor(x), Float64.floor(y));
        let (fx, fy) = (x - x0, y - y0);
        let clampTo = (i: Float64, n: Int32) -> Int32.max(0, Int32.min(n - 1, Float64.tryToInt32(i) |> Option.getWithDefault(0)));
        let at = (tx: Float64, ty: Float64, chan: Int32) -> ShaderEval.hdrChannelOf(tex, (clampTo(ty, h) * w + clampTo(tx, w)) * 4 + chan);
        let channel = (chan: Int32) -> {
            let top = at(x0, y0, chan) + (at(x0 + 1.0, y0, chan) - at(x0, y0, chan)) * fx;
            let bottom = at(x0, y0 + 1.0, chan) + (at(x0 + 1.0, y0 + 1.0, chan) - at(x0, y0 + 1.0, chan)) * fx;
            top + (bottom - top) * fy
        };
        (channel(0), channel(1), channel(2))
}
