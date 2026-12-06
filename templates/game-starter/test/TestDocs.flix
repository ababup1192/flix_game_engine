// Doc の読み方のテスト。DocSpec で宣言した Doc（game・theme）は checkFiles の 1 本だけ（Doc ごとの橋渡しは書かない）。
// まだ宣言へ移していない Doc（keys）は JSON 橋渡しを最大 3 本まで（同型の重複は書かない）。
mod TestDocs {

    use fge::{DocSpec, GameEngine}

    /// DocSpec で宣言した Doc は、出した Doc が言わずに読めて schema が spec と同じこと。この 1 本に 1 行ずつ足す。
    @Test
    def testShippedDocsMatchTheirSpec(): Unit \ {Assert, Fs.FileRead} =
        Assert.assertEq(expected = Nil, DocSpec.checkFiles(DocSchemas.files()))

    @Test
    def testKeysBrokenFallsBack(): Unit \ Assert =
        // 読めない JSON は None（起動の読み込み KeysDoc.loadOr はそこで既定へ落ちる。ゲームは必ず起動する）。
        Assert.assertEq(expected = true, Option.isEmpty(KeysDoc.fromJson("{oops")))

    @Test
    def testKeysDropsUnknownNameAndEmptyActionFallsBack(): Unit \ Assert =
        // 書き間違い("Sinistra")はその 1 個だけ落ちる。全部知らない名前で空になった
        // 操作(up)だけ既定へ落ち、触っていない操作(down)は既定のまま。
        Assert.assertEq(
            expected = Some((GameEngine.Key.Left :: Nil, KeysDoc.rec(KeysDoc.defaults())#up, KeysDoc.rec(KeysDoc.defaults())#down)),
            KeysDoc.fromJson("{\"left\": [\"Left\", \"Sinistra\"], \"up\": [\"Hop\"]}")
                |> Option.map(d -> (KeysDoc.rec(d)#left, KeysDoc.rec(d)#up, KeysDoc.rec(d)#down)))
}
