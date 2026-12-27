// フォントの読み方: TTF があれば TTF、無い時だけ書き出した .fontmetrics、壊れた TTF は失敗。

mod TestUiFonts {

    def pixel(): String = "../../render_gl/test/assets/fonts/PixelMplus10-Regular.ttf"

    def bytesOf(path: String): Vector[Int8] \ IO =
        match (run { Fs.FileRead.readBytes(path) } with Fs.FileRead.runWithIO) {
            case Ok(b) => b
            case Err(_) => bug!("テストのフォントが無い: ${path}")
        }

    /// disk の上で (名前 "t" の道 path) を読む。
    def loaded(disk: List[(String, Vector[Int8])], path: String): Result[String, UiFonts.Fonts] =
        let missing = p -> IoError.IoError(IoError.ErrorKind.NotFound, p);
        let lookup = p -> List.find(e -> fst(e) == p, disk) |> Option.map(snd);
        run { UiFonts.load(("t", path) :: Nil) } with handler Fs.FileRead {
            def read(p, k) = k(Err(missing(p)))
            def readLines(p, k) = k(Err(missing(p)))
            def readBytes(p, k) = k(Option.toOk(missing(p), lookup(p)))
        }

    def widthOfA(fonts: Result[String, UiFonts.Fonts]): Option[Float64] =
        match fonts {
            case Ok(f) => Some(FontMetrics.widthOf("A", 10.0, Ui.Internal.Look.faceOf("t", f)))
            case Err(_) => None
        }

    @Test
    def testTtfIsRead(): Unit \ {Assert, IO} =
        Assert.assertEq(expected = Some(5.0), widthOfA(loaded(("a.ttf", bytesOf(pixel())) :: Nil, "a.ttf")))

    @Test
    def testBakedIsReadWhenTtfIsMissing(): Unit \ Assert =
        let baked = FontMetrics.encode(FontMetrics.fixedEm());
        Assert.assertEq(expected = Some(10.0), widthOfA(loaded(("font-atlas/t.fontmetrics", baked) :: Nil, "a.ttf")))

    @Test
    def testBrokenTtfDoesNotFallBack(): Unit \ Assert =
        let disk = ("a.ttf", Vector#{1i8, 2i8, 3i8}) :: ("font-atlas/t.fontmetrics", FontMetrics.encode(FontMetrics.fixedEm())) :: Nil;
        Assert.assertEq(expected = None, widthOfA(loaded(disk, "a.ttf")))

    /// 切り出さずに測った幅は、切り出して測った幅と同じ（サロゲートの 2 つ組は 1 字）。
    @Test
    def testRangeWidthMatchesSliceWidth(): Unit \ Assert =
        let face = FontMetrics.fixedEm();
        Assert.assertEq(expected = (FontMetrics.widthOf("😀b", 10.0, face), 20.0),
            (FontMetrics.widthOfRange("a😀bc", 1, 4, 10.0, face), FontMetrics.tabularWidthOfRange("a12c", 1, 3, 10.0, face)))
}
