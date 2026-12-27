// 出荷した Doc を読む橋渡し（出荷物の検査なので assets/ の JSON を読んでよい）。
mod TestShippedDocRow {

    @Test
    def testLoadAllReadsEveryRowOnTopOfTheSeed(): Unit \ Assert + IO =
        let rows = DocRow.docFileRow("game", GameDoc.file(), (d, r) -> { game = d | r }) :: Nil;
        let blank = GameDoc.Doc.Doc({ heroSpeed = -1.0, title = "", startLabel = "", quitPrompt = "", quitYes = "", quitNo = "" });
        let loaded = run { DocRow.loadAll(rows, { game = blank | Res.defaults() }) } with Fs.FileRead.runWithIO;
        Assert.assertEq(expected = true, GameDoc.rec(loaded#game)#heroSpeed != -1.0)
}
