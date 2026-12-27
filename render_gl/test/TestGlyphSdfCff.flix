// 3 次曲線の輪郭を持つ書体（CFF の .otf）でも、字の距離場が輪郭どおりになる事。
// 書体はライセンスの分からない物を置かないために、試験の中で組み立てる。
mod TestGlyphSdfCff {
    import java.util.ArrayList
    import java.io.ByteArrayOutputStream
    import java.io.File
    import java.lang.System
    import java.lang.ref.Reference
    import java.nio.ByteBuffer
    import java.nio.file.Files
    import java.nio.file.Paths
    import org.lwjgl.BufferUtils
    import org.lwjgl.stb.STBTruetype
    import org.lwjgl.stb.STBTTFontinfo
    import org.lwjgl.system.MemoryStack

    def u8(v: Int32): List[Int32] = v :: Nil
    def u16(v: Int32): List[Int32] = Int32.bitwiseAnd(Int32.rightShift(v, 8), 255) :: Int32.bitwiseAnd(v, 255) :: Nil
    def u32(v: Int32): List[Int32] = List.append(u16(Int32.rightShift(v, 16)), u16(Int32.bitwiseAnd(v, 65535)))
    def zeros(n: Int32): List[Int32] = List.repeat(n, 0)
    def cat(xs: List[List[Int32]]): List[Int32] = List.flatten(xs)

    /// Type 2 の charstring: 数（28 = 16bit の整数）の列と、その後ろの演算子。
    def op(args: List[Int32], code: Int32): List[Int32] =
        List.append(List.flatMap(a -> 28 :: u16(Int32.bitwiseAnd(a, 65535)), args), u8(code))

    def rmoveto(x: Int32, y: Int32): List[Int32] = op(x :: y :: Nil, 21)
    def rlineto(x: Int32, y: Int32): List[Int32] = op(x :: y :: Nil, 5)
    def curve(a: (Int32, Int32), b: (Int32, Int32), c: (Int32, Int32)): List[Int32] =
        op(fst(a) :: snd(a) :: fst(b) :: snd(b) :: fst(c) :: snd(c) :: Nil, 8)

    /// 'A' = 中心 (500, 300)・外の半径 300・内の半径 120 の輪（3 次曲線 8 本）。
    def ring(): List[Int32] = cat(
        rmoveto(800, 300) ::
        curve((0, 166), (-134, 134), (-166, 0)) :: curve((-166, 0), (-134, -134), (0, -166)) ::
        curve((0, -166), (134, -134), (166, 0)) :: curve((166, 0), (134, 134), (0, 166)) ::
        rmoveto(-180, 0) ::
        curve((0, -66), (-54, -54), (-66, 0)) :: curve((-66, 0), (-54, 54), (0, 66)) ::
        curve((0, 66), (54, 54), (66, 0)) :: curve((66, 0), (54, -54), (0, -66)) ::
        u8(14) :: Nil)

    /// 'B' = 直線だけの四角。
    def square(): List[Int32] =
        cat(rmoveto(100, 0) :: rlineto(500, 0) :: rlineto(0, 700) :: rlineto(-500, 0) :: u8(14) :: Nil)

    /// 'C' = 同じ向きに回る四角 2 つが重なった形。3 次曲線の道を通すために、下の辺を曲線（直線と同じ形）で描く。
    def overlapped(): List[Int32] = cat(
        rmoveto(100, 0) :: curve((100, 0), (100, 0), (100, 0)) :: rlineto(100, 0) :: rlineto(0, 400) ::
        rlineto(-400, 0) :: rmoveto(200, -200) :: rlineto(400, 0) :: rlineto(0, 400) :: rlineto(-400, 0) :: u8(14) :: Nil)

    def cffTable(): List[Int32] =
        let glyphs = u8(14) :: ring() :: square() :: u8(14) :: overlapped() :: Nil;
        let offsets = List.scanLeft((acc, g) -> acc + List.length(g), 1, glyphs);
        let charStrings = cat(u16(5) :: u8(2) :: List.flatMap(u16, offsets) :: List.flatten(glyphs) :: Nil);
        let header = 1 :: 0 :: 4 :: 1 :: Nil;
        let nameIndex = cat(u16(1) :: u8(1) :: u8(1) :: u8(2) :: u8(84) :: Nil);
        // CharStrings の位置 = header 4 + name 6 + top dict 11 + string 2 + gsubr 2。
        let topIndex = cat(u16(1) :: u8(1) :: u8(1) :: u8(7) :: u8(29) :: u32(25) :: u8(17) :: Nil);
        cat(header :: nameIndex :: topIndex :: u16(0) :: u16(0) :: charStrings :: Nil)

    def cmapTable(): List[Int32] =
        let ids = List.range(32, 68) |> List.flatMap(cp ->
            u16(if (cp == 32) 3 else if (cp == 65) 1 else if (cp == 66) 2 else if (cp == 67) 4 else 0));
        cat(u16(0) :: u16(1) :: u16(3) :: u16(1) :: u32(12) ::
            u16(6) :: u16(10 + List.length(ids)) :: u16(0) :: u16(32) :: u16(36) :: ids :: Nil)

    def otf(): List[Int32] =
        let head = cat(zeros(18) :: u16(1000) :: zeros(34) :: Nil);
        let hhea = cat(zeros(4) :: u16(800) :: u16(65336) :: zeros(26) :: u16(5) :: Nil);
        let hmtx = List.range(0, 5) |> List.flatMap(_ -> cat(u16(900) :: u16(0) :: Nil));
        let maxp = cat(u32(20480) :: u16(5) :: Nil);
        let tables = (67 :: 70 :: 70 :: 32 :: Nil, cffTable()) :: (99 :: 109 :: 97 :: 112 :: Nil, cmapTable()) ::
            (104 :: 101 :: 97 :: 100 :: Nil, head) :: (104 :: 104 :: 101 :: 97 :: Nil, hhea) ::
            (104 :: 109 :: 116 :: 120 :: Nil, hmtx) :: (109 :: 97 :: 120 :: 112 :: Nil, maxp) :: Nil;
        let padded = List.map(t -> (fst(t), snd(t), List.append(snd(t), zeros(Int32.remainder(4 - Int32.remainder(List.length(snd(t)), 4), 4)))), tables);
        let (_, records) = List.foldLeft((acc, t) -> {
            let (at, done) = acc;
            let (name, body, full) = t;
            (at + List.length(full), cat(done :: name :: u32(0) :: u32(at) :: u32(List.length(body)) :: Nil))
        }, (12 + 16 * 6, Nil), padded);
        cat((79 :: 84 :: 84 :: 79 :: Nil) :: u16(6) :: zeros(6) :: records :: List.flatMap(match (_, _, full) -> full, padded) :: Nil)

    def toBytes(xs: List[Int32]): Array[Int8, Global] \ IO = unsafe { Read[Global], Write[Global] } as IO {
        let out = new ByteArrayOutputStream();
        List.forEach(v -> out.write(v), xs);
        out.toByteArray()
    }

    def makeOtf(): (String, Array[Int8, Global]) \ IO =
        let path = "${System.getProperty("java.io.tmpdir")}/flix_ge_cff_${System.nanoTime()}.otf";
        let bytes = toBytes(otf());
        discard Files.write(Paths.get(path), bytes);
        (path, bytes)

    def entryOf(path: String): RenderAsset.FontEntry =
        { name = "cff", path = path, fontSize = 28.0, effectRange = None, antialias = true }

    def bake(path: String, bytes: Array[Int8, Global], cps: Set[Int32]): RenderFont.BakedFont \ IO =
        RenderFont.bakeFontCpu(entryOf(path), bytes, Some(cps), (_, _) -> checked_ecast(()))

    type alias Cell = { w = Int32, h = Int32, x = Int32, y = Int32, pixels = Vector[Int32] }

    def toInt(x: Float64): Int32 = Option.getWithDefault(0, Float64.tryToInt32(Float64.floor(x + 0.5)))

    /// 1 字の距離場（0..255）と、字の原点から見た左上の画素。
    def cellOf(font: RenderFont.BakedFont, cp: Int32): Cell \ IO =
        match Map.get(cp, font#atlas#glyphs) {
            case None    => bug!("字 ${cp} がアトラスに無い")
            case Some(g) =>
                let side = font#side;
                let sideF = Int32.toFloat64(side);
                let px = toInt(g#s0 * sideF);
                let py = toInt(g#t0 * sideF);
                let w = toInt((g#s1 - g#s0) * sideF);
                let h = toInt((g#t1 - g#t0) * sideF);
                let pixels = List.range(0, h) |> List.flatMap(j -> List.range(0, w) |> List.map(i ->
                    Int32.bitwiseAnd(Int8.toInt32(font#pixels.get((py + j) * side + px + i)), 255)));
                { w = w, h = h, x = toInt(g#xOff * 3.0), y = toInt(g#yOff * 3.0), pixels = List.toVector(pixels) }
        }

    def infoOf(bytes: Array[Int8, Global]): (STBTTFontinfo, ByteBuffer, Float32) \ IO =
        let buf = BufferUtils.createByteBuffer(Array.length(bytes));
        discard buf.put(bytes);
        discard buf.flip();
        let info = STBTTFontinfo.malloc();
        discard STBTruetype.stbtt_InitFont(info, buf);
        let em = STBTruetype.stbtt_ScaleForMappingEmToPixels(info, RenderUtil.f32(28.0));
        (info, buf, RenderUtil.f32(Float32.toFloat64(em) * RenderFont.oversample()))

    /// 'A' の距離場は、輪の式から出した値と合う（平均の差 1 以下・最大 3 以下。128 段で距離 5px。実測は 0.45 と 2.03）。
    @Test
    def testRingFieldFollowsTheCubicOutline(): Unit \ IO + Assert =
        let (path, bytes) = makeOtf();
        let cell = cellOf(bake(path, bytes, Set#{65}), 65);
        discard new File(path).delete();
        let scale = 0.084;
        let perPx = 127.0 / 5.0;
        let diffs = List.drop(1, List.range(0, cell#h) |> List.flatMap(j -> List.range(0, cell#w) |> List.map(i -> {
            let dx = Int32.toFloat64(cell#x + i) + 0.5 - 500.0 * scale;
            let dy = Int32.toFloat64(cell#y + j) + 0.5 + 300.0 * scale;
            let r = Num.sqrt(dx * dx + dy * dy);
            let d = Float64.min(300.0 * scale - r, r - 120.0 * scale);
            let want = Float64.max(0.0, Float64.min(255.0, 127.0 + perPx * d));
            Float64.abs(Int32.toFloat64(Vector.get(j * cell#w + i, cell#pixels)) - want)
        })));
        let mean = List.foldLeft((a, d) -> a + d, 0.0, diffs) / Int32.toFloat64(Int32.max(1, List.length(diffs)));
        let worst = List.foldLeft(Float64.max, 0.0, diffs);
        println("[cff-sdf] 輪 ${cell#w}x${cell#h} 差 平均 ${mean} 最大 ${worst}");
        Assert.assertTrue(mean <= 1.0 and worst <= 3.0)

    /// 'A' の距離場の内外は、同じ字を塗りの絵で描いた内外と合う。
    @Test
    def testRingFieldAgreesWithTheFilledBitmap(): Unit \ IO + Assert =
        let (path, bytes) = makeOtf();
        let cell = cellOf(bake(path, bytes, Set#{65}), 65);
        discard new File(path).delete();
        let (info, held, scale) = infoOf(bytes);
        let stack = MemoryStack.stackPush();
        let wBuf = stack.mallocInt(1);
        let hBuf = stack.mallocInt(1);
        let xBuf = stack.mallocInt(1);
        let yBuf = stack.mallocInt(1);
        let bitmap = STBTruetype.stbtt_GetCodepointBitmap(info, scale, scale, 65, wBuf, hBuf, xBuf, yBuf);
        let w = wBuf.get(0);
        let h = hBuf.get(0);
        let pad = RenderFont.padding();
        let wrong = List.range(0, h) |> List.flatMap(j -> List.range(0, w) |> List.map(i -> {
            let cover = Int32.bitwiseAnd(Int8.toInt32(bitmap.get(j * w + i)), 255);
            let field = Vector.get((j + pad) * cell#w + i + pad, cell#pixels);
            if ((cover >= 250 and field < 127) or (cover <= 5 and field > 127)) 1 else 0
        })) |> List.sum;
        discard MemoryStack.stackPop();
        STBTruetype.stbtt_FreeBitmap(bitmap);
        info.free();
        Reference.reachabilityFence(held);
        Assert.assertEq(expected = 0, wrong)

    /// 直線だけの 'B' は stb の距離場と 1 バイトも違わない。
    @Test
    def testLineOnlyGlyphKeepsStbBytes(): Unit \ IO + Assert =
        let (path, bytes) = makeOtf();
        let cell = cellOf(bake(path, bytes, Set#{32, 65, 66}), 66);
        discard new File(path).delete();
        let (info, held, scale) = infoOf(bytes);
        let stack = MemoryStack.stackPush();
        let wBuf = stack.mallocInt(1);
        let hBuf = stack.mallocInt(1);
        let xBuf = stack.mallocInt(1);
        let yBuf = stack.mallocInt(1);
        let sdf = STBTruetype.stbtt_GetCodepointSDF(info, scale, 66, RenderFont.padding(), RenderFont.onedge(),
            RenderFont.pixDistOf(RenderFont.padding()), wBuf, hBuf, xBuf, yBuf);
        let direct = List.range(0, wBuf.get(0) * hBuf.get(0)) |> List.map(k -> Int32.bitwiseAnd(Int8.toInt32(sdf.get(k)), 255));
        STBTruetype.stbtt_FreeSDF(sdf);
        discard MemoryStack.stackPop();
        info.free();
        Reference.reachabilityFence(held);
        Assert.assertEq(expected = direct, Vector.toList(cell#pixels))

    /// 実行中に足した .otf の字は、起動時に生成した字と同じ画素。
    @Test
    def testGrownCffGlyphMatchesStartupBake(): Unit \ IO + Assert = unsafe { Read[Global], Write[Global] } as IO {
        let (path, bytes) = makeOtf();
        let startup = cellOf(bake(path, bytes, Set#{65, 66}), 65);
        let partial = bake(path, bytes, Set#{66});
        let table = RenderGlyphGrow.newTable();
        RenderGlyphGrow.register(table, partial#atlas, { path = path, texId = 0, effectRange = None });
        let grown = BufferUtils.createByteBuffer(65536);
        let writer = { begin = _ -> checked_ecast(()), put = (_, _, _, _, pixels) -> { discard grown.put(pixels.duplicate()) },
            finish = () -> checked_ecast(()) };
        discard RenderGlyphGrow.ensureWith(writer, table, partial#atlas, Set#{65});
        discard new File(path).delete();
        // WhyNot: 左上の 1 画素は比べない — アトラス全体の (0, 0) は余白の幅の印で上書きされる。
        Assert.assertEq(expected = List.drop(1, Vector.toList(startup#pixels)),
            List.range(1, grown.position()) |> List.map(k -> Int32.bitwiseAnd(Int8.toInt32(grown.get(k)), 255)))
    }

    /// 同じ向きに重なった輪郭の中は、重なりも含めて全部が内側（穴が開かない）。
    @Test
    def testOverlappingContoursLeaveNoHole(): Unit \ IO + Assert =
        let (path, bytes) = makeOtf();
        let cell = cellOf(bake(path, bytes, Set#{32, 67}), 67);
        discard new File(path).delete();
        let scale = 0.084;
        let inSquare = (x, y, left, bottom) ->
            x > left * scale and x < (left + 400.0) * scale and -y > bottom * scale and -y < (bottom + 400.0) * scale;
        let holes = List.range(0, cell#h) |> List.flatMap(j -> List.range(0, cell#w) |> List.map(i -> {
            let x = Int32.toFloat64(cell#x + i) + 0.5;
            let y = Int32.toFloat64(cell#y + j) + 0.5;
            let inside = inSquare(x, y, 100.0, 0.0) or inSquare(x, y, 300.0, 200.0);
            if (inside and Vector.get(j * cell#w + i, cell#pixels) < 127) 1 else 0
        })) |> List.sum;
        Assert.assertEq(expected = 0, holes)

    /// 取っておく名前（生成した .fontatlas の .key も）は、今の bakeVersion で終わる。
    @Test
    def testCacheKeysCarryTheBakeVersion(): Unit \ IO + Assert =
        let (path, bytes) = makeOtf();
        discard new File(path).delete();
        let ends = key -> String.endsWith({ suffix = "_${RenderFont.bakeVersion()}" }, key);
        Assert.assertEq(expected = (true, true), (
            ends(RenderFontCache.keyOf(bytes, entryOf(path), None)),
            ends(RenderFontCache.bakedKeyOf(bytes, entryOf(path)))))

    /// 外側の幅が広い字でも、左上の 2 画素（余白の値と書体の印）の行と、その下の 1 行はどの字の枠にも入らない。枠の角に点が出ない。
    @Test
    def testWideRangeGlyphCellsStartBelowTheTopRow(): Unit \ IO + Assert =
        let (path, bytes) = makeOtf();
        let font = RenderFont.bakeFontCpu({ effectRange = Some(0.5) | entryOf(path) }, bytes, Some(Set#{65, 66, 67}), (_, _) -> checked_ecast(()));
        discard new File(path).delete();
        let side = Int32.toFloat64(font#side);
        let tops = font#atlas#glyphs |> Map.valuesOf |> List.map(gm -> gm#t0 * side);
        let corners = List.map(cp -> List.head(Vector.toList(cellOf(font, cp)#pixels)), 65 :: 66 :: 67 :: Nil);
        Assert.assertEq(expected = (true, Some(0) :: Some(0) :: Some(0) :: Nil), (List.forAll(t -> t >= 2.0, tops), corners))

    /// 実行中に足す字は、ならさない書体の印がある行と、その下の 1 行へは書かない。
    @Test
    def testGrownGlyphsStayBelowTheTopRow(): Unit \ IO + Assert = unsafe { Read[Global], Write[Global] } as IO {
        let (path, bytes) = makeOtf();
        let partial = bake(path, bytes, Set#{32});
        let table = RenderGlyphGrow.newTable();
        RenderGlyphGrow.register(table, partial#atlas, { path = path, texId = 0, effectRange = None });
        let rows = new ArrayList();
        let writer = { begin = _ -> checked_ecast(()), put = (_, y, _, _, _) -> { discard rows.add(y) },
            finish = () -> checked_ecast(()) };
        discard RenderGlyphGrow.ensureWith(writer, table, partial#atlas, Set#{65, 66, 67});
        discard new File(path).delete();
        Assert.assertEq(expected = (3i32, true), (rows.size(), List.forAll(i -> "${rows.get(i)}" != "0" and "${rows.get(i)}" != "1", List.range(0, rows.size()))))
    }
}
