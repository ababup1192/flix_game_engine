// SoftRaster3d.Internal.ScreenReflections — 映り込みを ScreenSpace にした材質が、不透明の写しの上で反射の線を辿る（CPU の描き手）。
// 式と表の値は ShaderGen.ssrSource（GLSL・WGSL）と同じ。写しの行は下が 0。
pub mod SoftRaster3d.Internal.ScreenReflections {

    /// 辿る入力。copy = 不透明の写し・view = 目の空間への行列・proj = 射影の行列（どちらも行優先 16 個。lens shift の項も入る。正射影は辿らない）・steps = 辿る歩数・
    /// mips = 写しの色のmipの段 1 から先（SoftRaster3d.OpaqueCopy.mipsOf。空なら粗い面もぼかさない）。
    pub type alias Source = { copy = ShaderEval.HdrTexture, view = Vector[Float64], proj = Vector[Float64], steps = Int32, mips = Vector[ShaderEval.HdrTexture] }

    /// 世界の点 p・法線 n・roughness の画素で反射の線を辿り、(当たった所の写しの色（画面の値）の r, g, b, 確からしさ) を返す。
    /// 当たらない画素・画面の外・目の方へ戻る線・roughness が 0.3 を超える画素・正射影は確からしさ 0。
    // WhyNot: 画素ごとの辿りを呼び手のラムダの中に置かない — 1 画素ぶんが大きく、呼び手の @DontInline の外へ畳まれると JIT が諦める。
    @DontInline
    pub def at(src: Source, p: (Float64, Float64, Float64), n: (Float64, Float64, Float64), roughness: Float64): (Float64, Float64, Float64, Float64) =
        if (Vector.get(15, src#proj) == 1.0 or roughness > ScreenEffects3d.ReflectionTrace.ssrMaxRoughness()) none()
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
            let gloss = 1.0 - smooth(ScreenEffects3d.ReflectionTrace.ssrFadeRoughness(), ScreenEffects3d.ReflectionTrace.ssrMaxRoughness(), roughness);
            let away = smooth(0.0, ScreenEffects3d.ReflectionTrace.ssrAwayFade(), -rz) * gloss;
            if (away <= 0.0) none()
            else trace(src, pv, r, roughness, away)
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

    /// 線 1 本。origin・delta = 始点と向きの (clip.x, clip.y, clip.w)・reach = 線の長さ・start = 線の始まり（画面の上の割合）。
    type alias Ray = { pv = (Float64, Float64, Float64), r = (Float64, Float64, Float64), origin = (Float64, Float64, Float64), delta = (Float64, Float64, Float64),
                       reach = Float64, start = Float64 }

    def alongOf(p: (Float64, Float64, Float64), d: (Float64, Float64, Float64), t: Float64): (Float64, Float64, Float64) =
        let (px, py, pz) = p;
        let (dx, dy, dz) = d;
        (px + dx * t, py + dy * t, pz + dz * t)

    def lengthOf(v: (Float64, Float64, Float64)): Float64 =
        let (x, y, z) = v;
        Num.sqrt(x * x + y * y + z * z)

    /// 線が clip の 1 辺（o + d t = w + dw t）に着く長さ。着かなければとても大きい値。
    def edgeAt(o: Float64, d: Float64, w: Float64, dw: Float64): Float64 = if (d > dw) (w - o) / (d - dw) else 1.0e30

    /// 画面の上の割合 s の点の、線の上の長さ（1/w の補間）。
    def lengthAt(ray: Ray, s: Float64): Float64 =
        let (_, _, w0) = ray#origin;
        let (_, _, dw) = ray#delta;
        let w1 = w0 + dw * ray#reach;
        ray#reach * s * w0 / (w1 + (w0 - w1) * s)

    def trace(src: Source, pv: (Float64, Float64, Float64), r: (Float64, Float64, Float64), roughness: Float64, away: Float64): (Float64, Float64, Float64, Float64) =
        let pr = src#proj;
        let clip = (v: (Float64, Float64, Float64), w: Float64) -> {
            let (x, y, z) = v;
            let at = (k: Int32) -> Vector.get(k, pr) * x + Vector.get(k + 1, pr) * y + Vector.get(k + 2, pr) * z + Vector.get(k + 3, pr) * w;
            (at(0), at(4), at(12))
        };
        let origin = clip(pv, 1.0);
        let delta = clip(r, 0.0);
        let (ox, oy, w0) = origin;
        let (dx, dy, dw) = delta;
        let endX = Float64.min(edgeAt(ox, dx, w0, dw), edgeAt(-ox, -dx, w0, dw));
        let endY = Float64.min(edgeAt(oy, dy, w0, dw), edgeAt(-oy, -dy, w0, dw));
        let reach = Float64.min(w0 * ScreenEffects3d.ReflectionTrace.ssrMaxReach(), Float64.min(endX, endY));
        if (reach <= 0.0) none()
        else {
            let (ex, ey, w1) = alongOf(origin, delta, reach);
            let spanX = (ex / w1 - ox / w0) * 0.5 * Int32.toFloat64(ShaderEval.hdrWidthOf(src#copy));
            let spanY = (ey / w1 - oy / w0) * 0.5 * Int32.toFloat64(ShaderEval.hdrHeightOf(src#copy));
            let span = Num.sqrt(spanX * spanX + spanY * spanY);
            if (span <= ScreenEffects3d.ReflectionTrace.ssrStartPixels()) none()
            else {
                let ray = { pv = pv, r = r, origin = origin, delta = delta, reach = reach, start = ScreenEffects3d.ReflectionTrace.ssrStartPixels() / span };
                march(src, ray, roughness, away, 1, ray#start, lengthOf(pv))
            }
        }

    /// 線上の t の点の (写しの u, v, 目からの距離, その画素の写しの距離)。
    def probe(src: Source, t: Float64, ray: Ray): (Float64, Float64, Float64, Float64) =
        let (cx, cy, cw) = alongOf(ray#origin, ray#delta, t);
        let unit = (x: Float64) -> Float64.max(0.0, Float64.min(1.0, x));
        let (u, v) = (unit(cx / cw * 0.5 + 0.5), unit(cy / cw * 0.5 + 0.5));
        let w = ShaderEval.hdrWidthOf(src#copy);
        let h = ShaderEval.hdrHeightOf(src#copy);
        let tx = Int32.min(w - 1, Float64.tryToInt32(Float64.floor(u * Int32.toFloat64(w))) |> Option.getWithDefault(0));
        let ty = Int32.min(h - 1, Float64.tryToInt32(Float64.floor(v * Int32.toFloat64(h))) |> Option.getWithDefault(0));
        (u, v, lengthOf(alongOf(ray#pv, ray#r, t)), ShaderEval.hdrChannelOf(src#copy, (ty * w + tx) * 4 + 3))

    def march(src: Source, ray: Ray, roughness: Float64, away: Float64, k: Int32, prevS: Float64, prevDepth: Float64): (Float64, Float64, Float64, Float64) =
        if (k > src#steps) none()
        else {
            let s = ray#start + (1.0 - ray#start) * Int32.toFloat64(k) / Int32.toFloat64(src#steps);
            let first = probe(src, lengthAt(ray, s), ray);
            let (_, _, depth, scene) = first;
            let thickness = scene * ScreenEffects3d.ReflectionTrace.ssrThicknessRatio();
            if (Float64.max(prevDepth, depth) > scene and Float64.min(prevDepth, depth) < scene + thickness and scene < 60000.0) {
                let ((u, v, rayDepth, hitDepth), loDepth, hitS) = refine(src, ray, 0, prevS, s, prevDepth, first);
                let tolerance = thickness + Float64.abs(rayDepth - loDepth);
                let gap = rayDepth - hitDepth;
                let depthWeight = 1.0 - smooth(tolerance * 0.5, tolerance, gap);
                let edge = smooth(0.0, ScreenEffects3d.ReflectionTrace.ssrEdgeFade(), Float64.min(Float64.min(u, 1.0 - u), Float64.min(v, 1.0 - v)));
                let confidence = edge * away * depthWeight;
                if (gap < 0.0 or confidence < 0.0005) none() else {
                    let (cr, cg, cb, cover) = blurColor(src, levelOf(src, ray, roughness, hitS), u, v, sampleColor(src#copy, u, v, hitDepth));
                    (cr, cg, cb, confidence * cover)
                }
            }
            else march(src, ray, roughness, away, k + 1, s, depth)
        }

    /// 4 回の二分で、画面の上の割合 lo（手前）と hi の間の奥へ入る境を詰めて、最後に奥へ入っていた点の probe（無ければ hit のまま）と、手前の端の目からの距離と、その点の割合を返す。
    def refine(src: Source, ray: Ray, j: Int32, lo: Float64, hi: Float64, loDepth: Float64, hit: (Float64, Float64, Float64, Float64)): ((Float64, Float64, Float64, Float64), Float64, Float64) =
        if (j >= ScreenEffects3d.ReflectionTrace.ssrRefineSteps()) (hit, loDepth, hi)
        else {
            let mid = 0.5 * (lo + hi);
            let m = probe(src, lengthAt(ray, mid), ray);
            let (_, _, depth, scene) = m;
            if (depth > scene) refine(src, ray, j + 1, lo, mid, loDepth, m) else refine(src, ray, j + 1, mid, hi, depth, hit)
        }

    /// 画面の上の割合 s で当たった時に読むmipの段（小数）。にじみの半径（画素）= 面から交点までの長さ × 粗さの 2 乗 × 倍率 を交点の奥行きで画面へ写した物。
    def levelOf(src: Source, ray: Ray, roughness: Float64, s: Float64): Float64 =
        let t = lengthAt(ray, s);
        let (_, _, w0) = ray#origin;
        let (_, _, dw) = ray#delta;
        let radius = t * roughness * roughness * ScreenEffects3d.ReflectionTrace.ssrSpreadScale() * 0.5 * Int32.toFloat64(ShaderEval.hdrHeightOf(src#copy)) * Vector.get(5, src#proj) / (w0 + dw * t);
        Float64.min(Int32.toFloat64(Vector.length(src#mips)), Num.log(Float64.max(radius, 1.0)) / Num.log(2.0))

    /// 段 0 の色 sharp とmipの段 level の色を混ぜた色と、にじみの中の物のある割合（段の間もなめらかにつなぐ。段 0 と 1 の間は sharp と段 1）。
    def blurColor(src: Source, level: Float64, u: Float64, v: Float64, sharp: (Float64, Float64, Float64)): (Float64, Float64, Float64, Float64) =
        let (sr, sg, sb) = sharp;
        if (level <= 0.0) (sr, sg, sb, 1.0)
        else {
            let count = Vector.length(src#mips);
            let l = Float64.max(level, 1.0);
            let lower = Float64.tryToInt32(Float64.floor(l)) |> Option.getWithDefault(1);
            let near = linearAt(Vector.get(lower - 1, src#mips), u, v);
            let far = linearAt(Vector.get(Int32.min(count, lower + 1) - 1, src#mips), u, v);
            let (wr, wg, wb, wa) = mixed(near, far, l - Float64.floor(l));
            let gain = 1.0 / Float64.max(-wa, 0.0001);
            mixed((sr, sg, sb, 1.0), (wr * gain, wg * gain, wb * gain, -wa), Float64.min(level, 1.0))
        }

    def mixed(a: (Float64, Float64, Float64, Float64), b: (Float64, Float64, Float64, Float64), k: Float64): (Float64, Float64, Float64, Float64) =
        let (ar, ag, ab, aa) = a;
        let (br, bg, bb, ba) = b;
        (ar + (br - ar) * k, ag + (bg - ag) * k, ab + (bb - ab) * k, aa + (ba - aa) * k)

    /// 絵 tex の (u, v) の値を、周りの 2 × 2 画素からなめらかに読む（外は端の画素）。
    def linearAt(tex: ShaderEval.HdrTexture, u: Float64, v: Float64): (Float64, Float64, Float64, Float64) =
        let (w, h) = (ShaderEval.hdrWidthOf(tex), ShaderEval.hdrHeightOf(tex));
        let x = u * Int32.toFloat64(w) - 0.5;
        let y = v * Int32.toFloat64(h) - 0.5;
        let index = (at: Float64, n: Int32) -> Int32.max(0, Int32.min(n - 1, Float64.tryToInt32(Float64.floor(at)) |> Option.getWithDefault(0)));
        let (x0, x1, y0, y1) = (index(x, w), index(x + 1.0, w), index(y, h) * w, index(y + 1.0, h) * w);
        let color = (i: Int32) -> (ShaderEval.hdrChannelOf(tex, i * 4), ShaderEval.hdrChannelOf(tex, i * 4 + 1), ShaderEval.hdrChannelOf(tex, i * 4 + 2), ShaderEval.hdrChannelOf(tex, i * 4 + 3));
        let fx = x - Float64.floor(x);
        mixed(mixed(color(y0 + x0), color(y0 + x1), fx), mixed(color(y1 + x0), color(y1 + x1), fx), y - Float64.floor(y))

    // WhyNot: 輪郭をまたいで色を混ぜると、手前の物体に背景の色が漏れる。
    def sampleColor(tex: ShaderEval.HdrTexture, u: Float64, v: Float64, hitDepth: Float64): (Float64, Float64, Float64) =
        let w = ShaderEval.hdrWidthOf(tex);
        let h = ShaderEval.hdrHeightOf(tex);
        let x = u * Int32.toFloat64(w) - 0.5;
        let y = v * Int32.toFloat64(h) - 0.5;
        let (x0, y0) = (Float64.floor(x), Float64.floor(y));
        let (fx, fy) = (x - x0, y - y0);
        let clampTo = (i: Float64, n: Int32) -> Int32.max(0, Int32.min(n - 1, Float64.tryToInt32(i) |> Option.getWithDefault(0)));
        let at = (tx: Float64, ty: Float64, chan: Int32) -> ShaderEval.hdrChannelOf(tex, (clampTo(ty, h) * w + clampTo(tx, w)) * 4 + chan);
        let band = hitDepth * ScreenEffects3d.ReflectionTrace.ssrDepthRatio();
        let weight = (tx, ty) -> 1.0 - smooth(band, 2.0 * band, Float64.abs(at(tx, ty, 3) - hitDepth));
        let a = (1.0 - fx) * (1.0 - fy) * weight(x0, y0);
        let b = fx * (1.0 - fy) * weight(x0 + 1.0, y0);
        let c = (1.0 - fx) * fy * weight(x0, y0 + 1.0);
        let d = fx * fy * weight(x0 + 1.0, y0 + 1.0);
        let total = Float64.max(0.0001, a+b+c+d);
        let channel = (chan: Int32) -> (a*at(x0,y0,chan) + b*at(x0+1.0,y0,chan) +
            c*at(x0,y0+1.0,chan) + d*at(x0+1.0,y0+1.0,chan)) / total;
        (channel(0), channel(1), channel(2))
}
