// Doc の読み方のテスト。DocSpec の Doc（walk・sound・look）は checkFiles の 1 本だけ、まだ宣言へ移していない Doc（keys・cast・items）は
// JSON 橋渡しを 1 Doc につき最大 3 本まで（同型の重複は書かない）。
mod TestDocs {

    use fge::{DocSpec, GameEngine}

    /// DocSpec で宣言した Doc は、出した Doc が言わずに読めて schema が spec と同じこと。この 1 本に 1 行ずつ足す（Doc ごとの橋渡しは書かない）。
    @Test
    def testShippedDocsMatchTheirSpec(): Unit \ {Assert, Fs.FileRead} =
        Assert.assertEq(expected = Nil, DocSpec.checkFiles(DocSchemas.files()))

    @Test
    def testKeysBrokenFallsBack(): Unit \ Assert =
        Assert.assertEq(expected = true, Option.isEmpty(KeysDoc.fromJson("{oops")))

    @Test
    def testKeysDropsUnknownNameAndEmptyActionFallsBack(): Unit \ Assert =
        // 書き間違い("Sinistra")はその 1 個だけ落ちる。全部知らない名前で空になった
        // 操作(forward)だけ既定へ落ち、触っていない操作(back)は既定のまま。
        Assert.assertEq(
            expected = Some((GameEngine.Key.Left :: Nil, KeysDoc.rec(KeysDoc.defaults())#forward, KeysDoc.rec(KeysDoc.defaults())#back)),
            KeysDoc.fromJson("{\"turnLeft\": [\"Left\", \"Sinistra\"], \"forward\": [\"Hop\"]}")
                |> Option.map(d -> (KeysDoc.rec(d)#turnLeft, KeysDoc.rec(d)#forward, KeysDoc.rec(d)#back)))
}
