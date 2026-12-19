// Doc の読み方のテスト。DocSpec で宣言した Doc（game・theme）は checkFiles の 1 本だけ（Doc ごとの橋渡しは書かない）。
mod TestDocs {

    use fge::DocSpec

    /// DocSpec で宣言した Doc は、出した Doc が言わずに読めて schema が spec と同じこと。この 1 本に 1 行ずつ足す。
    @Test
    def testShippedDocsMatchTheirSpec(): Unit \ {Assert, Fs.FileRead} =
        Assert.assertEq(expected = Nil, DocSpec.checkFiles(DocSchemas.files()))

    @Test
    def testSpriteLegendColors(): Unit \ Assert =
        let theme = ThemeDoc.defaults();
        let rgb = c -> (c#r, c#g, c#b);
        Assert.assertEq(expected = (1.0, 0.0, 1.0), rgb(ThemeDoc.colorOf(theme, "#oops")));
        Assert.assertEq(expected = rgb(ThemeDoc.rec(theme)#accent), rgb(ThemeDoc.colorOf(theme, "accent")));
        Assert.assertEq(expected = (0.0, 1.0, 1.0), rgb(ThemeDoc.colorOf(theme, "#00ffff")))
}
