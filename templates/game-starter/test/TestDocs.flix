// 骨組みの Doc の読み方のテスト。DocSpec で宣言した Doc は checkFiles の 1 本だけ（Doc ごとの橋渡しは書かない）。
// 見本の Doc（sample・keys）の読み方は test/sample/TestSampleDocs。
mod TestDocs {

    use fge::DocSpec

    /// DocSpec で宣言した Doc（sample・theme）は、出した Doc が言わずに読めて schema が spec と同じこと。この 1 本に 1 行ずつ足す（Doc ごとの橋渡しは書かない）。
    // 見本: DocSchemas.files の SampleDoc の行を消すと、この 1 本は theme だけを照らす
    @Test
    def testShippedDocsMatchTheirSpec(): Unit \ {Assert, Fs.FileRead} =
        Assert.assertEq(expected = Nil, DocSpec.checkFiles(DocSchemas.files()))
}
