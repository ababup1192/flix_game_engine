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

    /// 書き出し（TTF 無し・project.json と font-atlas/pixel.fontmetrics だけ）の上で用意した画面の、root の部品 "t" の中心の x。
    def centerAfterPrepare(metrics: Vector[Int8], root: Ui.Node[Unit]): Option[Float64] \ IO =
        let json = "{ \"title\": \"t\", \"designWidth\": 16, \"designHeight\": 16, \"windowWidth\": 16, \"windowHeight\": 16,"
            + " \"clearColor\": { \"r\": 0.0, \"g\": 0.0, \"b\": 0.0 }, \"maxDeltaTime\": 0.05, \"textures\": [], \"sounds\": [],"
            + " \"fonts\": [ { \"name\": \"pixel\", \"path\": \"assets/f.ttf\", \"fontSize\": 10.0 } ] }";
        let missing = p -> IoError.IoError(IoError.ErrorKind.NotFound, p);
        let UiHost.Screen.Screen(fns) = UiHost.make((_: Unit) -> root, (_: Unit, w: Unit) -> w);
        run { (fns#prepare)() } with handler Fs.FileRead {
            def read(p, k) = k(if (String.endsWith({suffix = "project.json"}, p)) Ok(json) else Err(missing(p)))
            def readLines(p, k) = k(Err(missing(p)))
            def readBytes(p, k) = k(if (p == "font-atlas/pixel.fontmetrics") Ok(metrics) else Err(missing(p)))
        };
        (fns#centerOf)(fns#development, { x = 400.0, y = 200.0 }, UiHost.freshSession(), (), Ui.Key.Name("t")) |> Result.toOption |> Option.map(at -> at#x)

    def lineOf(text: String): Ui.Node[Unit] =
        Ui.column((Ui.oneLine(Ui.Role.Body, text) |> Ui.key(Ui.Key.Name("t")) |> Ui.alignSelf(Ui.Align.Start)) :: Nil)

    /// ブラウザ版は書き出した表で測る: 半角 2 字と全角 1 字が同じ幅。テーマを指定しない見た目は fonts[] に無い名前を使う。
    @Test
    def testExportedMetricsReachTheScreen(): Unit \ {Assert, IO} =
        let metrics = FontMetrics.parse(bytesOf(pixel())) |> Result.map(FontMetrics.encode) |> Result.getWithDefault(Vector.empty());
        let isSame = centerAfterPrepare(metrics, lineOf("漢"))
            |> Option.flatMap(wide -> centerAfterPrepare(metrics, lineOf("AA")) |> Option.map(narrow -> wide == narrow));
        Assert.assertEq(expected = Some(true), isSame)

    /// 切り出さずに測った幅は、切り出して測った幅と同じ（サロゲートの 2 つ組は 1 字）。
    @Test
    def testRangeWidthMatchesSliceWidth(): Unit \ Assert =
        let face = FontMetrics.fixedEm();
        Assert.assertEq(expected = (FontMetrics.widthOf("😀b", 10.0, face), 20.0),
            (FontMetrics.widthOfRange("a😀bc", 1, 4, 10.0, face), FontMetrics.tabularWidthOfRange("a12c", 1, 3, 10.0, face)))
}
