// Tests for GameEngine.Key / allKeys

// allKeys は手書きリストで、enum とは別管理。enum にキーを足して
// allKeys に足し忘れると、isKeyPressed 直呼びでは動くのに
// InputEvent.currentKeys 経由(＝ほぼ全ゲーム)では反応しない壊れ方をする。
// その事故を個数と重複の 2 点で見張る。

/// enum の全キーが allKeys に載っているか、個数で確かめる
/// (内訳: 英字26 + 数字10 + 矢印4 + 制御・編集12 + ファンクション12
///  + 記号11 + 修飾9 + テンキー17 = 101)
@Test
def testAllKeysCoversAllVariants(): Unit \ Assert =
    Assert.assertEq(expected = 101, List.length(GameEngine.allKeys()))

/// allKeys に同じキーが二重に載っていないか
/// (重複があると Set にまとめたとき 101 より縮む)
@Test
def testAllKeysHasNoDuplicates(): Unit \ Assert =
    Assert.assertEq(expected = 101, Set.size(List.toSet(GameEngine.allKeys())))

/// キー名は大文字小文字を区別せず引け、知らない名前は None になる
@Test
def testGetKeyIgnoresCase(): Unit \ Assert =
    Assert.assertEq(
        expected = (Some(GameEngine.Key.Z), Some(GameEngine.Key.LeftShift), None),
        (GameEngine.getKey("z"), GameEngine.getKey("leftshift"), GameEngine.getKey("nosuchkey")))

/// 知らない名前はその 1 個だけ捨て、残りの順は保つ
@Test
def testGetKeysDropsUnknownNamesOnly(): Unit \ Assert =
    Assert.assertEq(expected = GameEngine.Key.Left :: GameEngine.Key.A :: Nil,
        GameEngine.getKeys("Left" :: "Sinistra" :: "A" :: Nil))
