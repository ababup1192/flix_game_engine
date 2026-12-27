// 画面の間違いを 1 つずつ起こして、その知らせだけが出ることを確かめる。

mod TestUiCheck {

    use Ui.{Node, Key, Size, Gap, Role, Surface, Track}
    use TestUiKit.{box, flat}
    use UiCheck.UiIssue

    def issues(root: Node[String]): List[UiIssue] =
        UiCheck.issuesOf(TestUiKit.configOf(flat(), 400.0, 300.0), root)

    @Test
    def testCleanScreen(): Unit \ Assert =
        Assert.assertEq(expected = Nil,
            issues(Ui.screen({ header = Ui.text(Role.Heading, "題"), body = box("b", 100.0, 200.0), footer = Ui.none() })))

    @Test
    def testOverflowNamesThePath(): Unit \ Assert =
        Assert.assertEq(expected = UiIssue.Overflow(Key.Name("column の 2 番目"), UiCheck.Axis.Horizontal, 100.0) :: Nil,
            issues(Ui.column(box("a", 10.0, 10.0) ::
                Ui.row(box("b", 250.0, 10.0) :: box("c", 250.0, 10.0) :: Nil) :: Nil)))

    @Test
    def testDuplicateKey(): Unit \ Assert =
        Assert.assertEq(expected = UiIssue.DuplicateKey(Key.Name("a")) :: Nil,
            issues(Ui.column(box("a", 10.0, 10.0) :: box("a", 10.0, 10.0) :: Nil)))

    /// canvas の絵の名前は鍵の重なりに数えない。
    @Test
    def testSameArtTwiceIsFine(): Unit \ Assert =
        let icon = Ui.canvas(Key.Name("icon"), { x = 10.0, y = 10.0 });
        Assert.assertEq(expected = Nil, issues(Ui.column(icon :: icon :: Nil)))

    @Test
    def testListWithoutHeight(): Unit \ Assert =
        Assert.assertEq(expected = UiIssue.UnboundedList("l") :: Nil,
            issues(Ui.column(Ui.column(Ui.rowHeight(30.0, Ui.list("l", 2, _ -> Ui.row(Nil))) :: Nil) :: Nil)))

    @Test
    def testMissingGlyphIsReportedOnce(): Unit \ {Assert, IO} =
        let theme = UiTheme.custom("pixel", 20.0, TestUiKit.palette());
        let fonts = run {
            UiFonts.loadOrBug(theme :: Nil, ("pixel", "../../render_gl/test/assets/fonts/PixelMplus10-Regular.ttf") :: Nil)
        } with Fs.FileRead.runWithIO;
        let cfg = Ui.config(theme, fonts, { size = { x = 400.0, y = 300.0 }, sizeClass = Display.SizeClass.Large });
        let root: Node[String] = Ui.column(Ui.text(Role.Body, "あ😀😀") :: Nil);
        Assert.assertEq(expected = UiIssue.MissingGlyph("pixel", "😀") :: Nil, UiCheck.issuesOf(cfg, root))

    @Test
    def testColumnCountMismatch(): Unit \ Assert =
        let root = Ui.rowHeight(30.0, Ui.list("l", 1, _ -> Ui.row(box("x", 10.0, 10.0) :: Nil)))
            |> Ui.columns(Track.Px(10.0) :: Track.Px(10.0) :: Nil);
        Assert.assertEq(expected = UiIssue.ColumnMismatch("l", 0) :: Nil, issues(root))

    @Test
    def testEmptyLowerArea(): Unit \ Assert =
        Assert.assertEq(expected = UiIssue.EmptyArea(0.96) :: Nil,
            issues(Ui.screen({ header = Ui.none(), body = Ui.column(box("a", 10.0, 10.8) :: Nil), footer = Ui.none() })))

    @Test
    def testSmallListRow(): Unit \ Assert =
        Assert.assertEq(expected = UiIssue.SmallTarget(Key.Name("l")) :: Nil,
            issues(Ui.rowHeight(12.0, Ui.list("l", 1, _ -> Ui.row(Nil)))))

    @Test
    def testTextAgainstPanelEdge(): Unit \ Assert =
        let theme = flat() |> UiTheme.withGaps({ small = 8.0, medium = 16.0, large = 32.0 });
        let cfg = TestUiKit.configOf(theme, 400.0, 300.0);
        let root: Node[String] = Ui.column(Ui.panel(Surface.Card, Ui.text(Role.Body, "字"))
            |> Ui.padding(Gap.None) |> Ui.key(Key.Name("p")) :: Nil);
        Assert.assertEq(expected = UiIssue.TightText(Key.Name("p")) :: Nil, UiCheck.issuesOf(cfg, root))
}
