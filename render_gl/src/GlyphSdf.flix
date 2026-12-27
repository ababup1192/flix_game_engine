// RenderGlyphSdf — 1 字の距離場を作る。起動時の焼き込みと、後から足す道が同じ物を通る。
//
// 直線と 2 次曲線だけの字は stb の stbtt_GetCodepointSDF。3 次曲線を含む字（CFF の .otf）は
// ここで作る: stb の距離場は 3 次曲線を読み飛ばし、輪郭が欠ける。
//
// 値の約束は stb と同じ: 縁 = onedge・1px の距離 = pixDist・内側が大きい・箱は字の箱の四方に padding。
mod RenderGlyphSdf {
    import java.util.Objects
    import java.nio.ByteBuffer
    import org.lwjgl.stb.STBTruetype
    import org.lwjgl.stb.STBTTFontinfo
    import org.lwjgl.stb.STBTTVertex
    import org.lwjgl.stb.STBTTVertex$Buffer
    import org.lwjgl.system.MemoryStack
    import org.lwjgl.system.MemoryUtil

    /// 曲線を直線に分ける時の、許すずれ（距離場の px）。
    def flatness(): Float64 = 0.05

    /// pixels が null なら形の無い字。使い終わったら release を呼ぶ。
    pub type alias Sdf = { pixels = ByteBuffer, w = Int32, h = Int32, xoff = Int32, yoff = Int32, release = Unit -> Unit \ IO }

    type alias Segment = (Float64, Float64, Float64, Float64)

    /// CFF の輪郭を持つ書体（先頭 4 バイトが "OTTO"）か。
    pub def isCff(fontBuffer: ByteBuffer): Bool \ IO =
        fontBuffer.capacity() >= 4 and fontBuffer.get(0) == 79i8 and fontBuffer.get(1) == 84i8
            and fontBuffer.get(2) == 84i8 and fontBuffer.get(3) == 79i8

    pub def ofCodepoint(info: STBTTFontinfo, cff: Bool,
                        request: { scale = Float32, codepoint = Int32, padding = Int32 }): Sdf \ IO =
        let segments = if (cff) cubicOutline(info, request#codepoint, Float32.toFloat64(request#scale)) else None;
        match segments {
            case Some(outline) => fromOutline(info, request, outline)
            case None          => fromStb(info, request)
        }

    def fromStb(info: STBTTFontinfo, request: { scale = Float32, codepoint = Int32, padding = Int32 }): Sdf \ IO =
        let stack = MemoryStack.stackPush();
        let wBuf = stack.mallocInt(1);
        let hBuf = stack.mallocInt(1);
        let xoffBuf = stack.mallocInt(1);
        let yoffBuf = stack.mallocInt(1);
        let pixels = STBTruetype.stbtt_GetCodepointSDF(info, request#scale, request#codepoint, request#padding,
            RenderFont.onedge(), RenderFont.pixDistOf(request#padding), wBuf, hBuf, xoffBuf, yoffBuf);
        let out = { pixels = pixels, w = wBuf.get(0), h = hBuf.get(0), xoff = xoffBuf.get(0), yoff = yoffBuf.get(0),
                    release = () -> if (Objects.isNull(pixels)) () else STBTruetype.stbtt_FreeSDF(pixels) };
        discard MemoryStack.stackPop();
        out

    /// 3 次曲線を含む字なら、輪郭を直線の列（距離場の px・y は下向き）にする。含まない字は None。
    def cubicOutline(info: STBTTFontinfo, cp: Int32, scale: Float64): Option[List[Segment]] \ IO =
        let vertices: STBTTVertex$Buffer = STBTruetype.stbtt_GetCodepointShape(info, cp);
        if (Objects.isNull(vertices)) None
        else {
            let count = vertices.limit();
            def hasCubic(i: Int32): Bool \ IO =
                if (i >= count) false
                else if (STBTTVertex.ntype(vertices.get(i).address()) == 4i8) true
                else hasCubic(i + 1);
            let out = if (hasCubic(0)) Some(flatten(vertices, 0, (0.0, 0.0), scale, Nil)) else None;
            // WhyNot: stbtt_FreeShape を呼ばない — 頂点が 0 個（空白の字）の Buffer を引数の検査で断る。
            STBTruetype.nstbtt_FreeShape(info.address(), vertices.address());
            out
        }

    def flatten(vertices: STBTTVertex$Buffer, i: Int32, start: (Float64, Float64), scale: Float64,
                done: List[Segment]): List[Segment] \ IO =
        if (i >= vertices.limit()) done
        else {
            let v = vertices.get(i);
            let at = (x, y) -> (Int16.toFloat64(x) * scale, Int16.toFloat64(y) * -scale);
            let to = at(v.x(), v.y());
            let kind = STBTTVertex.ntype(v.address());
            let added =
                if (kind == 2i8) segment(start, to) :: done
                else if (kind == 3i8) {
                    let c = at(v.cx(), v.cy());
                    let steps = stepsFor(bend(start, c, to) / 4.0);
                    curve(t -> mix(mix(start, c, t), mix(c, to, t), t), steps, start, done)
                } else if (kind == 4i8) {
                    let a = at(v.cx(), v.cy());
                    let b = at(v.cx1(), v.cy1());
                    let steps = stepsFor(0.75 * Float64.max(bend(start, a, b), bend(a, b, to)));
                    curve(t -> {
                        let ab = mix(a, b, t);
                        mix(mix(mix(start, a, t), ab, t), mix(ab, mix(b, to, t), t), t)
                    }, steps, start, done)
                } else done;
            flatten(vertices, i + 1, to, scale, added)
        }

    def segment(a: (Float64, Float64), b: (Float64, Float64)): Segment = (fst(a), snd(a), fst(b), snd(b))

    def mix(a: (Float64, Float64), b: (Float64, Float64), t: Float64): (Float64, Float64) =
        (fst(a) + (fst(b) - fst(a)) * t, snd(a) + (snd(b) - snd(a)) * t)

    /// 3 点が直線からどれだけ離れているか（p0 - 2·p1 + p2 の長さ）。
    def bend(p0: (Float64, Float64), p1: (Float64, Float64), p2: (Float64, Float64)): Float64 =
        let x = fst(p0) - 2.0 * fst(p1) + fst(p2);
        let y = snd(p0) - 2.0 * snd(p1) + snd(p2);
        Num.sqrt(x * x + y * y)

    def stepsFor(deviation: Float64): Int32 =
        Int32.max(1, Int32.min(64, ceilInt(Num.sqrt(deviation / flatness()))))

    def curve(pointAt: Float64 -> (Float64, Float64), steps: Int32, start: (Float64, Float64),
              done: List[Segment]): List[Segment] =
        def loop(k: Int32, last: (Float64, Float64), acc: List[Segment]): List[Segment] =
            if (k > steps) acc
            else {
                let next = pointAt(Int32.toFloat64(k) / Int32.toFloat64(steps));
                loop(k + 1, next, segment(last, next) :: acc)
            };
        loop(1, start, done)

    def floorInt(x: Float64): Int32 = Option.getWithDefault(0, Float64.tryToInt32(Float64.floor(x)))
    def ceilInt(x: Float64): Int32 = Option.getWithDefault(0, Float64.tryToInt32(Float64.ceil(x)))

    def fromOutline(info: STBTTFontinfo, request: { scale = Float32, codepoint = Int32, padding = Int32 },
                    outline: List[Segment]): Sdf \ IO =
        let stack = MemoryStack.stackPush();
        let x0Buf = stack.mallocInt(1);
        let y0Buf = stack.mallocInt(1);
        let x1Buf = stack.mallocInt(1);
        let y1Buf = stack.mallocInt(1);
        STBTruetype.stbtt_GetCodepointBitmapBox(info, request#codepoint, request#scale, request#scale,
                                                x0Buf, y0Buf, x1Buf, y1Buf);
        let (ix0, iy0, ix1, iy1) = (x0Buf.get(0), y0Buf.get(0), x1Buf.get(0), y1Buf.get(0));
        discard MemoryStack.stackPop();
        let padding = request#padding;
        if (ix0 == ix1 or iy0 == iy1) fromStb(info, request)
        else {
            let w = ix1 - ix0 + 2 * padding;
            let h = iy1 - iy0 + 2 * padding;
            let pixels = MemoryUtil.memAlloc(w * h);
            writeField(pixels, outline, { left = ix0 - padding, top = iy0 - padding, w = w, h = h }, padding);
            { pixels = pixels, w = w, h = h, xoff = ix0 - padding, yoff = iy0 - padding,
              release = () -> MemoryUtil.memFree(pixels) }
        }

    type alias Grid[r: Region] = { left = Float64, top = Float64, w = Int32, h = Int32, reach = Float64,
                                   squared = Array[Float64, r], turns = Array[Int32, r] }

    /// 画素の中心ごとに、輪郭までの距離と内外（非ゼロの巻き数）を書き込む。
    // WhyNot: 画素ごとに全部の辺を回らない — 値が振り切れる距離（padding + 2px）より遠い辺は結果を変えないので、
    // 辺ごとにその近くの画素だけを見る。
    def writeField(pixels: ByteBuffer, outline: List[Segment],
                   box: { left = Int32, top = Int32, w = Int32, h = Int32 }, padding: Int32): Unit \ IO = region rc {
        let reach = Int32.toFloat64(padding + 2);
        let grid = { left = Int32.toFloat64(box#left) + 0.5, top = Int32.toFloat64(box#top) + 0.5,
                     w = box#w, h = box#h, reach = reach,
                     squared = Array.repeat(rc, box#w * box#h, reach * reach),
                     turns = Array.repeat(rc, box#w * box#h, 0) };
        List.forEach(edge -> crossEdge(grid, edge), outline);
        nearTile(grid, outline, { x = 0, y = 0, w = box#w, h = box#h });
        fill(pixels, grid, padding, 0, 0)
    }

    def crossEdge(grid: Grid[r], edge: Segment): Unit \ {Read[r], Write[r]} =
        let (_, ay, _, by) = edge;
        let firstY = Int32.max(0, floorInt(Float64.min(ay, by) - grid#top));
        let lastY = Int32.min(grid#h - 1, ceilInt(Float64.max(ay, by) - grid#top));
        crossRows(grid, edge, lastY, firstY)

    /// 区画を 4 つに割りながら、中の画素の値を変え得る辺だけを残し、4×4 以下で画素を回す。
    // WhyNot: 辺ごとに届く画素を全部回さない — padding が広い書体では、1 本の辺が字のほぼ全部の画素に届く。
    def nearTile(grid: Grid[r], edges: List[Segment],
                 tile: { x = Int32, y = Int32, w = Int32, h = Int32 }): Unit \ {Read[r], Write[r]} =
        if (tile#w <= 0 or tile#h <= 0) ()
        else {
            let cx = grid#left + Int32.toFloat64(2 * tile#x + tile#w - 1) * 0.5;
            let cy = grid#top + Int32.toFloat64(2 * tile#y + tile#h - 1) * 0.5;
            let wide = Int32.toFloat64(tile#w - 1);
            let tall = Int32.toFloat64(tile#h - 1);
            let half = 0.5 * Num.sqrt(wide * wide + tall * tall);
            let measured = List.map(edge -> (squaredDistance(edge, cx, cy), edge), edges);
            let nearest = Num.sqrt(List.foldLeft((least, m) -> Float64.min(least, fst(m)), 1.0e18, measured));
            // 中の画素に効く辺は「最も近い辺 + 対角線」以内で、振り切れる距離より近い。0.001 は丸めの余裕。
            let limit = Float64.min(nearest + 2.0 * half, grid#reach + half) + 0.001;
            let kept = List.filterMap(m -> if (fst(m) <= limit * limit) Some(snd(m)) else None, measured);
            if (List.isEmpty(kept)) ()
            else if (tile#w <= 4 and tile#h <= 4) nearPixels(grid, kept, tile, 0)
            else {
                let w = (tile#w + 1) / 2;
                let h = (tile#h + 1) / 2;
                nearTile(grid, kept, { x = tile#x, y = tile#y, w = w, h = h });
                nearTile(grid, kept, { x = tile#x + w, y = tile#y, w = tile#w - w, h = h });
                nearTile(grid, kept, { x = tile#x, y = tile#y + h, w = w, h = tile#h - h });
                nearTile(grid, kept, { x = tile#x + w, y = tile#y + h, w = tile#w - w, h = tile#h - h })
            }
        }

    def nearPixels(grid: Grid[r], edges: List[Segment], tile: { x = Int32, y = Int32, w = Int32, h = Int32 },
                   i: Int32): Unit \ {Read[r], Write[r]} =
        if (i >= tile#w * tile#h) ()
        else {
            let x = tile#x + Int32.remainder(i, tile#w);
            let y = tile#y + i / tile#w;
            let sx = grid#left + Int32.toFloat64(x);
            let sy = grid#top + Int32.toFloat64(y);
            let k = y * grid#w + x;
            let least = List.foldLeft((d, edge) -> Float64.min(d, squaredDistance(edge, sx, sy)),
                                      Array.get(k, grid#squared), edges);
            Array.put(least, k, grid#squared);
            nearPixels(grid, edges, tile, i + 1)
        }

    def squaredDistance(edge: Segment, x: Float64, y: Float64): Float64 =
        let (ax, ay, bx, by) = edge;
        let dx = bx - ax;
        let dy = by - ay;
        let length = dx * dx + dy * dy;
        let px = x - ax;
        let py = y - ay;
        let t = if (length > 0.0) Float64.max(0.0, Float64.min(1.0, (px * dx + py * dy) / length)) else 0.0;
        let ex = px - dx * t;
        let ey = py - dy * t;
        ex * ex + ey * ey

    /// 行の中心が辺をまたぐなら、交点より右の画素の巻き数を変える印を置く。
    def crossRows(grid: Grid[r], edge: Segment, lastY: Int32, y: Int32): Unit \ {Read[r], Write[r]} =
        if (y > lastY) ()
        else {
            let (ax, ay, bx, by) = edge;
            let sy = grid#top + Int32.toFloat64(y);
            if ((ay <= sy and sy < by) or (by <= sy and sy < ay)) {
                let at = ax + (bx - ax) * (sy - ay) / (by - ay);
                let x = Int32.max(0, ceilInt(at - grid#left));
                if (x < grid#w) {
                    let k = y * grid#w + x;
                    Array.put(Array.get(k, grid#turns) + (if (by > ay) 1 else -1), k, grid#turns)
                } else ()
            } else ();
            crossRows(grid, edge, lastY, y + 1)
        }

    def fill(pixels: ByteBuffer, grid: Grid[r], padding: Int32, k: Int32, winding: Int32): Unit \ {IO, Read[r], Write[r]} =
        if (k >= grid#w * grid#h) ()
        else {
            let turned = (if (Int32.remainder(k, grid#w) == 0) 0 else winding) + Array.get(k, grid#turns);
            let distance = Num.sqrt(Array.get(k, grid#squared));
            let onedge = Int32.toFloat64(Int8.toInt32(RenderFont.onedge()));
            let pixDist = Float32.toFloat64(RenderFont.pixDistOf(padding));
            let value = onedge + pixDist * (if (turned != 0) distance else -distance);
            let level = floorInt(Float64.max(0.0, Float64.min(255.0, value)));
            let byte: Int8 = Option.getWithDefault(0i8, Int32.tryToInt8(if (level > 127) level - 256 else level));
            discard pixels.put(k, byte);
            fill(pixels, grid, padding, k + 1, turned)
        }
}
