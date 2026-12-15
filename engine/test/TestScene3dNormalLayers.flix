// TestScene3dNormalLayers — 流れる法線マップ（Scene3d.withNormalLayers）の材質の欄と、描き手へ渡す値の並び（Scene3d.Internal.NormalLayers）。
mod TestScene3dNormalLayers {
    def plainMaterial(): Scene3d.Material3d =
        Scene3d.material({ name = "flow", cycleRate = 0.0, bindings = Nil,
                           out = ShaderDoc.Out.Fill({ shade = ShaderDoc.Shade.Solid(Color.rgb(0.3, 0.5, 0.8)), alpha = ShaderDoc.Field.Const(1.0) }) })

    def layer(strength: Float64, tiling: Float64, sx: Float64, sy: Float64): Scene3d.NormalLayer = { strength = strength, tiling = tiling, scroll = { x = sx, y = sy } }

    def steady(strength: Float64): Scene3d.NormalLayer = layer(strength, 1.0, 0.0, 0.0)

    def fieldsOf(m: Scene3d.Material3d): Scene3d.MaterialFields = Scene3d.materialFieldsOf(m)

    def flowsOf(m: Scene3d.Material3d): Option[(Scene3d.NormalLayer, Option[Scene3d.NormalLayer])] = fieldsOf(m)#normalFlows

    def normalOf(m: Scene3d.Material3d): Option[(String, Float64)] = fieldsOf(m)#normalMap |> Option.map(n -> (n#texture, n#strength))

    def keyOf(m: Scene3d.Material3d): String = Scene3d.Internal.MaterialKey.fullMaterialKeyOf(fieldsOf(m))

    /// 倍率 1・流れ 0・1 通りだけの withNormalLayers は withNormalMap と同じ値（欄・鍵）。
    @Test
    def testSteadySingleLayerEqualsWithNormalMap(): Unit \ Assert =
        let flat = plainMaterial() |> Scene3d.withNormalMap({ texture = "tex3d:n", strength = 0.7 });
        let layered = plainMaterial() |> Scene3d.withNormalLayers("tex3d:n", steady(0.7), None);
        Assert.assertEq(expected = (normalOf(flat), Option.isEmpty(flowsOf(flat)), keyOf(flat)),
                        (normalOf(layered), Option.isEmpty(flowsOf(layered)), keyOf(layered)))

    /// withNormalMap の後に withNormalLayers を呼ぶと、絵と強さは後の物になり流れが入る。
    @Test
    def testLayersAfterNormalMapWins(): Unit \ Assert =
        let m = plainMaterial() |> Scene3d.withNormalMap({ texture = "tex3d:a", strength = 1.0 }) |> Scene3d.withNormalLayers("tex3d:b", layer(0.5, 1.0, 0.0, 0.1), None);
        Assert.assertEq(expected = (Some(("tex3d:b", 0.5)), true), (normalOf(m), Option.nonEmpty(flowsOf(m))))

    /// withNormalLayers の後に withNormalMap を呼ぶと、流れが外れて後の物になる。
    @Test
    def testNormalMapAfterLayersDropsTheFlow(): Unit \ Assert =
        let m = plainMaterial() |> Scene3d.withNormalLayers("tex3d:b", layer(0.5, 1.0, 0.0, 0.1), None) |> Scene3d.withNormalMap({ texture = "tex3d:a", strength = 1.0 });
        Assert.assertEq(expected = (Some(("tex3d:a", 1.0)), false), (normalOf(m), Option.nonEmpty(flowsOf(m))))

    /// 高さは後続の法線設定で外れ、同じ絵でも深さが違う材質は別々に描く。
    @Test
    def testHeightMapReplacesAndResets(): Unit \ Assert =
        let normal = { texture = "tex3d:n", strength = 0.7 };
        let flat = plainMaterial() |> Scene3d.withNormalMap(normal);
        let raised = plainMaterial() |> Scene3d.withNormalLayers("tex3d:b", layer(0.5, 2.0, 0.0, 0.1), None)
                                    |> Scene3d.withHeightMap({ texture = "tex3d:n", strength = 0.7, depth = 0.04 });
        Assert.assertTrue(Option.isEmpty(flowsOf(raised)));
        Assert.assertTrue(keyOf(flat) != keyOf(raised));
        Assert.assertEq(expected = keyOf(flat), keyOf(Scene3d.withNormalMap(normal, raised)));
        Assert.assertEq(expected = keyOf(flat), keyOf(Scene3d.withNormalLayers("tex3d:n", steady(0.7), None, raised)))

    /// 2 通り目を足すと材質の鍵が変わる。
    @Test
    def testSecondLayerChangesTheKey(): Unit \ Assert =
        let one = plainMaterial() |> Scene3d.withNormalLayers("tex3d:n", layer(1.0, 1.0, 0.0, 0.1), None);
        let two = plainMaterial() |> Scene3d.withNormalLayers("tex3d:n", layer(1.0, 1.0, 0.0, 0.1), Some(layer(0.3, 2.7, 0.1, 0.0)));
        Assert.assertTrue(keyOf(one) != keyOf(two))

    /// 流れの速さだけが違う材質も鍵が違う。
    @Test
    def testScrollChangesTheKey(): Unit \ Assert =
        let slow = plainMaterial() |> Scene3d.withNormalLayers("tex3d:n", layer(1.0, 1.0, 0.0, 0.1), None);
        let fast = plainMaterial() |> Scene3d.withNormalLayers("tex3d:n", layer(1.0, 1.0, 0.0, 0.2), None);
        Assert.assertTrue(keyOf(slow) != keyOf(fast))

    /// scroll を 2 の累乗の分数（1/64 など）にした流れは、時刻 0 と 2^20 秒で offset が bit まで同じ（折り返しの後の値）。
    @Test
    def testPowerOfTwoScrollKeepsOffsetExactAfterLongPlay(): Unit \ Assert =
        let m = fieldsOf(plainMaterial() |> Scene3d.withNormalLayers("tex3d:n", layer(1.0, 1.0, 1.0 / 64.0, -1.0 / 64.0), Some(layer(0.5, 2.0, -1.0 / 32.0, 1.0 / 128.0))));
        let at = (t: Float64) -> Vector.toList(Scene3d.Internal.NormalLayers.uniformOf(m, t));
        Assert.assertEq(expected = at(0.0), at(1048576.0))

    /// ほかの scroll（0.02）は時刻が長くても 1e-9 の差で正しい折り返しの値になる。
    @Test
    def testOffsetStaysWithinTolerance(): Unit \ Assert =
        let a = Scene3d.Internal.NormalLayers.offsetOf(0.02, 25.0);
        let b = Scene3d.Internal.NormalLayers.offsetOf(0.02, 1048576.0);
        Assert.assertTrue(Float64.abs(a - 0.5) < 1.0e-9 and Float64.abs(b - 0.52) < 1.0e-9)

    /// 負の scroll も 0..1 に折り返す。
    @Test
    def testNegativeScrollWrapsIntoUnit(): Unit \ Assert =
        Assert.assertTrue(Float64.abs(Scene3d.Internal.NormalLayers.offsetOf(-0.25, 1.0) - 0.75) < 1.0e-12)

    /// 描き手へ渡す値の並び: offsets（1 通り目の x・y・2 通り目の x・y）・params（倍率 2 つ・強さ 2 つ）。2 通り目が無ければ (offset 0・倍率 1・強さ 0)。
    @Test
    def testValuesOrderAndAbsentSecondLayer(): Unit \ Assert =
        let both = fieldsOf(plainMaterial() |> Scene3d.withNormalLayers("tex3d:n", layer(0.5, 1.0, 0.25, 0.5), Some(layer(0.3, 2.5, 0.0, 0.125))));
        let one = fieldsOf(plainMaterial() |> Scene3d.withNormalLayers("tex3d:n", layer(0.5, 1.0, 0.25, 0.5), None));
        Assert.assertEq(expected = (0.25 :: 0.5 :: 0.0 :: 0.125 :: 1.0 :: 2.5 :: 0.5 :: 0.3 :: Nil, 0.25 :: 0.5 :: 0.0 :: 0.0 :: 1.0 :: 1.0 :: 0.5 :: 0.0 :: Nil),
                        (Vector.toList(Scene3d.Internal.NormalLayers.uniformOf(both, 1.0)), Vector.toList(Scene3d.Internal.NormalLayers.uniformOf(one, 1.0))))

    /// 流れの無い材質の値は 0 が 8 つ。
    @Test
    def testPlainMaterialHasZeroValues(): Unit \ Assert =
        Assert.assertEq(expected = List.repeat(8, 0.0), Vector.toList(Scene3d.Internal.NormalLayers.uniformOf(fieldsOf(plainMaterial()), 3.0)))
}
