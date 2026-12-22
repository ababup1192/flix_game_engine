// SoftRaster3d.Internal.Pixel — 三角形 1 つの画素ごとの塗り（走査線の被覆・画素の位置の面の値・法線マップ・lightmap・材質の色・かすみ）。SoftRaster3d の描き手の中身。

pub mod SoftRaster3d.Internal.Pixel {

    use SoftRaster3d.{Baked, Fog, Ink, Lights, Mat, PlacedBake, NeighborWeights, NormalMapping, Occlusions, ShadeEnv, Tri, affineSlot, applyFog, applyNormalMap, billboardCutoff, colorSlot, evalLight, evalLightBaked, offsetSlot, stride, sunLitOf, tangentSlot, toSrgbOpaque, unoccluded, uv2Slot, uvSlot}

    /// 三角形 ti が行 py（画素の中心の y）で覆う画素の奥行きを比べ、手前なら番号と重み（画面の段の λ0・λ1）を残す。
    /// ビルボードの α の抜きと cutout の材質の α の抜きと画素の模様の抜き（Scene3d.Backend.ditherKeepsPixel）は、深度を書く前に行う（抜いた画素の奥の物が見える）。
    /// redraws なら同じ奥行きの画素も通す（前の段で環境マップの色で塗った物を塗り直す）。
    pub def coverRow(redraws: Bool, lw: Int32, py: Float64, tris: Vector[Tri], inks: Vector[Ink], mats: Vector[Mat], time: Float64, affine: Float64, ti: Int32,
                 depth: Array[Float64, r], winner: Array[Int32, r],
                 w0: Array[Float64, r], w1: Array[Float64, r]): Unit \ Read[r] + Write[r] =
        let Tri.Tri(v, area, ink, mat, opacity) = Vector.get(ti, tris);
        let yi = SoftRaster3d.Internal.floorInt(py);
        let s = stride();
        let (x0, y0, z0, q0) = (Vector.get(0, v), Vector.get(1, v), Vector.get(2, v), Vector.get(3, v));
        let (x1, y1, z1, q1) = (Vector.get(s, v), Vector.get(s + 1, v), Vector.get(s + 2, v), Vector.get(s + 3, v));
        let (x2, y2, z2, q2) = (Vector.get(s * 2, v), Vector.get(s * 2 + 1, v), Vector.get(s * 2 + 2, v), Vector.get(s * 2 + 3, v));
        let lo = Int32.max(0, SoftRaster3d.Internal.ceilInt(Float64.min(x0, Float64.min(x1, x2)) - 0.5));
        let hi = Int32.min(lw - 1, SoftRaster3d.Internal.floorInt(Float64.max(x0, Float64.max(x1, x2)) - 0.5));
        def loop(x: Int32): Unit \ Read[r] + Write[r] =
            if (x > hi) ()
            else {
                let px = Int32.toFloat64(x) + 0.5;
                let l0 = ((x2 - x1) * (py - y1) - (y2 - y1) * (px - x1)) / area;
                let l1 = ((x0 - x2) * (py - y2) - (y0 - y2) * (px - x2)) / area;
                let l2 = 1.0 - l0 - l1;
                let z = l0 * z0 + l1 * z1 + l2 * z2;
                let covered = l0 >= 0.0 and l1 >= 0.0 and l2 >= 0.0 and z >= -1.0 and z <= 1.0 and (z < Array.get(x, depth) or (redraws and z == Array.get(x, depth)));
                let keep = covered and Scene3d.Backend.ditherKeepsPixel(x, yi, opacity) and (ink < 0 or {
                    let (u, uv) = perspectiveUv(v, l0, l1, l2, q0, q1, q2);
                    alphaOf(sampleInk(Vector.get(ink, inks), u, uv)) >= billboardCutoff()
                }) and (mat < 0 or not isCutAway(Vector.get(mat, mats), time, affine, v, SoftRaster3d.Internal.perspectiveWeights(l0, l1, l2, q0, q1, q2)));
                if (keep) {
                    Array.put(z, x, depth);
                    Array.put(ti, x, winner);
                    Array.put(l0, x, w0);
                    Array.put(l1, x, w1)
                } else ();
                loop(x + 1)
            };
        loop(lo)

    /// 頂点の欄 k を奥行きで補正して補間する。
    pub def attr(v: Vector[Float64], k: Int32, b0: Float64, b1: Float64, b2: Float64): Float64 =
        let s = stride();
        b0 * Vector.get(k, v) + b1 * Vector.get(s + k, v) + b2 * Vector.get(s * 2 + k, v)

    /// 奥行きで補正した重み（perspectiveWeights の値）での world の点。
    pub def worldAt(v: Vector[Float64], weights: (Float64, Float64, Float64, Float64)): Vec3.Vec3 =
        let (b0, b1, b2, _) = weights;
        Vec3.v3(attr(v, 4, b0, b1, b2), attr(v, 5, b0, b1, b2), attr(v, 6, b0, b1, b2))

    /// 奥行きで補正した重みでの法線（長さ 1 にそろえる）。
    pub def normalAt(v: Vector[Float64], weights: (Float64, Float64, Float64, Float64)): Vec3.Vec3 =
        let (b0, b1, b2, _) = weights;
        Vec3.normalized(Vec3.v3(attr(v, 7, b0, b1, b2), attr(v, 8, b0, b1, b2), attr(v, 9, b0, b1, b2)))

    /// 奥行きで補正した重みでの、材質が読む画素の入力（world の点・法線・uv・頂点の色）。
    pub def surfaceAt(v: Vector[Float64], weights: (Float64, Float64, Float64, Float64)): ShaderEval.SurfacePoint =
        let (b0, b1, b2, _) = weights;
        let (c, uv) = (colorSlot(), uvSlot());
        { world = worldAt(v, weights), normal = normalAt(v, weights),
          uv = { x = attr(v, uv, b0, b1, b2), y = attr(v, uv + 1, b0, b1, b2) },
          color = { r = attr(v, c, b0, b1, b2), g = attr(v, c + 1, b0, b1, b2), b = attr(v, c + 2, b0, b1, b2) },
          offset = Vec3.v3(attr(v, offsetSlot(), b0, b1, b2), attr(v, offsetSlot() + 1, b0, b1, b2), attr(v, offsetSlot() + 2, b0, b1, b2)) }

    /// 材質が読む画素の入力（surfaceAt）の uv を、場面のアフィンの割合 affine だけ画面の上でまっすぐつないだ uv へ寄せた物（SoftRaster3d.Psx.affineUv）。
    /// affine が 0 なら surfaceAt のまま。
    // WhyNot: surfaceAt で寄せない — ビルボードも surfaceAt の uv で絵の px を読み、GPU の描き手のビルボードはアフィンにしない。
    pub def materialSurfaceAt(affine: Float64, v: Vector[Float64], weights: (Float64, Float64, Float64, Float64)): ShaderEval.SurfacePoint =
        let point = surfaceAt(v, weights);
        if (affine <= 0.0) point
        else {
            let (b0, b1, b2, depth) = weights;
            let weighted = (attr(v, affineSlot(), b0, b1, b2), attr(v, affineSlot() + 1, b0, b1, b2));
            { uv = SoftRaster3d.Psx.affineUv(affine, depth, (point#uv#x, point#uv#y), weighted) | point }
        }

    /// 奥行きで補正した重みでのタンジェント（xyz は長さをそろえない・w は ±1 の補間）。
    pub def tangentAt(v: Vector[Float64], weights: (Float64, Float64, Float64, Float64)): (Vec3.Vec3, Float64) =
        let (b0, b1, b2, _) = weights;
        let t = tangentSlot();
        (Vec3.v3(attr(v, t, b0, b1, b2), attr(v, t + 1, b0, b1, b2), attr(v, t + 2, b0, b1, b2)), attr(v, t + 3, b0, b1, b2))

    pub def normalMappingOf(m: Mat): Option[NormalMapping] =
        let Mat.Mat(_, _, _, _, _, normal, _, _, _, _) = m;
        normal

    /// 三角形 tri の、画面の重み (l0, l1) の画素 pixel と 2 × 2 の区画を組む横隣と縦隣の画素の、奥行きで補正した重み
    /// （偶数の列・行は右・下、奇数は左・上）。重みは画面の上で線形なので、隣が三角形の外でも同じ式を外へ延ばす（GL の区画の helper の画素と同じ）。
    // WhyNot: いつも右隣と下隣を取らない — GL の dFdx / dFdy は 2 × 2 の区画の中の差なので、奇数の列では左隣との差になる。
    //   右隣で取ると奇数の列の lod が半画素ずれ、段の境目の画素が GL とそろわない（区画は層の左上を原点に取る）。
    // WhyNot: 段つきの絵を読む材質かを見てから隣を求める形にしない — 法線マップも隣の uv を読むので分岐が 2 つに割れる。ここは重みの
    //   足し算で済み、重い評価（隣の bindings からの評価）は ShaderEval.evalMaterial3dMip が段つきの材質だけで行う。
    pub def neighborWeights(tri: Tri, pixel: (Int32, Int32), l0: Float64, l1: Float64): NeighborWeights =
        let Tri.Tri(v, area, _, _, _) = tri;
        let (px, py) = pixel;
        let stepOf = (k: Int32) -> if (Int32.remainder(k, 2) == 0) 1.0 else -1.0;
        let (sx, sy) = (stepOf(px), stepOf(py));
        let s = stride();
        let (x0, y0, q0) = (Vector.get(0, v), Vector.get(1, v), Vector.get(3, v));
        let (x1, y1, q1) = (Vector.get(s, v), Vector.get(s + 1, v), Vector.get(s + 3, v));
        let (x2, y2, q2) = (Vector.get(s * 2, v), Vector.get(s * 2 + 1, v), Vector.get(s * 2 + 3, v));
        let at = (a: Float64, b: Float64) -> SoftRaster3d.Internal.perspectiveWeights(a, b, 1.0 - a - b, q0, q1, q2);
        (at(l0 - sx * (y2 - y1) / area, l1 - sx * (y0 - y2) / area), at(l0 + sy * (x2 - x1) / area, l1 + sy * (x0 - x2) / area))

    /// 頂点の欄 v の、横隣と縦隣の画素（neighborWeights の重み）の材質が読む入力。
    pub def neighborPoints(affine: Float64, v: Vector[Float64], neighbors: NeighborWeights): (ShaderEval.SurfacePoint, ShaderEval.SurfacePoint) =
        let (nextX, nextY) = neighbors;
        (materialSurfaceAt(affine, v, nextX), materialSurfaceAt(affine, v, nextY))

    /// 奥行きで補正した重みでの 2 本目の uv。
    pub def uv2At(v: Vector[Float64], weights: (Float64, Float64, Float64, Float64)): (Float64, Float64) =
        let (b0, b1, b2, _) = weights;
        (attr(v, uv2Slot(), b0, b1, b2), attr(v, uv2Slot() + 1, b0, b1, b2))

    /// lightmap bake の、頂点の欄 v の画素（奥行きで補正した重み weights・横隣と縦隣の重み neighbors）で段つきで読んだ rgb。
    pub def lightmapSampleAt(bake: Baked, v: Vector[Float64], weights: (Float64, Float64, Float64, Float64), neighbors: NeighborWeights): (Float64, Float64, Float64) =
        let (u, uvV) = uv2At(v, weights);
        let (nextX, nextY) = neighbors;
        let (xu, xv) = uv2At(v, nextX);
        let (yu, yv) = uv2At(v, nextY);
        SoftRaster3d.Internal.lightmapRgbAt(bake#texture, bake#maxLevels, bake#uvRect, (u, uvV), (xu, xv), (yu, yv))

    /// 材質のある物の画素の光（lightmap が無ければ evalLight・あれば evalLightBaked）。n = 光の計算に使う法線。
    pub def materialLight(bake: Option[Baked], lights: Lights, pointLit: Vector[Float64], v: Vector[Float64], weights: (Float64, Float64, Float64, Float64),
                      neighbors: NeighborWeights, p: (Float64, Float64, Float64), n: Vec3.Vec3, sunLit: Float64, ao: Occlusions): (Float64, Float64, Float64) =
        let (px, py, pz) = p;
        match bake {
            case None    => evalLight(lights, pointLit, px, py, pz, n#x, n#y, n#z, sunLit, ao)
            case Some(b) => evalLightBaked(lights, pointLit, b, lightmapSampleAt(b, v, weights, neighbors), px, py, pz, n#x, n#y, n#z, ao)
        }

    /// 光の計算に使う法線（法線マップが無ければ point の法線のまま。式はファイルの頭）。法線マップは段つきの Linear で読む
    /// （lod は uv の右隣と下隣との差から Mip.lodOf）。流れる法線マップ（nm#flows）は time の時刻の値で 2 通りを読んで重ねる。
    pub def mappedNormal(normal: Option[NormalMapping], point: ShaderEval.SurfacePoint, neighbors: (ShaderEval.SurfacePoint, ShaderEval.SurfacePoint),
                     tangent: (Vec3.Vec3, Float64), time: Float64): Vec3.Vec3 =
        normal |> Option.map(nm -> mappedWith(nm, point, neighbors, tangent, time)) |> Option.getWithDefault(point#normal)

    def mappedWith(nm: NormalMapping, point: ShaderEval.SurfacePoint, neighbors: (ShaderEval.SurfacePoint, ShaderEval.SurfacePoint),
                   tangent: (Vec3.Vec3, Float64), time: Float64): Vec3.Vec3 = match nm#flows {
        case None        =>
            let (raw, w) = tangent;
            applyNormalMap(point#normal, raw, w, nm#strength, layerRgb(nm, point, neighbors, (1.0, 0.0, 0.0)))
        case Some(flows) => layeredNormal(nm, flows, point, neighbors, tangent, time)
    }

    /// 法線マップの絵 nm を、uv × tiling + (offset x, y) で段つきの Linear で読んだ rgb（tiling = 1・offset 0 は流れの無い読みと同じ。lod は倍率を掛けた uv の隣との差から）。
    def layerRgb(nm: NormalMapping, point: ShaderEval.SurfacePoint, neighbors: (ShaderEval.SurfacePoint, ShaderEval.SurfacePoint),
                 layer: (Float64, Float64, Float64)): (Float64, Float64, Float64) =
        let (tiling, offX, offY) = layer;
        let (nextX, nextY) = neighbors;
        let (u, uvV) = (point#uv#x, point#uv#y);
        let lod = match Vector.head(nm#texture) {
            case Some(base) =>
                Mip.lodOf({ dudx = tiling * (nextX#uv#x - u), dvdx = tiling * (nextX#uv#y - uvV), dudy = tiling * (nextY#uv#x - u), dvdy = tiling * (nextY#uv#y - uvV) },
                          base#width, base#height, Vector.length(nm#texture))
            case None => 0.0
        };
        ShaderEval.sampleMipRgb(nm#texture, { linear = true, repeat = nm#repeat }, lod, u * tiling + offX, uvV * tiling + offY)

    /// 流れる法線マップ（GPU の normalLayered と同じ値: Scene3d.Internal.NormalLayers.valuesOf の 8 つ・SoftRaster3d.applyNormalLayers）の法線。
    def layeredNormal(nm: NormalMapping, flows: (Scene3d.NormalLayer, Option[Scene3d.NormalLayer]), point: ShaderEval.SurfacePoint,
                      neighbors: (ShaderEval.SurfacePoint, ShaderEval.SurfacePoint), tangent: (Vec3.Vec3, Float64), time: Float64): Vec3.Vec3 =
        let v = Scene3d.Internal.NormalLayers.valuesOf(flows, time);
        let at = (i: Int32) -> Vector.get(i, v);
        let (raw, w) = tangent;
        let a = layerRgb(nm, point, neighbors, (at(4), at(0), at(1)));
        let b = layerRgb(nm, point, neighbors, (at(5), at(2), at(3)));
        SoftRaster3d.applyNormalLayers(point#normal, raw, w, (at(6), at(7)), a, b)

    /// cutout の材質 m で、この画素の α が材質のしきい値未満か（cutout でない材質は捨てない）。
    pub def isCutAway(m: Mat, time: Float64, affine: Float64, v: Vector[Float64], weights: (Float64, Float64, Float64, Float64)): Bool =
        let Mat.Mat(compiled, cutoff, _, _, _, _, _, _, _, _) = m;
        // WhyNot: cutoff が 0 の材質で α を求めない — cutout でない材質の画素ごとに材質の式を 1 回余分に回すことになる。
        cutoff > 0.0 and ShaderEval.evalMaterial3d(compiled, materialSurfaceAt(affine, v, weights), time)#alpha < cutoff

    pub def perspectiveUv(v: Vector[Float64], l0: Float64, l1: Float64, l2: Float64,
                      q0: Float64, q1: Float64, q2: Float64): (Float64, Float64) =
        let (b0, b1, b2, _) = SoftRaster3d.Internal.perspectiveWeights(l0, l1, l2, q0, q1, q2);
        (attr(v, uvSlot(), b0, b1, b2), attr(v, uvSlot() + 1, b0, b1, b2))

    pub def sampleInk(ink: Ink, u: Float64, v: Float64): Int32 =
        let Ink.Ink(tex, x0, y0, x1, y1, _, _, _, _, _, _) = ink;
        let ix = Int32.max(x0, Int32.min(x1 - 1, SoftRaster3d.Internal.floorInt(u)));
        let iy = Int32.max(y0, Int32.min(y1 - 1, SoftRaster3d.Internal.floorInt(v)));
        Vector.get(iy * tex#width + ix, tex#pixels)

    pub def alphaOf(argb: Int32): Float64 = Int32.toFloat64(SoftRaster.channelOf(24, argb)) / 255.0

    pub def channel01(shift: Int32, argb: Int32): Float64 = Int32.toFloat64(SoftRaster.channelOf(shift, argb)) / 255.0

    /// 勝った三角形の画素の色（r, g, b, α = 1。画面の値・0..1 に切らない — 切るのは書く所）。
    /// env = 材質の画素が読む場面の値（lights・fog・eye・lut はその中身と同じ物）。
    // WhyNot: lights・fog・eye・lut を env から読まない — レコードの欄は名前で引くので、画素ごとに 4 回引くと CPU の 3D が 1 割遅くなる。
    pub def shadePixel(tri: Tri, inks: Vector[Ink], mats: Vector[Mat], bakes: Vector[PlacedBake], env: ShadeEnv,
                   lights: Lights, fog: Fog, eye: (Float64, Float64, Float64), lut: Texture3d.ColorLut,
                   depthBand: Option[(Float64, Float64)], pixel: (Int32, Int32),
                   l0: Float64, l1: Float64): (Float64, Float64, Float64, Float64) =
        let Tri.Tri(v, _, ink, mat, _) = tri;
        let s = stride();
        let weights = SoftRaster3d.Internal.perspectiveWeights(l0, l1, 1.0 - l0 - l1, Vector.get(3, v), Vector.get(s + 3, v), Vector.get(s * 2 + 3, v));
        let (b0, b1, b2, _) = weights;
        let (px, py, pz) = (attr(v, 4, b0, b1, b2), attr(v, 5, b0, b1, b2), attr(v, 6, b0, b1, b2));
        let (ex, ey, ez) = eye;
        match depthBand {
            case Some((near, range)) =>
                let (dx, dy, dz) = (px - ex, py - ey, pz - ez);
                let gray = Num.clamp01((Num.sqrt(dx * dx + dy * dy + dz * dz) - near) / Float64.max(range, 1.0e-6));
                (gray, gray, gray, 1.0)
            case None =>
                let point = surfaceAt(v, weights);
                let litWith = (sunLit: Float64, pointLit: Vector[Float64], base: (Float64, Float64, Float64)) -> {
                    let (br, bg, bb) = base;
                    let n = point#normal;
                    let (lr, lg, lb) = evalLight(lights, pointLit, px, py, pz, n#x, n#y, n#z, sunLit, screenAoAt(env, pixel));
                    applyFog(fog, ex, ey, ez, px, py, pz, br * lr, bg * lg, bb * lb)
                };
                let meshLit = (base: (Float64, Float64, Float64)) ->
                    litWith(sunLitOf(lights, (px, py, pz), point#normal, point#normal), SoftRaster3d.PointShadows.pointLitOf(lights, None, (px, py, pz), point#normal, point#normal), base);
                if (ink >= 0) {
                    let drawn = Vector.get(ink, inks);
                    // WhyNot: ビルボードに点光源の影を引かない — 板はカメラへ向いた面で、受ける点の約束（太陽の billboardShadowPointOf に当たる物）が点光源には無い。
                    let billboardLit = (base: (Float64, Float64, Float64)) -> litWith(billboardSunLit(lights, drawn, point), SoftRaster3d.PointShadows.unshadowedPointsOf(lights), base);
                    let (r, g, b) = inkColor(lut, drawn, point#uv#x, point#uv#y, billboardLit);
                    toSrgbOpaque(lut, r, g, b)
                }
                else if (mat < 0) { let (r, g, b) = meshLit((point#color#r, point#color#g, point#color#b)); toSrgbOpaque(lut, r, g, b) }
                else { let (r, g, b, _) = materialPixel(tri, Vector.get(mat, mats), Vector.get(mat, bakes), env, pixel, l0, l1); toSrgbOpaque(lut, r, g, b) }
        }

    /// 層の画素 pixel の SSAO の値（mask の無い場面は 1・材質の AO は 1 のまま）。
    pub def screenAoAt(env: ShadeEnv, pixel: (Int32, Int32)): Occlusions = match env#ao {
        case None    => unoccluded()
        case Some(m) =>
            let (x, y) = pixel;
            let a = SoftRaster3d.ScreenEffects.valueAt(m, x, y);
            { screen = a, screenDirect = SoftRaster3d.ScreenEffects.directOf(m, a), material = 1.0 }
    }

    /// 材質 material の三角形 tri の画面の重み (l0, l1) の画素の色（線形の量のまま — 呼び手が画面の値へ戻す）と α（α は材質の α。不透明の物を塗る呼び手は捨てる）。
    /// 裏の三角形（画面で反時計回り。両面の材質の物だけが残る）は、光の計算の法線を裏返す（spec の Normal は裏返さない）。
    pub def materialPixel(tri: Tri, material: Mat, bake: PlacedBake, env: ShadeEnv, pixel: (Int32, Int32),
                      l0: Float64, l1: Float64): (Float64, Float64, Float64, Float64) =
        let Tri.Tri(v, area, _, _, _) = tri;
        let s = stride();
        let weights = SoftRaster3d.Internal.perspectiveWeights(l0, l1, 1.0 - l0 - l1, Vector.get(3, v), Vector.get(s + 3, v), Vector.get(s * 2 + 3, v));
        let point = materialSurfaceAt(env#affine, v, weights);
        let (px, py, pz) = (point#world#x, point#world#y, point#world#z);
        let (ex, ey, ez) = env#eye;
        let nextWeights = neighborWeights(tri, pixel, l0, l1);
        let neighbors = neighborPoints(env#affine, v, nextWeights);
        let facingPoint = if (area < 0.0) { normal = Vec3.mul(point#normal, -1.0) | point } else point;
        let lightNormal = mappedNormal(normalMappingOf(material), facingPoint, neighbors, tangentAt(v, weights), env#time);
        // 写しを読む葉の入力（写しを持つ描きの時だけ求める）。GL の copyArgumentStatements と同じ値: 画素の位置（行は下が 0）・法線マップの傾きの目の空間の x・y・目からの距離と向きの y。
        let frame = env#copy;
        let copying = frame#active;
        let reach = if (copying) Num.sqrt((px - ex) * (px - ex) + (py - ey) * (py - ey) + (pz - ez) * (pz - ez)) else 0.0;
        let copyInput = { active = copying, fragX = Int32.toFloat64(fst(pixel)) + 0.5, fragY = frame#height - Int32.toFloat64(snd(pixel)) - 0.5,
                          bendX = if (copying) Vec3.dot(Vec3.sub(lightNormal, facingPoint#normal), frame#right) else 0.0,
                          bendY = if (copying) Vec3.dot(Vec3.sub(lightNormal, facingPoint#normal), frame#up) else 0.0, viewDistance = reach,
                          viewY = if (copying) (py - ey) / Float64.max(reach, 1.0e-4) else 0.0 };
        let sunLit = sunLitOf(env#lights, (px, py, pz), facingPoint#normal, lightNormal);
        let pointLit = SoftRaster3d.PointShadows.pointLitOf(env#lights, if (bake#shadowmask) Some(uv2At(v, weights)) else None, (px, py, pz), facingPoint#normal, lightNormal);
        // WhyNot: 光を材質の値より先に求めない — 材質の AO（環境の光に掛ける）は材質の値を読んだ後で分かる。どちらの枝も光は 1 回だけ求める。
        let lightWith = (materialAo: Float64) ->
            materialLight(bake#lightmap, env#lights, pointLit, v, weights, nextWeights, (px, py, pz), lightNormal, sunLit, { material = materialAo | screenAoAt(env, pixel) });
        let litFogged = (base: (Float64, Float64, Float64)) -> {
            let (br, bg, bb) = base;
            let (lr, lg, lb) = lightWith(1.0);
            applyFog(env#fog, ex, ey, ez, px, py, pz, br * lr, bg * lg, bb * lb)
        };
        let glossyFogged = (base: (Float64, Float64, Float64), metallic: Float64, roughness: Float64, materialAo: Float64) -> {
            let (br, bg, bb) = base;
            let (lr, lg, lb) = lightWith(materialAo);
            let Lights.Lights(_, _, _, _, _, points, spots, shadow, sun, _, _, physical, inverseUnits, _, _) = env#lights;
            let (sx, sy, sz, sr, sg, sb) = SoftRaster3d.Sun.terms(sun);
            let SoftRaster3d.Internal.SkyColors.SkyColors(zr, zg, zb, hr, hg, hb, gr, gg, gb, curve, skySun) = env#reflection;
            // WhyNot: 写しで辿らない材質に空の太陽を渡さない — GPU は +sr の材質の映り込みにだけ太陽の円盤を足す（LightModel3d.skyReflection）。
            let SoftRaster3d.Internal.SkySunArgs.SkySunArgs(tx, ty, tz, dr, dg, db, lr2, lg2, lb2, inner, outer, power) = if (isScreenSpace(material)) skySun else SoftRaster3d.Internal.noSkySunArgs();
            let normal = (lightNormal#x, lightNormal#y, lightNormal#z);
            let (er, eg, eb) = match env#environment {
                case Some(e) => SoftRaster3d.Internal.environmentColorAt(e, (px, py, pz), normal, base, (metallic, roughness), env#eye)
                case None    => (0.0, 0.0, 0.0)
            };
            let (hitR, hitG, hitB, sure) = ssrOf(env, material, (px, py, pz), normal, roughness);
            // WhyNot: 辿らない画素（ほとんどの光沢の画素）で線形への変換を呼ばない。
            let (ssrR, ssrG, ssrB) = if (sure > 0.0) (Texture3d.srgbToLinearLut(env#lut, hitR) * sure, Texture3d.srgbToLinearLut(env#lut, hitG) * sure, Texture3d.srgbToLinearLut(env#lut, hitB) * sure) else (0.0, 0.0, 0.0);
            let screenAo = screenAoAt(env, pixel)#screen;
            let (cr, cg, cb) = SoftRaster3dLight.pbrAt(points, spots, shadow, pointLit, px, py, pz, lightNormal#x, lightNormal#y, lightNormal#z, br, bg, bb, lr, lg, lb,
                                                       metallic, roughness, 0.0, ex, ey, ez, zr, zg, zb, hr, hg, hb, gr, gg, gb, curve,
                                                       tx, ty, tz, dr, dg, db, lr2, lg2, lb2, inner, outer, power,
                                                       er, eg, eb, if (Option.isEmpty(env#environment)) 0.0 else 1.0, sx, sy, sz, sr, sg, sb, sunLit,
                                                       physical, inverseUnits, screenAo, materialAo,
                                                       ssrR, ssrG, ssrB, 1.0 - sure, 1.0 - sure, 1.0 - sure);
            let (fr, fg, fb) = match clearcoatOf(material) {
                case None => (cr, cg, cb)
                case Some(cc) =>
                    let cn = facingPoint#normal;
                    let ccNormal = (cn#x, cn#y, cn#z);
                    let (cer, ceg, ceb) = match env#environment {
                        case Some(e) => SoftRaster3d.Internal.environmentColorAt(e, (px, py, pz), ccNormal, (0.0, 0.0, 0.0), (0.0, cc#roughness), env#eye)
                        case None    => (0.0, 0.0, 0.0)
                    };
                    let (ccr, ccg, ccb) = SoftRaster3dLight.pbrAt(points, spots, shadow, pointLit, px, py, pz, cn#x, cn#y, cn#z, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0,
                                                                  0.0, cc#roughness, 0.0, ex, ey, ez, zr, zg, zb, hr, hg, hb, gr, gg, gb, curve,
                                                                  tx, ty, tz, dr, dg, db, lr2, lg2, lb2, inner, outer, power,
                                                                  cer, ceg, ceb, if (Option.isEmpty(env#environment)) 0.0 else 1.0, sx, sy, sz, sr, sg, sb, sunLit,
                                                                  physical, inverseUnits, screenAo, materialAo,
                                                                  0.0, 0.0, 0.0, 1.0, 1.0, 1.0);
                    let ccNv = viewDotAt(cn, (px, py, pz), env#eye);
                    let ccFresnel = 1.0 - transmissionOf(cc#roughness, ccNv);
                    let keepBase = 1.0 - cc#strength * ccFresnel;
                    (cr * keepBase + ccr * cc#strength, cg * keepBase + ccg * cc#strength, cb * keepBase + ccb * cc#strength)
            };
            applyFog(env#fog, ex, ey, ez, px, py, pz, fr, fg, fb)
        };
        // WhyNot: 旗の無い材質で n·v を求めない — 画素ごとの余分な平方根になる。
        let Mat.Mat(_, _, _, _, _, _, _, _, transmits, _) = material;
        let viewDot = if (transmits) viewDotAt(lightNormal, (px, py, pz), env#eye) else 1.0;
        materialColor(material, env#lut, env#time, point, neighbors, copyInput, viewDot, litFogged, glossyFogged)

    def viewDotAt(n: Vec3.Vec3, p: (Float64, Float64, Float64), eye: (Float64, Float64, Float64)): Float64 =
        let (px, py, pz) = p;
        let (ex, ey, ez) = eye;
        let (dx, dy, dz) = (ex - px, ey - py, ez - pz);
        Float64.max(LightModel3d.Internal.minNormalView(), (n#x * dx + n#y * dy + n#z * dz) / Float64.max(Num.sqrt(dx * dx + dy * dy + dz * dz), 1.0e-12))

    /// 材質 material の画素の映り込みを写しの上で辿った (r, g, b, 確からしさ)（画面の値の色。ScreenSpace でない材質・写しの無い描きは確からしさ 0）。
    // WhyNot: 確からしさを掛けた線形の色を作る所（呼び手）と辿る所を分ける — 辿りは @DontInline の 1 つに閉じ、画素のループに入る大きさを抑える。
    /// 材質が写しで映り込みを辿るか（Scene3d.Reflections.ScreenSpace）。
    def isScreenSpace(material: Mat): Bool =
        let Mat.Mat(_, _, _, _, _, _, _, ssr, _, _) = material;
        ssr

    def clearcoatOf(material: Mat): Option[Scene3d.Clearcoat] =
        let Mat.Mat(_, _, _, _, _, _, _, _, _, cc) = material;
        cc

    def ssrOf(env: ShadeEnv, material: Mat, p: (Float64, Float64, Float64), n: (Float64, Float64, Float64), roughness: Float64): (Float64, Float64, Float64, Float64) =
        let Mat.Mat(_, _, _, _, _, _, _, ssr, _, _) = material;
        if (not ssr) (0.0, 0.0, 0.0, 0.0)
        else match env#copy#ssr {
            case Some(src) => SoftRaster3d.Internal.ScreenReflections.at(src, p, n, roughness)
            case None      => (0.0, 0.0, 0.0, 0.0)
        }

    /// ビルボード ink の画素 point（uv の欄は絵の px）が受ける太陽の影の割合。影を受けない物は 1。
    /// 受ける点は Scene3d.Backend.billboardShadowPointOf・点をずらす向きは太陽への向き・光の計算の法線はカメラへ向く向き（GL の billboardFragmentSource と同じ）。
    pub def billboardSunLit(lights: Lights, ink: Ink, point: ShaderEval.SurfacePoint): Float64 =
        let Ink.Ink(_, _, _, _, _, _, _, _, _, receives, f) = ink;
        if (not receives) 1.0
        else {
            let Lights.Lights(_, _, _, _, _, _, _, _, sun, _, _, _, _, _, _) = lights;
            let (tx, ty, tz, _, _, _) = SoftRaster3d.Sun.terms(sun);
            let toward = Vec3.v3(tx, ty, tz);
            let r = f#sourceRect;
            let v = if (r#size#y == 0.0) 0.0 else (point#uv#y - r#position#y) / r#size#y;
            let p = Scene3d.Backend.billboardShadowPointOf(f, toward, v);
            sunLitOf(lights, (p#x, p#y, p#z), toward, point#normal)
        }

    /// ビルボードの絵の (u, v) の色（線形の量へ戻す）に tint を掛け、lit なら光とかすみを当てる。
    pub def inkColor(lut: Texture3d.ColorLut, ink: Ink, u: Float64, v: Float64,
                 litFogged: ((Float64, Float64, Float64)) -> (Float64, Float64, Float64)): (Float64, Float64, Float64) =
        let Ink.Ink(_, _, _, _, _, tr, tg, tb, isLit, _, _) = ink;
        let texel = sampleInk(ink, u, v);
        let toLinear = Texture3d.srgbToLinearLut(lut);
        let base = (toLinear(channel01(16, texel)) * tr, toLinear(channel01(8, texel)) * tg, toLinear(channel01(0, texel)) * tb);
        if (isLit) litFogged(base) else base

    /// 材質の色と α: albedo × tint に光とかすみを当ててから emission × emissionIntensity を足す（GL の Render3d と同じ順）。α は材質の α のまま。
    /// Spec の出口の albedo.rgb と emission を線形の量へ戻してから計算する（色は線形の量のまま返す）。
    // WhyNot: emission にかすみを掛けない — 自分で光る物（溶岩・目）は遠くでもかすみに沈まずに見えてほしい。
    /// metallic と roughness を持つ材質（sample#metallicRoughness が Some）は、litFogged の代わりに glossyFogged（albedo × tint・metallic・roughness・材質の AO）で光を当てる。
    /// copy = 写しを読む葉の入力（active が偽なら読まない）。
    pub def materialColor(m: Mat, lut: Texture3d.ColorLut, time: Float64, point: ShaderEval.SurfacePoint, neighbors: (ShaderEval.SurfacePoint, ShaderEval.SurfacePoint),
                      copy: SoftRaster3d.CopyInput, viewDot: Float64,
                      litFogged: ((Float64, Float64, Float64)) -> (Float64, Float64, Float64),
                      glossyFogged: ((Float64, Float64, Float64), Float64, Float64, Float64) -> (Float64, Float64, Float64)): (Float64, Float64, Float64, Float64) =
        let Mat.Mat(compiled, _, tr, tg, tb, _, intensity, _, transmits, _) = m;
        let (nextX, nextY) = neighbors;
        let sample = if (copy#active) ShaderEval.evalMaterial3dMipCopy(compiled, point, nextX, nextY, time, copy#fragX, copy#fragY, copy#bendX, copy#bendY, copy#viewDistance, copy#viewY)
                     else ShaderEval.evalMaterial3dMip(compiled, point, nextX, nextY, time);
        let a = sample#albedo;
        let e = sample#emission;
        // WhyNot: emission の無い材質（0 の色）を変換に通さない — 0 は変換しても 0 で、材質の画素ごとに 3 回の表引きが無駄になる。
        let glows = not (e#r == 0.0 and e#g == 0.0 and e#b == 0.0);
        let base = (Texture3d.srgbToLinearLut(lut, a#r) * tr, Texture3d.srgbToLinearLut(lut, a#g) * tg, Texture3d.srgbToLinearLut(lut, a#b) * tb);
        let (r, g, b) = match sample#metallicRoughness {
            case None                    => litFogged(base)
            case Some((metallic, rough)) => glossyFogged(base, metallic, rough, sample#materialOcclusion)
        };
        // WhyNot: emission の旗を GL と別の式にしない — GL の materialFragmentBody の trKeep と同じ transmissionOf を通し、gl-parity の water3dFlat で突き合わせる。
        let keep = match sample#metallicRoughness {
            case Some((_, rough)) if transmits => transmissionOf(rough, viewDot)
            case _                             => 1.0
        };
        if (glows) (r + Texture3d.srgbToLinearLut(lut, e#r) * intensity * keep, g + Texture3d.srgbToLinearLut(lut, e#g) * intensity * keep,
                    b + Texture3d.srgbToLinearLut(lut, e#b) * intensity * keep, sample#alpha)
        else (r, g, b, sample#alpha)

    /// 絶縁体の面が透かす割合 1 − F。F = F0 + (max(1 − roughness, F0) − F0) × (1 − n·v)^5（光の式の映り込みの Fresnel と同じ式・F0 は絶縁体の 4%）。
    pub def transmissionOf(roughness: Float64, viewDot: Float64): Float64 =
        let f0 = LightModel3d.Internal.dielectricF0();
        let om = 1.0 - viewDot;
        let om2 = om * om;
        1.0 - (f0 + (Float64.max(1.0 - roughness, f0) - f0) * (om2 * om2 * om))

    // ── 数の小物 ─────────────────────────────────────────
}
