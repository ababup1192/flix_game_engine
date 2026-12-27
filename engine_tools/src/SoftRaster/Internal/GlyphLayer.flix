// SoftRaster.Internal.GlyphLayer — 層（影・光・縁・色の段）を掛けた字 1 つを、字の輪郭から描く。SoftRaster の中身。
// ゲームからは呼ばない（SoftRaster の中身。ゲーム向けの関数は SoftRaster にある）。
// 値の並びは LayerStyle の row。GPU は字までの距離から濃さを出し、ここは輪郭を太らせた面を重ねるので、縁の画素は近い絵で、同じ値ではない。
pub mod SoftRaster.Internal.GlyphLayer {
    import java.awt.RenderingHints
    import java.lang.{Object => JObject}
    import java.awt.BasicStroke
    import java.awt.{Color => JColor}
    import java.awt.Font
    import java.awt.Graphics2D
    import java.awt.LinearGradientPaint
    import java.awt.Paint
    import java.awt.Shape
    import java.awt.font.GlyphVector
    import java.awt.geom.AffineTransform
    import java.awt.geom.Area
    import java.awt.geom.{Point2D$Double => Point2D}
    use SoftRaster.{FontCtx, awtColor, f32}
    use SoftRaster.Internal.Text.placedGlyphOf

    /// 層 1 枚ぶんの字を描く。at = 字の四角の左上（文字列の置き場所からの相対・row の単位）。
    pub def drawLayeredGlyph(g: Graphics2D, sf: Float64, fctx: FontCtx, d: DrawCmd.DrawableSpec,
                             frame: DrawCmd.GlyphFrame, at: Vec2.Vec2): Unit \ IO =
        match placedGlyphOf(sf, fctx, d) {
            case None        => ()
            case Some(glyph) =>
                let row = frame#row;
                // row の長さ 1.0 が出力の何 px か。
                let px = d#scale#x * fctx#atlas#textureSize / (d#uvScale#x * frame#pxPerUv) * sf;
                let outline = outlineOf(g, glyph#font, glyph#str, f32(glyph#x), f32(glyph#y));
                let steps = if (Vector.get(0, row) == LayerStyle.kindFill()) (outline, 1.0) :: Nil
                            else outerSteps(outline, row, px, frame#cut);
                let origin = { x = d#position#x * sf - at#x * px, y = d#position#y * sf - at#y * px };
                // WhyNot: 重ねる 1 段ずつへ step の濃さをそのまま塗らない — 下の段の上に重なって、内側ほど濃くなりすぎる。
                // 字をならさない指定の時、塗りと固い縁・影は縁を切って塗る。光とぼかしは指定に関わらずならす。
                let off: JObject = RenderingHints.VALUE_TEXT_ANTIALIAS_OFF;
                let isSolid = Vector.get(0, row) == LayerStyle.kindFill()
                    or (Vector.get(3, row) <= 0.5 and Vector.get(2, row) - Vector.get(1, row) <= 0.001);
                let shapes = g.getRenderingHint(RenderingHints.KEY_ANTIALIASING);
                if (isSolid and off.equals(g.getRenderingHint(RenderingHints.KEY_TEXT_ANTIALIASING)))
                    g.setRenderingHint(RenderingHints.KEY_ANTIALIASING, RenderingHints.VALUE_ANTIALIAS_OFF)
                else ();
                discard steps |> List.foldLeft((before, step) -> {
                    let (shape, coverage) = step;
                    let target = coverage * d#alpha;
                    g.setPaint(paintOf(frame, row, d#color, (target - before) / Float64.max(1.0 - before, 0.0001), origin, px));
                    g.fill(shape);
                    target
                }, 0.0);
                g.setRenderingHint(RenderingHints.KEY_ANTIALIASING, shapes)
        }

    def outlineOf(g: Graphics2D, font: Font, str: String, x: Float32, y: Float32): Area \ IO =
        let glyphs: GlyphVector = font.createGlyphVector(g.getFontRenderContext(), str);
        new Area(glyphs.getOutline(x, y))

    /// ぼかしを重ねる段の数。
    def softSteps(): Int32 = 6

    /// 外側の層の面と濃さ（薄く広い物から）。固い縁は 1 枚、ぼかしは softSteps 枚。上の層に隠れる所は抜く。
    def outerSteps(outline: Area, row: Vector[Float64], px: Float64, cut: Vec2.Vec2): List[(Area, Float64)] \ IO =
        let lo = Vector.get(1, row);
        let hi = Vector.get(2, row);
        let hole = grown(outline, 0.0 - Vector.get(4, row) * px);
        hole.transform(AffineTransform.getTranslateInstance(cut#x * px * -1.0, cut#y * px * -1.0));
        let ring = reach -> {
            let shape = grown(outline, reach * px);
            shape.subtract(hole);
            shape
        };
        if ((hi - lo) * px < 1.0) (ring(0.0 - (lo + hi) / 2.0), 1.0) :: Nil
        else List.range(0, softSteps()) |> List.map(i -> {
            let t = (Int32.toFloat64(i) + 0.5) / Int32.toFloat64(softSteps());
            let coverage = if (Vector.get(3, row) > 0.5) t * t else t * t * (3.0 - 2.0 * t);
            (ring(0.0 - (lo + (hi - lo) * t)), coverage)
        })

    /// shape を reach（出力 px）だけ外へ太らせた面。負は内側へ細らせる。
    def grown(shape: Area, reach: Float64): Area \ IO =
        let out = new Area(shape);
        if (Float64.abs(reach) > 0.01) {
            let pen = new BasicStroke(f32(2.0 * Float64.abs(reach)), BasicStroke.CAP_ROUND, BasicStroke.JOIN_ROUND);
            let edge = new Area(pen.createStrokedShape(shape));
            if (reach > 0.0) out.add(edge) else out.subtract(edge)
        } else ();
        out

    /// 塗る色。色の段は、向きの線の上の 2 点をつなぐ LinearGradientPaint（origin = 文字列の置き場所の出力 px）。
    def paintOf(frame: DrawCmd.GlyphFrame, row: Vector[Float64], color: Color, alpha: Float64, origin: Vec2.Vec2, px: Float64): Paint \ IO = region rc {
        let at = Float64.clampToInt32({min = 0}, {max = 64}, {nanValue = 0}, Vector.get(5, row)) * 4;
        if (at == 0) checked_cast(awtColor(color, f32(alpha)))
        else {
            let v = i -> Vector.get(at + i, row);
            let area = areaOf(frame, v);
            let dir = { x = v(0), y = v(1) };
            let span = Float64.max(0.0001, Float64.abs(dir#x) * area#size#x + Float64.abs(dir#y) * area#size#y);
            let mid = Vec2.add(area#position, Vec2.mul(area#size, 0.5));
            let end = side -> new Point2D(origin#x + (mid#x + dir#x * span * side) * px, origin#y + (mid#y + dir#y * span * side) * px);
            let count = Float64.clampToInt32({min = 2}, {max = LayerStyle.maxStops()}, {nanValue = 2}, v(3));
            let stops = List.range(0, count) |> List.map(i -> {
                let c = j -> v(16 + i * 4 + j);
                (v(8 + i), awtColor({ r = c(0) * color#r, g = c(1) * color#g, b = c(2) * color#b }, f32(c(3) * alpha)))
            }) |> increasing;
            checked_cast(new LinearGradientPaint(end(-0.5), end(0.5),
                List.toArray(rc, List.map(s -> f32(fst(s)), stops)), List.toArray(rc, List.map(snd, stops))))
        }
    }

    /// 色の段の 0〜1 を置く矩形（row の単位・文字列の置き場所から）。
    def areaOf(frame: DrawCmd.GlyphFrame, v: Int32 -> Float64): Rect2.Rect2 =
        let line = frame#line;
        let basis = v(2);
        if (basis < 0.5) line
        else if (basis < 1.5) { position = { x = line#position#x, y = frame#glyphTop }, size = { x = line#size#x, y = frame#glyphBottom - frame#glyphTop } }
        else if (basis < 2.5) frame#block
        else { position = { x = v(4), y = v(5) }, size = { x = v(6), y = v(7) } }

    /// 位置を必ず増えていく並びにする（同じ位置の 2 色は、わずかに離す）。
    // WhyNot: そのまま渡さない — LinearGradientPaint は同じ位置が続くと例外で落ちる。
    def increasing(stops: List[(Float64, JColor)]): List[(Float64, JColor)] =
        let (_, out) = stops |> List.foldLeft((acc, stop) -> {
            let (last, done) = acc;
            let (position, color) = stop;
            let next = Float64.min(1.0, Float64.max(position, last + 0.0001));
            if (next <= last) (last, done) else (next, (next, color) :: done)
        }, (-0.0001, Nil));
        List.reverse(out)
}
