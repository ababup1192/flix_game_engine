// PxTerrain のテスト。fill は色 1 色・水平な帯（ディザも輪郭の端数も出ない入力）で件数が span に追随するかを見る。

mod TestPxTerrain {

    /// 色 1 色・上下とも水平・cell の倍数の帯なら、件数は升目の数だけ。
    /// span を 2 倍にすると件数も 2 倍になる（幅 16 → 4 枚・幅 32 → 8 枚）。
    @Test
    def testFillItemCountFollowsSpan(): Unit \ Assert =
        let flatFill = x1 -> PxTerrain.fill(
            { z = 0, span = { x0 = 0.0, x1 = x1 },
              topAt = _ -> 0.0, bottomAt = _ -> 16.0,
              rampAt = _ -> Vector#{Color.rgb(0.5, 0.5, 0.5)},
              valueAt = _ -> 0.0, cell = 8.0 });
        Assert.assertEq(expected = (4, 8),
            (List.length(flatFill(16.0)), List.length(flatFill(32.0))))
}
