// SoftRaster.Internal.TexturedPolygon — 絵を貼った多角形（PolygonRenderCmd#texture）を画素ごとに描く。SoftRaster の中身。
// ゲームからは呼ばない（SoftRaster の中身。ゲーム向けの関数は SoftRaster にある）。
pub mod SoftRaster.Internal.TexturedPolygon {
    import java.awt.image.BufferedImage
    use SoftRaster.{HdrCanvas, argbOfRgba, blendPixel, blendPixelF, forEachPixel, onceOutsideLoop, shadeAll}
    use SoftRaster.Internal.Blend.{polygonAabb}

    /// 三角形 1 つを、画素ごとの計算に要る数だけ位置で持つ形（record の欄を画素ごとに読まない）。
    // c の x, y・重みの係数 (b.y−c.y), (c.x−b.x), (c.y−a.y), (a.x−c.x)・行列式・頂点 a, b, c の u, v（6 個）・
    // design px での縦の範囲（上・下）
    enum TexTri {
        case TexTri(Float64, Float64, Float64, Float64, Float64, Float64, Float64, Vector[Float64], Float64, Float64)
    }

    /// 絵つきの多角形を 8bit の描き先へ描く。内外は画素中心で判定する（AA なし・GL の三角形と同じ硬い縁）。
    /// 重なった三角形は並びの順に全部混ぜる（GL も 1 枚ずつ描いて重ねる）。絵は双線形で標本し、端の外は端の色。
    /// 色は絵の色に p#color を掛け、濃さは絵の α に p#alpha を掛ける。tex が None（絵が読めない）なら描かない。
    pub def drawTexturedPolygon(image: BufferedImage, sf: Float64, design: Vec2.Vec2,
                                tex: Option[ShaderEval.TexData], maskTex: Option[ShaderEval.TexData],
                                p: GameEngine.PolygonRenderCmd): Unit \ IO = region rc {
        match tex {
            case None      => ()
            case Some(data) =>
                let dw = image.getWidth();
                let dh = image.getHeight();
                let (rx0, ry0, rx1, ry1) = DrawCmd.clipPixels({ scaleX = sf, scaleY = sf }, polygonAabb(design, p));
                let x0 = Int32.max(0i32, rx0);
                let y0 = Int32.max(0i32, ry0);
                let w = Int32.min(dw, rx1) - x0;
                let h = Int32.min(dh, ry1) - y0;
                let tris = compileTexTris(DrawCmd.texturedTriangles(p));
                if (List.isEmpty(tris) or w <= 0i32 or h <= 0i32) ()
                else {
                    let n = w * h;
                    let buf: Array[Int32, rc] = Array.empty(rc, n);
                    discard image.getRGB(x0, y0, w, h, buf, 0i32, w);
                    let rows = onceOutsideLoop(rc, rowBuckets(tris, sf, y0, h));
                    let texels = onceOutsideLoop(rc, (data#width, data#height, data#pixels));
                    let alphaOnly = onceOutsideLoop(rc, Option.exists(t -> t#alphaOnly, p#texture));
                    let maskInfo = onceOutsideLoop(rc, compileMask(p#texture |> Option.flatMap(t -> t#alphaMask), maskTex));
                    let tint = onceOutsideLoop(rc, (p#color#r, p#color#g, p#color#b, p#alpha));
                    let blend = onceOutsideLoop(rc, p#blend);
                    let designInv = onceOutsideLoop(rc, (if (design#x > 0.0) 1.0 / design#x else 0.0, if (design#y > 0.0) 1.0 / design#y else 0.0));
                    let dstPixels = Array.toVector(buf);
                    let pixelOf = i -> {
                        let px = Int32.remainder(i, w) + x0;
                        let py = i / w;
                        let x = (Int32.toFloat64(px) + 0.5) / sf;
                        let y = (Int32.toFloat64(py + y0) + 0.5) / sf;
                        Vector.get(py, rows) |> List.foldLeft((dst, tri) -> match uvAt(tri, x, y) {
                            case None         => dst
                            case Some((u, v)) =>
                                let (r, g, b, a0) = colorAt(texels, tint, alphaOnly, u, v);
                                let a = a0 * sampleMask(maskInfo, designInv, x, y);
                                if (a <= 0.0) dst else blendPixel(blend, argbOfRgba(r, g, b, a), dst)
                        }, Vector.get(i, dstPixels))
                    };
                    image.setRGB(x0, y0, w, h, shadeAll(n, pixelOf), 0i32, w)
                }
        }
    }

    /// drawTexturedPolygon の Rgba16Float 版（内外・標本・混ぜる順は同じ。色は 8bit に丸めずに混ぜる）。
    pub def drawTexturedPolygonHdr(canvas: HdrCanvas, sf: Float64, design: Vec2.Vec2,
                                   tex: Option[ShaderEval.TexData], maskTex: Option[ShaderEval.TexData],
                                   p: GameEngine.PolygonRenderCmd): Unit \ IO = region rc {
        match tex {
            case None       => ()
            case Some(data) =>
                let (rx0, ry0, rx1, ry1) = DrawCmd.clipPixels({ scaleX = sf, scaleY = sf }, polygonAabb(design, p));
                let x0 = Int32.max(0i32, rx0);
                let y0 = Int32.max(0i32, ry0);
                let w = Int32.min(canvas#width, rx1) - x0;
                let h = Int32.min(canvas#height, ry1) - y0;
                let tris = compileTexTris(DrawCmd.texturedTriangles(p));
                if (List.isEmpty(tris) or w <= 0i32 or h <= 0i32) ()
                else {
                    let rows = onceOutsideLoop(rc, rowBuckets(tris, sf, y0, h));
                    let texels = onceOutsideLoop(rc, (data#width, data#height, data#pixels));
                    let alphaOnly = onceOutsideLoop(rc, Option.exists(t -> t#alphaOnly, p#texture));
                    let maskInfo = onceOutsideLoop(rc, compileMask(p#texture |> Option.flatMap(t -> t#alphaMask), maskTex));
                    let tint = onceOutsideLoop(rc, (p#color#r, p#color#g, p#color#b, p#alpha));
                    let blend = onceOutsideLoop(rc, p#blend);
                    let designInv = onceOutsideLoop(rc, (if (design#x > 0.0) 1.0 / design#x else 0.0, if (design#y > 0.0) 1.0 / design#y else 0.0));
                    forEachPixel(w * h, j -> unsafe { Read[Global], Write[Global] } as IO {
                        let px = Int32.remainder(j, w) + x0;
                        let row = j / w;
                        let py = row + y0;
                        let x = (Int32.toFloat64(px) + 0.5) / sf;
                        let y = (Int32.toFloat64(py) + 0.5) / sf;
                        Vector.get(row, rows) |> List.forEach(tri -> match uvAt(tri, x, y) {
                            case None         => ()
                            case Some((u, v)) =>
                                let (r, g, b, a0) = colorAt(texels, tint, alphaOnly, u, v);
                                let a = a0 * sampleMask(maskInfo, designInv, x, y);
                                if (a <= 0.0) () else blendPixelF(blend, r, g, b, a, canvas#rgba, py * canvas#width + px)
                        })
                    })
                }
        }
    }

    def sampleChannel(w: Int32, h: Int32, pixels: Vector[Int32], shift: Int32, u: Float64, v: Float64): Float64 =
        ShaderEval.Internal.sampleTexAs(true, false, w, h, pixels, shift, u, v)

    /// uv の点の色 (r, g, b, α)。alphaOnly が真のときは絵の RGB を無視して α だけを多角形の色へ乗せる。
    def colorAt(texels: (Int32, Int32, Vector[Int32]), tint: (Float64, Float64, Float64, Float64),
                alphaOnly: Bool, u: Float64, v: Float64): (Float64, Float64, Float64, Float64) =
        let (w, h, pixels) = texels;
        let (tr, tg, tb, ta) = tint;
        let channel = shift -> sampleChannel(w, h, pixels, shift, u, v);
        let a = channel(24) * ta;
        if (alphaOnly) (tr, tg, tb, a)
        else (channel(16) * tr, channel(8) * tg, channel(0) * tb, a)

    enum CompiledMask {
        case NoMask
        case MaskData(Int32, Int32, Vector[Int32], Float64, Float64, Float64, Float64, Int32, Bool)
    }

    def compileMask(maskOpt: Option[DrawCmd.PolyAlphaMask], maskTexOpt: Option[ShaderEval.TexData]): CompiledMask =
        match (maskOpt, maskTexOpt) {
            case (Some(m), Some(d)) =>
                let shift = match m#channel {
                    case DrawCmd.MaskChannel.Red   => 16
                    case DrawCmd.MaskChannel.Green => 8
                    case DrawCmd.MaskChannel.Blue  => 0
                };
                let inv = m#mode == DrawCmd.MaskMode.Inverted;
                CompiledMask.MaskData(d#width, d#height, d#pixels,
                    m#uvRect#position#x, m#uvRect#position#y, m#uvRect#size#x, m#uvRect#size#y, shift, inv)
            case _ => CompiledMask.NoMask
        }

    def sampleMask(mask: CompiledMask, designInv: (Float64, Float64), x: Float64, y: Float64): Float64 =
        match mask {
            case CompiledMask.NoMask => 1.0
            case CompiledMask.MaskData(mw, mh, pixels, rx, ry, rw, rh, shift, inv) =>
                let (invW, invH) = designInv;
                let su = Num.clamp(0.0, 1.0, x * invW);
                let sv = Num.clamp(0.0, 1.0, y * invH);
                let halfU = if (mw > 0) 0.5 / Int32.toFloat64(mw) else 0.0;
                let halfV = if (mh > 0) 0.5 / Int32.toFloat64(mh) else 0.0;
                let u = Num.clamp(rx + halfU, rx + rw - halfU, rx + su * rw);
                let v = Num.clamp(ry + halfV, ry + rh - halfV, ry + sv * rh);
                let raw = sampleChannel(mw, mh, pixels, shift, u, v);
                if (inv) 1.0 - raw else raw
        }

    /// 行 0..h−1（描き先の y0 からの行）ごとに、その行の画素中心を縦に含みうる三角形の列（元の並びの順）。
    def rowBuckets(tris: List[TexTri], sf: Float64, y0: Int32, h: Int32): Vector[List[TexTri]] =
        let rowOf = (yDesign: Float64) -> Float64.floor(yDesign * sf - 0.5) |> Float64.tryToInt32 |> Option.getWithDefault(0);
        let spans = tris |> List.map(tri -> {
            let TexTri.TexTri(_, _, _, _, _, _, _, _, top, bottom) = tri;
            (Int32.max(0, rowOf(top) - y0), Int32.min(h - 1, rowOf(bottom) + 1 - y0), tri)
        });
        List.range(0, h) |> List.map(row ->
            spans |> List.filterMap(match (lo, hi, tri) -> if (row >= lo and row <= hi) Some(tri) else None))
            |> List.toVector

    /// つぶれた三角形（面積 ≈ 0）とみなす行列式の下限。0 割りを避けるためだけの値。
    def degenerateEps(): Float64 = 0.000000001

    /// 頂点と uv の三角形の列を TexTri の列へ組み直す（多角形ごとに 1 回）。つぶれた三角形はどの点も含まないので落とす。
    def compileTexTris(tris: List[((Vec2.Vec2, Vec2.Vec2), (Vec2.Vec2, Vec2.Vec2), (Vec2.Vec2, Vec2.Vec2))]): List[TexTri] =
        tris |> List.filterMap(tri -> {
            let ((a, ua), (b, ub), (c, uc)) = tri;
            let byCy = b#y - c#y;
            let cxBx = c#x - b#x;
            let cyAy = c#y - a#y;
            let axCx = a#x - c#x;
            let det = byCy * axCx + cxBx * (a#y - c#y);
            let top = Float64.min(a#y, Float64.min(b#y, c#y));
            let bottom = Float64.max(a#y, Float64.max(b#y, c#y));
            if (Float64.abs(det) < degenerateEps()) None
            else Some(TexTri.TexTri(c#x, c#y, byCy, cxBx, cyAy, axCx, det, Vector#{ua#x, ua#y, ub#x, ub#y, uc#x, uc#y}, top, bottom))
        })

    /// 点 (x, y) が三角形の中なら重みで混ぜた uv、外なら None。
    def uvAt(tri: TexTri, x: Float64, y: Float64): Option[(Float64, Float64)] =
        let TexTri.TexTri(cx, cy, byCy, cxBx, cyAy, axCx, det, uvs, _, _) = tri;
        let w0 = (byCy * (x - cx) + cxBx * (y - cy)) / det;
        let w1 = (cyAy * (x - cx) + axCx * (y - cy)) / det;
        let w2 = 1.0 - w0 - w1;
        if (w0 < 0.0 or w1 < 0.0 or w2 < 0.0) None
        else Some((w0 * Vector.get(0, uvs) + w1 * Vector.get(2, uvs) + w2 * Vector.get(4, uvs),
                   w0 * Vector.get(1, uvs) + w1 * Vector.get(3, uvs) + w2 * Vector.get(5, uvs)))
}
