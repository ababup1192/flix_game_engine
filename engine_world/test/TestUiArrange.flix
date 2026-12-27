// 並べ方の規則。期待値は手で計算した矩形（x, y, 幅, 高さ）。

mod TestUiArrange {

    use Ui.{Node, Key, Size, Align, Gap, Justify, Role, Track, Surface}
    use TestUiKit.{box, flat, rect}

    type alias Expect = (Key, Float64, Float64, Float64, Float64)
    type alias Case = { name = String, w = Float64, h = Float64, root = Node[String], want = List[Expect], warns = Int32 }

    def n(k: String, x: Float64, y: Float64, w: Float64, h: Float64): Expect = (Key.Name(k), x, y, w, h)
    def grow(g: Float64, x: Node[msg]): Node[msg] = Ui.width(Size.Grow(g), x)
    def growH(g: Float64, x: Node[msg]): Node[msg] = Ui.height(Size.Grow(g), x)
    def para(k: String, s: String): Node[msg] = Ui.text(Role.Body, s) |> Ui.key(Key.Name(k))
    def start(x: Node[msg]): Node[msg] = Ui.align(Align.Start, x)
    def px(v: Float64, x: Node[msg]): Node[msg] = Ui.gap(Gap.Px(v), x)
    def twelve(): String = "あいうえおかきくけこさし"
    def c(name: String, w: Float64, h: Float64, root: Node[String], want: List[Expect]): Case =
        { name = name, w = w, h = h, root = root, want = want, warns = 0 }

    def basicCases(): List[Case] =
        c("固定と Grow", 400.0, 300.0, Ui.row(box("a", 50.0, 10.0) :: grow(1.0, box("b", 0.0, 10.0)) :: box("c", 50.0, 10.0) :: Nil),
            n("a", 0.0, 145.0, 50.0, 10.0) :: n("b", 50.0, 145.0, 300.0, 10.0) :: n("c", 350.0, 145.0, 50.0, 10.0) :: Nil) ::
        c("Grow の重みと gap", 410.0, 300.0, Ui.row(grow(1.0, box("a", 0.0, 10.0)) :: grow(3.0, box("b", 0.0, 10.0)) :: Nil) |> px(10.0) |> start,
            n("a", 0.0, 0.0, 100.0, 10.0) :: n("b", 110.0, 0.0, 300.0, 10.0) :: Nil) ::
        c("Grow の最小", 400.0, 300.0, Ui.row(grow(1.0, box("a", 0.0, 10.0)) |> Ui.minWidth(150.0) :: grow(3.0, box("b", 0.0, 10.0)) :: Nil) |> start,
            n("a", 0.0, 0.0, 150.0, 10.0) :: n("b", 150.0, 0.0, 250.0, 10.0) :: Nil) ::
        c("Grow の最大", 400.0, 300.0, Ui.row(grow(1.0, box("a", 0.0, 10.0)) |> Ui.maxWidth(50.0) :: grow(1.0, box("b", 0.0, 10.0)) :: Nil) |> start,
            n("a", 0.0, 0.0, 50.0, 10.0) :: n("b", 50.0, 0.0, 350.0, 10.0) :: Nil) ::
        c("最小が最大に勝つ", 400.0, 300.0, Ui.column(box("a", 100.0, 10.0) |> Ui.width(Size.Px(100.0)) |> Ui.maxWidth(50.0) |> Ui.minWidth(80.0) :: Nil),
            n("a", 0.0, 0.0, 80.0, 10.0) :: Nil) ::
        c("Percent は gap を引いた後", 400.0, 300.0, Ui.row(box("a", 0.0, 10.0) |> Ui.width(Size.Percent(0.5)) :: box("b", 0.0, 10.0) |> Ui.width(Size.Percent(0.5)) :: Nil) |> px(20.0) |> start,
            n("a", 0.0, 0.0, 190.0, 10.0) :: n("b", 210.0, 0.0, 190.0, 10.0) :: Nil) ::
        c("Percent と Grow", 400.0, 300.0, Ui.row(box("a", 0.0, 10.0) |> Ui.width(Size.Percent(0.25)) :: grow(1.0, box("b", 0.0, 10.0)) :: Nil) |> start,
            n("a", 0.0, 0.0, 100.0, 10.0) :: n("b", 100.0, 0.0, 300.0, 10.0) :: Nil) ::
        c("Percent の最小", 400.0, 300.0, Ui.row(box("a", 0.0, 10.0) |> Ui.width(Size.Percent(0.1)) |> Ui.minWidth(80.0) :: Nil) |> start,
            n("a", 0.0, 0.0, 80.0, 10.0) :: Nil) ::
        c("Fit の親の中の Grow", 400.0, 300.0, Ui.column(Ui.row(grow(1.0, box("a", 30.0, 10.0)) :: box("b", 70.0, 10.0) :: Nil) |> Ui.key(Key.Name("r")) :: Nil) |> start,
            n("r", 0.0, 0.0, 100.0, 10.0) :: n("a", 0.0, 0.0, 30.0, 10.0) :: n("b", 30.0, 0.0, 70.0, 10.0) :: Nil) ::
        c("Fit の親の中の Percent", 400.0, 300.0, Ui.column(Ui.column(box("a", 30.0, 10.0) |> Ui.width(Size.Percent(0.5)) :: Nil) |> start |> Ui.key(Key.Name("r")) :: Nil) |> start,
            n("r", 0.0, 0.0, 30.0, 10.0) :: n("a", 0.0, 0.0, 30.0, 10.0) :: Nil) ::
        c("Stretch の幅", 400.0, 300.0, Ui.column(box("a", 30.0, 10.0) :: Nil),
            n("a", 0.0, 0.0, 400.0, 10.0) :: Nil) ::
        c("Stretch と最大", 400.0, 300.0, Ui.column(box("a", 30.0, 10.0) |> Ui.maxWidth(120.0) :: Nil),
            n("a", 0.0, 0.0, 120.0, 10.0) :: Nil) ::
        c("Fit の行の Stretch の高さ", 400.0, 300.0, Ui.column(Ui.row(box("a", 30.0, 10.0) :: box("b", 30.0, 40.0) :: Nil) |> Ui.align(Align.Stretch) :: box("c", 10.0, 10.0) :: Nil) |> start,
            n("a", 0.0, 0.0, 30.0, 40.0) :: n("c", 0.0, 40.0, 10.0, 10.0) :: Nil) ::
        c("高さの Grow", 400.0, 300.0, Ui.column(box("a", 10.0, 50.0) :: growH(1.0, box("b", 10.0, 0.0)) :: box("c", 10.0, 50.0) :: Nil) |> start,
            n("b", 0.0, 50.0, 10.0, 200.0) :: n("c", 0.0, 250.0, 10.0, 50.0) :: Nil) ::
        c("高さの Grow と gap", 400.0, 300.0, Ui.column(growH(1.0, box("a", 10.0, 0.0)) :: growH(1.0, box("b", 10.0, 0.0)) :: Nil) |> px(10.0) |> start,
            n("a", 0.0, 0.0, 10.0, 145.0) :: n("b", 0.0, 155.0, 10.0, 145.0) :: Nil) ::
        c("高さの Percent", 400.0, 300.0, Ui.column(box("a", 10.0, 0.0) |> Ui.height(Size.Percent(0.5)) :: box("b", 10.0, 0.0) |> Ui.height(Size.Percent(0.5)) :: Nil) |> px(20.0) |> start,
            n("a", 0.0, 0.0, 10.0, 140.0) :: n("b", 0.0, 160.0, 10.0, 140.0) :: Nil) ::
        Nil

    def textCases(): List[Case] =
        c("折り返し", 100.0, 300.0, Ui.column(para("p", twelve()) :: box("z", 10.0, 10.0) :: Nil) |> start,
            n("p", 0.0, 0.0, 100.0, 60.0) :: n("z", 0.0, 60.0, 10.0, 10.0) :: Nil) ::
        c("折り返しと Grow", 140.0, 300.0, Ui.row(box("i", 40.0, 10.0) :: grow(1.0, para("p", twelve())) :: Nil) |> start,
            n("p", 40.0, 0.0, 100.0, 60.0) :: Nil) ::
        c("Fit の字が縮んで折り返す", 140.0, 300.0, Ui.column(Ui.row(box("i", 40.0, 10.0) :: para("p", twelve()) :: Nil) |> Ui.key(Key.Name("r")) :: box("z", 10.0, 10.0) :: Nil) |> start,
            n("p", 40.0, 0.0, 100.0, 60.0) :: n("r", 0.0, 0.0, 140.0, 60.0) :: n("z", 0.0, 60.0, 10.0, 10.0) :: Nil) ::
        c("字を含む Fit の箱が縮む", 140.0, 300.0, Ui.row(box("i", 40.0, 10.0) :: Ui.column(para("p", twelve()) :: Nil) :: Nil) |> start,
            n("p", 40.0, 0.0, 100.0, 60.0) :: Nil) ::
        ({ warns = 1 | c("省略の字が縮む", 200.0, 300.0, Ui.row(Ui.oneLine(Role.Body, "あいうえおかきくけこ") |> Ui.key(Key.Name("t")) :: box("a", 50.0, 10.0) :: Nil) |> start,
            n("t", 0.0, 0.0, 150.0, 20.0) :: n("a", 150.0, 0.0, 50.0, 10.0) :: Nil) }) ::
        c("2 つの字は長い方から縮む", 200.0, 300.0, Ui.row(para("a", "あいうえおかきくけこ") :: para("b", "あいうえお") :: Nil),
            n("a", 0.0, 130.0, 100.0, 40.0) :: n("b", 100.0, 130.0, 100.0, 20.0) :: Nil) ::
        c("禁則", 80.0, 300.0, Ui.column(para("p", "あいうえ。") :: Nil),
            n("p", 0.0, 0.0, 80.0, 40.0) :: Nil) ::
        Nil

    def otherCases(): List[Case] =
        ({ warns = 1 | c("縮められない時は知らせる", 100.0, 300.0, Ui.row(box("a", 80.0, 10.0) :: box("b", 80.0, 10.0) :: Nil) |> start,
            n("b", 80.0, 0.0, 80.0, 10.0) :: Nil) }) ::
        c("余白が幅より大きい", 400.0, 300.0, Ui.column(Ui.column(Nil) |> Ui.width(Size.Px(10.0)) |> Ui.padding(Gap.Px(24.0)) |> Ui.key(Key.Name("a")) :: Nil) |> start,
            n("a", 0.0, 0.0, 10.0, 48.0) :: Nil) ::
        c("Grow の中の Percent", 400.0, 300.0, Ui.row(box("s", 100.0, 10.0) :: grow(1.0, Ui.column(box("a", 0.0, 10.0) |> Ui.width(Size.Percent(0.5)) :: Nil) |> start) :: Nil) |> start,
            n("a", 100.0, 0.0, 150.0, 10.0) :: Nil) ::
        c("重ねの中央", 400.0, 300.0, Ui.stack(box("a", 100.0, 50.0) :: Nil) |> Ui.align(Align.Center),
            n("a", 150.0, 125.0, 100.0, 50.0) :: Nil) ::
        c("マス目と Stretch", 424.0, 300.0, Ui.grid(Ui.equal(4), box("a", 10.0, 10.0) :: box("b", 10.0, 10.0) :: box("d", 10.0, 10.0) :: box("e", 10.0, 10.0) :: box("f", 10.0, 10.0) :: Nil) |> px(8.0),
            n("b", 108.0, 0.0, 100.0, 10.0) :: n("e", 324.0, 0.0, 100.0, 10.0) :: n("f", 0.0, 18.0, 100.0, 10.0) :: Nil) ::
        c("一覧は見える行だけ", 400.0, 300.0, Ui.column(box("a", 10.0, 100.0) ::
                Ui.rowHeight(50.0, Ui.list("l", 10, _ -> Ui.row(Nil))) :: Nil),
            n("l", 0.0, 100.0, 400.0, 200.0) :: (Key.Item("l", 0), 0.0, 100.0, 392.0, 50.0) :: (Key.Item("l", 3), 0.0, 250.0, 392.0, 50.0) :: Nil) ::
        Nil

    /// 仕様だけを読んだ別の担当が、実装を見ずに書いた期待値。
    def independentCases(): List[Case] =
        c("Grow の重みと最大・最小", 600.0, 100.0,
            Ui.row(box("a", 10.0, 20.0) |> Ui.width(Size.Grow(1.0)) |> Ui.maxWidth(100.0)
                   :: box("b", 10.0, 20.0) |> Ui.width(Size.Grow(2.0))
                   :: box("c", 10.0, 20.0) |> Ui.width(Size.Grow(1.0)) |> Ui.minWidth(200.0) :: Nil) |> px(10.0),
            n("a", 0.0, 40.0, 100.0, 20.0) :: n("b", 110.0, 40.0, 280.0, 20.0) :: n("c", 400.0, 40.0, 200.0, 20.0) :: Nil) ::
        c("Percent の元は内側から間隔を引いた値", 440.0, 100.0,
            Ui.row(box("a", 10.0, 20.0) |> Ui.width(Size.Percent(0.5))
                   :: box("b", 10.0, 20.0) |> Ui.width(Size.Percent(0.25))
                   :: box("c", 30.0, 20.0) :: Nil)
                |> Ui.padding(Gap.Px(20.0)) |> px(10.0) |> start,
            n("a", 20.0, 20.0, 190.0, 20.0) :: n("b", 220.0, 20.0, 95.0, 20.0) :: n("c", 325.0, 20.0, 30.0, 20.0) :: Nil) ::
        c("固定の大きさでも最小が最大に勝つ", 300.0, 200.0,
            Ui.column(box("a", 10.0, 10.0)
                        |> Ui.width(Size.Px(100.0)) |> Ui.minWidth(150.0) |> Ui.maxWidth(80.0)
                        |> Ui.height(Size.Px(50.0)) |> Ui.minHeight(40.0) |> Ui.maxHeight(30.0)
                      :: box("b", 20.0, 20.0) :: Nil) |> px(5.0) |> start,
            n("a", 0.0, 0.0, 150.0, 40.0) :: n("b", 0.0, 45.0, 20.0, 20.0) :: Nil) ::
        c("Grow の下限は中身の最小の幅", 300.0, 20.0,
            Ui.row(box("a", 200.0, 20.0) |> Ui.width(Size.Grow(1.0))
                   :: box("b", 10.0, 20.0) |> Ui.width(Size.Grow(1.0)) :: Nil) |> px(0.0),
            n("a", 0.0, 0.0, 200.0, 20.0) :: n("b", 200.0, 0.0, 100.0, 20.0) :: Nil) ::
        c("Stretch の伸びた row の中の Grow", 500.0, 300.0,
            Ui.column(
                (Ui.column(box("a", 200.0, 20.0)
                        :: (Ui.row(box("c", 30.0, 20.0) :: box("d", 10.0, 20.0) |> Ui.width(Size.Grow(1.0)) :: Nil)
                                |> px(10.0) |> Ui.key(Key.Name("r"))) :: Nil)
                    |> px(5.0) |> Ui.key(Key.Name("box"))) :: Nil) |> px(0.0) |> start,
            n("box", 0.0, 0.0, 200.0, 45.0) :: n("a", 0.0, 0.0, 200.0, 20.0) :: n("r", 0.0, 25.0, 200.0, 20.0)
                :: n("c", 0.0, 25.0, 30.0, 20.0) :: n("d", 40.0, 25.0, 160.0, 20.0) :: Nil) ::
        Nil

    def check(k: Case): List[String] =
        let cfg = TestUiKit.configOf(flat(), k#w, k#h);
        let state = TestUiKit.stepped(cfg, k#root);
        let wrong = k#want |> List.filterMap(e -> {
            let (key, x, y, w, h) = e;
            let want = TestUiKit.text(rect(x, y, w, h));
            match Ui.rectOf(key, state) {
                case None => Some("${k#name}: ${key} が無い")
                case Some(r) => if (TestUiKit.text(r) == want) None else Some("${k#name}: ${key} = ${TestUiKit.text(r)}（期待 ${want}）")
            }
        });
        let issues = UiCheck.issuesOf(cfg, k#root);
        let warns = if (List.length(issues) == k#warns) Nil else "${k#name}: 知らせ ${issues}" :: Nil;
        List.append(wrong, warns)

    def assertCases(cases: List[Case]): Unit \ Assert =
        Assert.assertEq(expected = Nil, List.flatMap(check, cases))

    @Test
    def testBasicCases(): Unit \ Assert = assertCases(basicCases())

    @Test
    def testTextCases(): Unit \ Assert = assertCases(textCases())

    @Test
    def testOtherCases(): Unit \ Assert = assertCases(otherCases())

    @Test
    def testIndependentCases(): Unit \ Assert = assertCases(independentCases())

    /// 間隔の段はテーマの値（本文 20 なら Small 8・Medium 16・Large 32）。none は前後の間隔も取らない。
    @Test
    def testGapStepsComeFromTheme(): Unit \ Assert =
        let theme = UiTheme.custom("t", 20.0, TestUiKit.palette());
        let root = Ui.column(box("a", 10.0, 10.0) :: Ui.none() :: box("b", 10.0, 10.0) ::
            (Ui.column(box("c", 10.0, 10.0) :: box("d", 10.0, 10.0) :: Nil) |> Ui.gap(Gap.Large)) :: Nil) |> start;
        let state = TestUiKit.stepped(TestUiKit.configOf(theme, 400.0, 300.0), root);
        Assert.assertEq(expected = Some("0.0,18.0 10.0x10.0") :: Some("0.0,78.0 10.0x10.0") :: Nil,
            (Key.Name("b") :: Key.Name("d") :: Nil) |> List.map(k -> Option.map(TestUiKit.text, Ui.rectOf(k, state))))

    def xs(root: Node[String], w: Float64, h: Float64, keys: List[String]): List[Option[String]] =
        let state = TestUiKit.stepped(TestUiKit.configOf(flat(), w, h), root);
        keys |> List.map(k -> Option.map(TestUiKit.text, Ui.rectOf(Key.Name(k), state)))

    def pair(j: Justify): Node[String] =
        Ui.row(box("a", 50.0, 10.0) :: box("b", 50.0, 10.0) :: Nil) |> start |> Ui.justify(j)

    @Test
    def testJustifyCenter(): Unit \ Assert =
        Assert.assertEq(expected = Some("150.0,0.0 50.0x10.0") :: Some("200.0,0.0 50.0x10.0") :: Nil,
            xs(pair(Justify.Center), 400.0, 100.0, "a" :: "b" :: Nil))

    @Test
    def testJustifyEnd(): Unit \ Assert =
        Assert.assertEq(expected = Some("300.0,0.0 50.0x10.0") :: Some("350.0,0.0 50.0x10.0") :: Nil,
            xs(pair(Justify.End), 400.0, 100.0, "a" :: "b" :: Nil))

    @Test
    def testJustifySpaceBetween(): Unit \ Assert =
        Assert.assertEq(expected = Some("0.0,0.0 50.0x10.0") :: Some("350.0,0.0 50.0x10.0") :: Nil,
            xs(pair(Justify.SpaceBetween), 400.0, 100.0, "a" :: "b" :: Nil))

    /// 字だけの行はベースラインをそろえる（大きさ 40 の字の下に、20 の字が 20 下がる）。
    @Test
    def testTextRowAlignsBaselines(): Unit \ Assert =
        let root = Ui.column(Ui.row(Ui.text(Role.Heading, "あ") |> Ui.key(Key.Name("big")) ::
                             Ui.text(Role.Body, "い") |> Ui.key(Key.Name("small")) :: Nil) :: Nil);
        Assert.assertEq(expected = Some("0.0,0.0 40.0x40.0") :: Some("40.0,20.0 20.0x20.0") :: Nil,
            xs(root, 400.0, 100.0, "big" :: "small" :: Nil))

    def table(): Node[String] =
        Ui.rowHeight(30.0, Ui.list("l", 2, i ->
            Ui.row(box("x${i}", 1.0, 10.0) :: box("y${i}", 1.0, 10.0) :: box("z${i}", 1.0, 10.0) :: Nil)))
            |> Ui.columns(Track.Px(100.0) :: Track.Grow(1.0) :: Track.Digits(3) :: Nil)

    /// Digits(3) は数字 3 つぶん（1 字 20）、Grow は残り。どの行も同じ列。
    @Test
    def testColumnsAlignEveryRow(): Unit \ Assert =
        Assert.assertEq(
            expected = Some("0.0,10.0 100.0x10.0") :: Some("100.0,10.0 240.0x10.0") :: Some("340.0,10.0 60.0x10.0") ::
                Some("340.0,40.0 60.0x10.0") :: Nil,
            xs(table(), 400.0, 300.0, "x0" :: "y0" :: "z0" :: "z1" :: Nil))

    def framed(): Node[String] =
        Ui.screen({ header = box("h", 10.0, 20.0), body = box("b", 10.0, 10.0), footer = Ui.none() })

    /// screen は端から 5% 空け、body が残りを全部使う。
    @Test
    def testScreenBands(): Unit \ Assert =
        Assert.assertEq(expected = Some("50.0,25.0 900.0x20.0") :: Some("50.0,45.0 900.0x430.0") :: Nil,
            xs(framed(), 1000.0, 500.0, "h" :: "b" :: Nil))

    /// 安全領域は 5% より大きい辺だけに効く。
    @Test
    def testInsetsWinOverMargin(): Unit \ Assert =
        let cfg = TestUiKit.configOf(flat(), 1000.0, 500.0)
            |> Ui.withInsets({ left = 80.0, top = 10.0, right = 0.0, bottom = 0.0 });
        let state = TestUiKit.stepped(cfg, framed());
        Assert.assertEq(expected = Some("80.0,25.0 870.0x20.0"), Option.map(TestUiKit.text, Ui.rectOf(Key.Name("h"), state)))

    /// 列は行を包む面の中の row にも当たる。
    @Test
    def testColumnsReachRowInsidePanel(): Unit \ Assert =
        let root = Ui.rowHeight(30.0, Ui.list("l", 1, _ ->
                Ui.panel(Surface.Item, Ui.row(box("x", 1.0, 10.0) :: box("y", 1.0, 10.0) :: Nil))))
            |> Ui.columns(Track.Grow(1.0) :: Track.Grow(3.0) :: Nil);
        Assert.assertEq(expected = Some("100.0,10.0 300.0x10.0") :: Nil, xs(root, 400.0, 300.0, "y" :: Nil))

    // ---- マス目 ----

    def cells(w: Float64, root: Node[String], keys: List[String]): List[Option[String]] =
        xs(root, w, 300.0, keys)

    def at(s: String): Option[String] = Some(s)

    def three(tracks: List[Track]): Node[String] =
        Ui.grid(tracks, box("a", 10.0, 10.0) :: box("b", 10.0, 10.0) :: box("c", 30.0, 10.0) :: Nil) |> px(0.0)

    @Test
    def testEqualColumns(): Unit \ Assert =
        Assert.assertEq(expected = at("0.0,0.0 100.0x10.0") :: at("100.0,0.0 100.0x10.0") :: at("200.0,0.0 100.0x10.0") :: Nil,
            cells(300.0, three(Ui.equal(3)), "a" :: "b" :: "c" :: Nil))

    /// Px を引き、Fit は中身の幅、残りが Grow。
    @Test
    def testFixedGrowAndFitColumns(): Unit \ Assert =
        Assert.assertEq(expected = at("0.0,0.0 50.0x10.0") :: at("50.0,0.0 320.0x10.0") :: at("370.0,0.0 30.0x10.0") :: Nil,
            cells(400.0, three(Track.Px(50.0) :: Track.Grow(1.0) :: Track.Fit :: Nil), "a" :: "b" :: "c" :: Nil))

    @Test
    def testMinMaxLowerBound(): Unit \ Assert =
        Assert.assertEq(expected = at("0.0,0.0 200.0x10.0") :: at("200.0,0.0 100.0x10.0") :: Nil,
            cells(300.0, three(Track.MinMax(200.0, 1000.0, Track.Grow(1.0)) :: Track.Grow(1.0) :: Nil), "a" :: "b" :: Nil))

    @Test
    def testMinMaxUpperBound(): Unit \ Assert =
        Assert.assertEq(expected = at("0.0,0.0 50.0x10.0") :: at("50.0,0.0 250.0x10.0") :: Nil,
            cells(300.0, three(Track.MinMax(0.0, 50.0, Track.Grow(1.0)) :: Track.Grow(1.0) :: Nil), "a" :: "b" :: Nil))

    def spanned(k: String, w: Int32, h: Int32): Node[String] = Ui.span(w, h, box(k, 10.0, 10.0))

    @Test
    def testLaterCellsAvoidTheSpanned(): Unit \ Assert =
        let root = Ui.grid(Ui.equal(3), spanned("a", 2, 2) :: box("b", 10.0, 10.0) :: box("c", 10.0, 10.0) ::
            box("d", 10.0, 10.0) :: box("e", 10.0, 10.0) :: Nil) |> px(0.0);
        Assert.assertEq(
            expected = at("0.0,0.0 200.0x20.0") :: at("200.0,0.0 100.0x10.0") :: at("200.0,10.0 100.0x10.0") ::
                at("0.0,20.0 100.0x10.0") :: at("100.0,20.0 100.0x10.0") :: Nil,
            cells(300.0, root, "a" :: "b" :: "c" :: "d" :: "e" :: Nil))

    /// 置き順は前へ戻らない: 2 マスの b が次の行へ行った後の c は、1 行目の空きでなく b の右。
    @Test
    def testPlacementNeverGoesBack(): Unit \ Assert =
        let root = Ui.grid(Ui.equal(3), spanned("a", 2, 1) :: spanned("b", 2, 1) :: box("c", 10.0, 10.0) :: Nil) |> px(0.0);
        Assert.assertEq(expected = at("0.0,10.0 200.0x10.0") :: at("200.0,10.0 100.0x10.0") :: Nil,
            cells(300.0, root, "b" :: "c" :: Nil))

    /// またぐ子が 2 行より 30 高いぶんは、Fit の行へ 15 ずつ。
    @Test
    def testTallSpanGrowsTheRows(): Unit \ Assert =
        let root = Ui.grid(Ui.equal(2), (box("a", 10.0, 50.0) |> Ui.span(1, 2)) :: box("b", 10.0, 10.0) ::
            box("c", 10.0, 10.0) :: Nil) |> px(0.0);
        Assert.assertEq(expected = at("0.0,0.0 100.0x50.0") :: at("100.0,0.0 100.0x25.0") :: at("100.0,25.0 100.0x25.0") :: Nil,
            cells(200.0, root, "a" :: "b" :: "c" :: Nil))

    @Test
    def testSpanWiderThanTheGridIsRoundedAndReported(): Unit \ Assert =
        assertCases(({ warns = 1 | c("またぎが列より多い", 200.0, 300.0,
            Ui.grid(Ui.equal(2), spanned("a", 3, 1) :: Nil) |> px(0.0), n("a", 0.0, 0.0, 200.0, 10.0) :: Nil) }) :: Nil)

    /// rows で指定した行の高さ。足りない 3 行目は中身の高さ。
    @Test
    def testRowTracks(): Unit \ Assert =
        let root = Ui.grid(Ui.equal(1), box("a", 10.0, 10.0) :: box("b", 10.0, 10.0) :: box("c", 10.0, 10.0) :: Nil)
            |> Ui.rows(Track.Px(65.0) :: Track.Px(64.0) :: Nil) |> px(1.0);
        Assert.assertEq(expected = at("0.0,0.0 100.0x65.0") :: at("0.0,66.0 100.0x64.0") :: at("0.0,131.0 100.0x10.0") :: Nil,
            cells(100.0, root, "a" :: "b" :: "c" :: Nil))

    @Test
    def testGrowRowsShareTheGridHeight(): Unit \ Assert =
        let root = Ui.grid(Ui.equal(1), box("a", 10.0, 10.0) :: box("b", 10.0, 10.0) :: Nil)
            |> Ui.rows(Track.Grow(1.0) :: Track.Grow(3.0) :: Nil) |> Ui.height(Size.Px(100.0)) |> px(0.0);
        Assert.assertEq(expected = at("0.0,0.0 100.0x25.0") :: at("0.0,25.0 100.0x75.0") :: Nil,
            cells(100.0, Ui.column(root :: Nil), "a" :: "b" :: Nil))

    /// Fit の親の中のマス目は、同じ幅の列なら一番広い子の幅が列の数ぶん。
    @Test
    def testGridInAFitParent(): Unit \ Assert =
        let root = Ui.column(Ui.grid(Ui.equal(2), box("a", 30.0, 10.0) :: box("b", 70.0, 10.0) :: Nil)
            |> px(0.0) |> Ui.key(Key.Name("g")) :: Nil) |> start;
        Assert.assertEq(expected = at("0.0,0.0 140.0x10.0") :: at("70.0,0.0 70.0x10.0") :: Nil,
            cells(400.0, root, "g" :: "b" :: Nil))

    @Test
    def testFitColumnAcrossRows(): Unit \ Assert =
        let line = (k, w) -> Ui.row(box("l${k}", w, 10.0) :: box("r${k}", 10.0, 10.0) :: Nil) |> px(0.0);
        let root = Ui.column(line("1", 30.0) :: line("2", 50.0) :: Nil) |> px(0.0)
            |> Ui.columns(Track.Fit :: Track.Grow(1.0) :: Nil);
        Assert.assertEq(expected = at("50.0,0.0 150.0x10.0") :: at("50.0,10.0 150.0x10.0") :: Nil,
            cells(200.0, root, "r1" :: "r2" :: Nil))
}
