// FontMetrics の確かめ。実物の TTF の期待値は hmtx・hhea を別に読み取った値。
// 数字の幅がそろわないフォントや壊れた中身は、テストの中で組んだ小さな TTF で確かめる。

mod TestFontMetrics {

    def pixel(): String = "../render_gl/test/assets/fonts/PixelMplus10-Regular.ttf"
    def xolonium(): String = "../engine_tools/test/assets/Xolonium-Regular.ttf"
    def kaisei(): String = "../render_gl/test/assets/fonts/KaiseiTokumin-Regular.ttf"

    def readFont(path: String): FontMetrics.FontMetrics \ IO =
        match (run { FontMetrics.load(path) } with Fs.FileRead.runWithIO) {
            case Ok(m) => m
            case Err(e) => bug!(e)
        }

    def be16(v: Int32): List[Int32] = Int32.modulo(v, 65536) / 256 :: Int32.modulo(v, 256) :: Nil

    def be32(v: Int32): List[Int32] = List.append(be16(v / 65536), be16(v))

    def toBytes(values: List[Int32]): Vector[Int8] =
        values |> List.map(v -> Option.getWithDefault(0i8, Int32.tryToInt8(if (v > 127) v - 256 else v))) |> List.toVector

    /// 字の番号 0..4 の送りが 500, 300, 100, 600, 1000 の TTF。cmap は渡した部分表 1 つ。
    def tinyFont(format: Int32, subtable: List[Int32]): Vector[Int8] =
        let head = List.append(List.repeat(18, 0), List.append(be16(1000), List.repeat(34, 0)));
        let hhea = List.flatten(List.repeat(4, 0) :: be16(800) :: be16(-200) :: be16(90) :: List.repeat(24, 0) :: be16(5) :: Nil);
        let hmtx = (500 :: 300 :: 100 :: 600 :: 1000 :: Nil) |> List.flatMap(a -> List.append(be16(a), be16(0)));
        let cmap = List.flatten(be16(0) :: be16(1) :: be16(3) :: be16(if (format == 12) 10 else 1) :: be32(12) :: subtable :: Nil);
        let tables = (0x68656164, head) :: (0x68686561, hhea) :: (0x686d7478, hmtx) :: (0x636d6170, cmap) :: Nil;
        let start = 12 + 16 * List.length(tables);
        let (directory, _) = List.foldLeft((acc, table) -> {
            let (out, at) = acc;
            let (name, body) = table;
            let entry = List.flatten(be32(name) :: be32(0) :: be32(at) :: be32(List.length(body)) :: Nil);
            (List.append(out, entry), at + List.length(body))
        }, (Nil, start), tables);
        let header = List.flatten(be32(0x00010000) :: be16(List.length(tables)) :: List.repeat(6, 0) :: directory :: Nil);
        toBytes(List.append(header, List.flatMap(snd, tables)))

    /// format 12: "0" "1" が 1, 2 番、"A" が 3 番、U+20BB7 が 4 番。
    def groups(): List[Int32] =
        List.flatten(be16(12) :: be16(0) :: be32(52) :: be32(0) :: be32(3)
            :: be32(0x30) :: be32(0x31) :: be32(1)
            :: be32(0x41) :: be32(0x41) :: be32(3)
            :: be32(0x20bb7) :: be32(0x20bb7) :: be32(4) :: Nil)

    /// format 4: "0" "1" が 1, 2 番（delta）、"A" が 3 番（字の番号の並びを引く）。
    def segments(): List[Int32] =
        List.flatten(be16(4) :: be16(42) :: be16(0) :: be16(6) :: List.repeat(6, 0)
            :: be16(0x31) :: be16(0x41) :: be16(0xffff) :: be16(0)
            :: be16(0x30) :: be16(0x41) :: be16(0xffff)
            :: be16(1 - 0x30) :: be16(0) :: be16(1)
            :: be16(0) :: be16(4) :: be16(0)
            :: be16(3) :: Nil)

    def parsed(bytes: Vector[Int8]): FontMetrics.FontMetrics = match FontMetrics.parse(bytes) {
        case Ok(m) => m
        case Err(e) => bug!(e)
    }

    def tiny(): FontMetrics.FontMetrics = parsed(tinyFont(12, groups()))

    /// encode した物を decode して、もう 1 度 encode する。
    def roundTrip(m: FontMetrics.FontMetrics): Vector[Int8] = match FontMetrics.decode(FontMetrics.encode(m)) {
        case Ok(back) => FontMetrics.encode(back)
        case Err(e) => bug!(e)
    }

    @Test
    def testPixelMplusAdvances(): Unit \ {Assert, IO} =
        let m = readFont(pixel());
        Assert.assertEq(expected = 5.0 :: 5.0 :: 10.0 :: 10.0 :: Nil,
            List.map(c -> FontMetrics.widthOf(c, 10.0, m), "A" :: "i" :: "漢" :: "あ" :: Nil))

    @Test
    def testProportionalAdvances(): Unit \ {Assert, IO} =
        let m = readFont(xolonium());
        Assert.assertEq(expected = 800.0 :: 260.0 :: 1160.0 :: 320.0 :: Nil,
            List.map(c -> FontMetrics.widthOf(c, 1000.0, m), "A" :: "i" :: "W" :: " " :: Nil))

    @Test
    def testMinchoAdvances(): Unit \ {Assert, IO} =
        let m = readFont(kaisei());
        Assert.assertEq(expected = 774.0 :: 344.0 :: 590.0 :: 1000.0 :: Nil,
            List.map(c -> FontMetrics.widthOf(c, 1000.0, m), "A" :: "i" :: "8" :: "漢" :: Nil))

    @Test
    def testVerticalKeepsDescentNegative(): Unit \ {Assert, IO} =
        let v = FontMetrics.verticalOf(100.0, readFont(xolonium()));
        Assert.assertEq(expected = (93.0, -27.0, 0.0), (v#ascent, v#descent, v#lineGap))

    @Test
    def testMissingGlyphIsOneEm(): Unit \ Assert =
        Assert.assertEq(expected = 40.0, FontMetrics.widthOf("zz", 20.0, tiny()))

    @Test
    def testMissingGlyphIsReported(): Unit \ Assert =
        Assert.assertEq(expected = (true, false), (FontMetrics.hasGlyph(0x41, tiny()), FontMetrics.hasGlyph(0x7a, tiny())))

    @Test
    def testSurrogatePairIsOneCharacter(): Unit \ Assert =
        Assert.assertEq(expected = 1000.0, FontMetrics.widthOf("\uD842\uDFB7", 1000.0, tiny()))

    @Test
    def testFormat4Advances(): Unit \ Assert =
        let m = parsed(tinyFont(4, segments()));
        Assert.assertEq(expected = 300.0 :: 100.0 :: 600.0 :: 1000.0 :: Nil,
            List.map(c -> FontMetrics.widthOf(c, 1000.0, m), "0" :: "1" :: "A" :: "B" :: Nil))

    @Test
    def testTabularDigitsUseWidestDigit(): Unit \ Assert =
        Assert.assertEq(expected = 1200.0, FontMetrics.tabularWidthOf("10A", 1000.0, tiny()))

    @Test
    def testProportionalWidthKeepsNarrowDigit(): Unit \ Assert =
        Assert.assertEq(expected = 1000.0, FontMetrics.widthOf("10A", 1000.0, tiny()))

    /// 細い数字は幅の中央に置き、次の字は広い数字の幅だけ先から始まる。
    @Test
    def testTabularPlacementsCenterNarrowDigit(): Unit \ Assert =
        let placed = FontMetrics.tabularPlacementsOf("1A", 1000.0, tiny());
        Assert.assertEq(expected = ("1", 100.0, 300.0) :: ("A", 300.0, 600.0) :: Nil,
            List.map(p -> (p#text, p#x, p#advance), placed))

    @Test
    def testFixedEm(): Unit \ Assert =
        Assert.assertEq(expected = (30.0, true),
            (FontMetrics.widthOf("a1漢", 10.0, FontMetrics.fixedEm()), FontMetrics.hasGlyph(0x6f22, FontMetrics.fixedEm())))

    @Test
    def testRoundTripRealFont(): Unit \ {Assert, IO} =
        let m = readFont(kaisei());
        Assert.assertEq(expected = FontMetrics.encode(m), roundTrip(m))

    /// 読み戻した表は、指紋（全ての送りと上下の高さから作る）が同じ。
    @Test
    def testDecodedFingerprintMatches(): Unit \ {Assert, IO} =
        let m = readFont(xolonium());
        let back = FontMetrics.decode(FontMetrics.encode(m));
        Assert.assertEq(expected = Ok(FontMetrics.fingerprintOf(m)), Result.map(FontMetrics.fingerprintOf, back))

    @Test
    def testRoundTripSupplementary(): Unit \ Assert =
        let back = FontMetrics.decode(FontMetrics.encode(tiny()));
        Assert.assertEq(expected = Ok(FontMetrics.fingerprintOf(tiny())), Result.map(FontMetrics.fingerprintOf, back))

    @Test
    def testRoundTripFixedEm(): Unit \ Assert =
        Assert.assertEq(expected = FontMetrics.encode(FontMetrics.fixedEm()), roundTrip(FontMetrics.fixedEm()))

    @Test
    def testFingerprintDiffersBetweenFonts(): Unit \ Assert =
        Assert.assertEq(expected = false, FontMetrics.fingerprintOf(tiny()) == FontMetrics.fingerprintOf(FontMetrics.fixedEm()))

    /// どこで切れた TTF も Err になる（止まらない）。
    @Test
    def testTruncatedFontIsErr(): Unit \ Assert =
        let whole = tinyFont(12, groups());
        let accepted = List.range(0, Vector.length(whole)) |> List.filter(n -> Result.isOk(FontMetrics.parse(Vector.range(0, n) |> Vector.map(i -> Vector.get(i, whole)))));
        Assert.assertEq(expected = (Nil: List[Int32]), accepted)

    @Test
    def testTruncatedFormat4IsErr(): Unit \ Assert =
        let whole = tinyFont(4, segments());
        let accepted = List.range(0, Vector.length(whole)) |> List.filter(n -> Result.isOk(FontMetrics.parse(Vector.range(0, n) |> Vector.map(i -> Vector.get(i, whole)))));
        Assert.assertEq(expected = (Nil: List[Int32]), accepted)

    @Test
    def testTruncatedBakedIsErr(): Unit \ Assert =
        let whole = FontMetrics.encode(tiny());
        let accepted = List.range(0, Vector.length(whole)) |> List.filter(n -> Result.isOk(FontMetrics.decode(Vector.range(0, n) |> Vector.map(i -> Vector.get(i, whole)))));
        Assert.assertEq(expected = (Nil: List[Int32]), accepted)

    @Test
    def testMissingFileIsErr(): Unit \ {Assert, IO} =
        let loaded = run { FontMetrics.load("test/assets/no-such-font.ttf") } with Fs.FileRead.runWithIO;
        Assert.assertEq(expected = true, Result.isErr(loaded))

    @Test
    def testLoadBakedReadsEncodedFile(): Unit \ {Assert, IO} =
        let bytes = FontMetrics.encode(tiny());
        let loaded = run { FontMetrics.loadBaked("tiny.fontmetrics") } with handler Fs.FileRead {
            def read(_, k)      = k(Ok(""))
            def readLines(_, k) = k(Ok(Nil))
            def readBytes(_, k) = k(Ok(bytes))
        };
        Assert.assertEq(expected = Ok(FontMetrics.fingerprintOf(tiny())), Result.map(FontMetrics.fingerprintOf, loaded))

    /// 字の番号 0 は絵なし。1（"0"）・2（"1"）・3（"A"）・4（U+20BB7）に四角を持つ TTF（loca は 16 bit）。
    def outlinedFont(boxOfA: List[Int32]): Vector[Int8] =
        let head = List.append(List.repeat(18, 0), List.append(be16(1000), List.repeat(34, 0)));
        let hhea = List.flatten(List.repeat(4, 0) :: be16(800) :: be16(-200) :: be16(90) :: List.repeat(24, 0) :: be16(5) :: Nil);
        let hmtx = (500 :: 300 :: 100 :: 600 :: 1000 :: Nil) |> List.flatMap(a -> List.append(be16(a), be16(0)));
        let cmap = List.flatten(be16(0) :: be16(1) :: be16(3) :: be16(10) :: be32(12) :: groups() :: Nil);
        let loca = (0 :: 0 :: 5 :: 10 :: 15 :: 20 :: Nil) |> List.flatMap(be16);
        let glyf = (10 :: 0 :: 290 :: 700 :: Nil) :: (20 :: -50 :: 80 :: 700 :: Nil) :: boxOfA :: (-5 :: -100 :: 990 :: 800 :: Nil) :: Nil;
        let glyfBytes = List.flatMap(box -> List.flatMap(be16, 1 :: box), glyf);
        let tables = (0x68656164, head) :: (0x68686561, hhea) :: (0x686d7478, hmtx) :: (0x636d6170, cmap)
                  :: (0x6c6f6361, loca) :: (0x676c7966, glyfBytes) :: Nil;
        let start = 12 + 16 * List.length(tables);
        let (directory, _) = List.foldLeft((acc, table) -> {
            let (out, at) = acc;
            let (name, body) = table;
            let entry = List.flatten(be32(name) :: be32(0) :: be32(at) :: be32(List.length(body)) :: Nil);
            (List.append(out, entry), at + List.length(body))
        }, (Nil, start), tables);
        let header = List.flatten(be32(0x00010000) :: be16(List.length(tables)) :: List.repeat(6, 0) :: directory :: Nil);
        toBytes(List.append(header, List.flatMap(snd, tables)))

    def outlined(): FontMetrics.FontMetrics = parsed(outlinedFont(0 :: 0 :: 600 :: 720 :: Nil))

    def inkOf(text: String, m: FontMetrics.FontMetrics): Option[(Float64, Float64, Float64, Float64)] =
        FontMetrics.inkRectOf(text, 1000.0, m)
            |> Option.map(r -> (r#position#x, r#position#y, r#size#x, r#size#y))

    @Test
    def testInkRectIsAboveBaselineNegative(): Unit \ Assert =
        Assert.assertEq(expected = Some((10.0, -700.0, 280.0, 700.0)), inkOf("0", outlined()))

    /// 2 字目は 1 字目の送りの後に置き、下へ出る字は四角が下へ伸びる。
    @Test
    def testInkRectCoversBothGlyphs(): Unit \ Assert =
        Assert.assertEq(expected = Some((0.0, -720.0, 680.0, 770.0)), inkOf("A1", outlined()))

    @Test
    def testInkRectOfSupplementaryGlyph(): Unit \ Assert =
        Assert.assertEq(expected = Some((-5.0, -800.0, 995.0, 900.0)), inkOf("\uD842\uDFB7", outlined()))

    @Test
    def testInkRectWithoutVisibleGlyphIsNone(): Unit \ Assert =
        Assert.assertEq(expected = None, inkOf("zz", outlined()))

    @Test
    def testInkRectWithoutGlyfIsLineBox(): Unit \ Assert =
        Assert.assertEq(expected = Some((0.0, -800.0, 600.0, 1000.0)), inkOf("A", tiny()))

    @Test
    def testFontWithoutGlyfHasNoBoxes(): Unit \ Assert =
        Assert.assertEq(expected = (false, true), (FontMetrics.hasGlyphBoxes(tiny()), FontMetrics.hasGlyphBoxes(outlined())))

    @Test
    def testCapSpanComesFromGlyphBoxes(): Unit \ Assert =
        let span = FontMetrics.spanOf(FontMetrics.SpanKind.Cap, 1000.0, outlined());
        Assert.assertEq(expected = (-700.0, 50.0), (span#top, span#bottom))

    @Test
    def testCjkSpanWithoutSampleIsCap(): Unit \ Assert =
        let span = FontMetrics.spanOf(FontMetrics.SpanKind.Cjk, 1000.0, outlined());
        Assert.assertEq(expected = (-700.0, 50.0), (span#top, span#bottom))

    @Test
    def testRoundTripGlyphBoxes(): Unit \ Assert =
        Assert.assertEq(expected = FontMetrics.encode(outlined()), roundTrip(outlined()))

    @Test
    def testDecodedSupplementaryBox(): Unit \ Assert =
        let back = FontMetrics.decode(FontMetrics.encode(outlined()));
        Assert.assertEq(expected = Ok(inkOf("\uD842\uDFB7", outlined())), Result.map(m -> inkOf("\uD842\uDFB7", m), back))

    @Test
    def testGlyphBoxChangesFingerprint(): Unit \ Assert =
        let other = parsed(outlinedFont(0 :: 0 :: 601 :: 720 :: Nil));
        Assert.assertEq(expected = false, FontMetrics.fingerprintOf(outlined()) == FontMetrics.fingerprintOf(other))

    @Test
    def testTruncatedBakedBoxesIsErr(): Unit \ Assert =
        let whole = FontMetrics.encode(outlined());
        let accepted = List.range(0, Vector.length(whole)) |> List.filter(n -> Result.isOk(FontMetrics.decode(Vector.range(0, n) |> Vector.map(i -> Vector.get(i, whole)))));
        Assert.assertEq(expected = (Nil: List[Int32]), accepted)

    @Test
    def testTabularInkOfNonDigitsIsTheSameAsInk(): Unit \ Assert =
        let parts = Option.map(r -> (r#position#x, r#position#y, r#size#x, r#size#y));
        Assert.assertEq(expected = parts(FontMetrics.inkRectOf("AA", 10.0, outlined())),
                        parts(FontMetrics.tabularInkRectOf("AA", 10.0, outlined())))

    @Test
    def testDigitMarginsAreZeroWithoutGlyphBoxes(): Unit \ Assert =
        let margins = FontMetrics.digitMarginsOf(10.0, FontMetrics.fixedEm());
        Assert.assertEq(expected = (0.0, 0.0), (margins#left, margins#right))
}
