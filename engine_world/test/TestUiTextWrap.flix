// 折り返しと省略。幅は 1 字 10 で数える。

mod TestUiTextWrap {

    use Ui.Internal.TextWrap

    def measure(_: String, start: Int32, end: Int32): Float64 = Int32.toFloat64(end - start) * 10.0

    def lines(width: Float64, s: String): List[String] = TextWrap.linesOf(s, width, measure)

    /// 句点は行の頭に来ない。
    @Test
    def testNoStartMarkStaysWithPrevious(): Unit \ Assert =
        Assert.assertEq(expected = "あいうえ" :: "お。かきく" :: Nil, lines(50.0, "あいうえお。かきく"))

    /// 開き括弧は行の終わりに残らない。
    @Test
    def testNoEndMarkMovesToNext(): Unit \ Assert =
        Assert.assertEq(expected = "あいう" :: "「えおか" :: Nil, lines(40.0, "あいう「えおか"))

    @Test
    def testLatinWordsStayWhole(): Unit \ Assert =
        Assert.assertEq(expected = "open the" :: "gate" :: Nil, lines(80.0, "open the gate"))

    @Test
    def testNewlineSplitsFirst(): Unit \ Assert =
        Assert.assertEq(expected = "あい" :: "" :: "うえ" :: Nil, lines(100.0, "あい\n\nうえ"))

    /// 最後の行が 2 字以下なら、行の数を変えない一番狭い幅で折り直す。
    @Test
    def testShortLastLineIsBalanced(): Unit \ Assert =
        Assert.assertEq(expected = "あいうえおか" :: "きくけこさし" :: Nil, lines(100.0, "あいうえおかきくけこさし"))

    @Test
    def testEllipsisFitsTheWidth(): Unit \ Assert =
        Assert.assertEq(expected = "あいう…", TextWrap.ellipsized("あいうえおか", 40.0, "…", measure))

    @Test
    def testShortTextIsNotEllipsized(): Unit \ Assert =
        Assert.assertEq(expected = "あい", TextWrap.ellipsized("あい", 40.0, "…", measure))

    @Test
    def testEmptyTextIsOneEmptyLine(): Unit \ Assert =
        Assert.assertEq(expected = "" :: Nil, lines(40.0, ""))
}
