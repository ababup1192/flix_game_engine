// 流れる法線マップ（Scene3d.withNormalLayers）の倍率が 0 以下の時、1 に戻して 1 行知らせること（LogCapture を使うので engine_tools のテストに置く）。
mod TestNormalLayersTiling {
    def plainMaterial(): Scene3d.Material3d =
        Scene3d.material({ name = "flow", cycleRate = 0.0, bindings = Nil,
                           out = ShaderDoc.Out.Fill({ shade = ShaderDoc.Shade.Solid(Color.rgb(0.3, 0.5, 0.8)), alpha = ShaderDoc.Field.Const(1.0) }) })

    def layer(tiling: Float64): Scene3d.NormalLayer = { strength = 1.0, tiling = tiling, scroll = { x = 0.0, y = 0.1 } }

    def tilingsOf(m: Scene3d.Material3d): List[Float64] =
        Scene3d.materialFieldsOf(m)#normalFlows
            |> Option.map(f -> fst(f)#tiling :: (snd(f) |> Option.map(l -> l#tiling) |> Option.getWithDefault(0.0)) :: Nil) |> Option.getWithDefault(Nil)

    /// 倍率が 0 以下の通りは 1 に戻り、通りごとに 1 行知らせる。
    @Test
    def testNonPositiveTilingFallsBackToOneAndSaysSo(): Unit \ {Assert, IO} =
        let (tilings, lines) = LogCapture.capture(() -> tilingsOf(plainMaterial() |> Scene3d.withNormalLayers("tex3d:n", layer(0.0), Some(layer(-2.0)))));
        Assert.assertEq(expected = (1.0 :: 1.0 :: Nil, 2), (tilings, List.length(lines)))

    /// 正の倍率は黙って通る。
    @Test
    def testPositiveTilingIsQuiet(): Unit \ {Assert, IO} =
        let (tilings, lines) = LogCapture.capture(() -> tilingsOf(plainMaterial() |> Scene3d.withNormalLayers("tex3d:n", layer(2.5), Some(layer(0.5)))));
        Assert.assertEq(expected = (2.5 :: 0.5 :: Nil, 0), (tilings, List.length(lines)))
}
