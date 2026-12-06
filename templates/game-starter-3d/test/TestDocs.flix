// Doc の読み方のテスト。DocSpec で宣言した Doc（game・walk・look・keys）は checkFiles の 1 本だけ（Doc ごとの橋渡しは書かない）。
mod TestDocs {

    use fge::DocSpec

    /// DocSpec で宣言した Doc は、出した Doc が言わずに読めて schema が spec と同じこと。この 1 本に 1 行ずつ足す。
    @Test
    def testShippedDocsMatchTheirSpec(): Unit \ {Assert, Fs.FileRead} =
        Assert.assertEq(expected = Nil, DocSpec.checkFiles(DocSchemas.files()))
}
