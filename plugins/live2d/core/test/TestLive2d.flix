// TestLive2d — Live2dCore.runMock と Live2dBatch のユニットテスト（Core バイナリ不要）。

mod TestLive2d {
    use Assert.{assertEq, assertTrue}

    def sampleMeta(): Live2dCore.ModelMeta = {
        coreVersion = 1,
        canvas = { width = 1000.0, height = 1000.0, originX = 500.0, originY = 500.0, pixelsPerUnit = 1000.0 },
        parameters = Vector#{
            { index = 0, id = "ParamAngleX", minValue = -30.0, maxValue = 30.0, defaultValue = 0.0 }
        },
        partIds = Vector#{"PartBody"},
        drawableIds = Vector#{"D0", "D1", "D2"}
    }

    def triDrawable(idx: Int32, tex: Int32, order: Int32, visible: Bool, blend: Live2dCore.BlendMode, xOff: Float64): Live2dCore.Drawable = {
        index = idx,
        textureIndex = tex,
        renderOrder = order,
        isVisible = visible,
        isDoubleSided = true,
        maskMode = Live2dCore.MaskMode.Normal,
        blend = blend,
        opacity = 1.0,
        multiplyR = 1.0,
        multiplyG = 1.0,
        multiplyB = 1.0,
        maskIndices = Vector#{},
        vertexX = Vector#{xOff, xOff + 0.5, xOff},
        vertexY = Vector#{0.0, 0.0, 0.5},
        uvX = Vector#{0.0, 1.0, 0.0},
        uvY = Vector#{0.0, 0.0, 1.0},
        indices = Vector#{0, 1, 2}
    }

    @Test
    def testMockLoadAndParamMap(): Unit \ Assert =
        let meta = sampleMeta();
        let res = Live2dCore.runMock(meta, _ -> Vector#{}, () -> Live2dCore.loadEvaluator(Vector#{}));
        match res {
            case Ok(ev) =>
                let pm = Live2dCore.paramIndexMap(Live2dCore.metaOf(ev));
                assertEq(expected = Some(0), Map.get("ParamAngleX", pm))
            case Err(_) =>
                assertTrue(false)
        }

    @Test
    def testBatchMergesAdjacentSameKeyAndOffsetsIndices(): Unit \ Assert =
        let d0 = triDrawable(0, 0, 10, true, Live2dCore.BlendMode.Normal, 0.0);
        let d1 = triDrawable(1, 0, 20, true, Live2dCore.BlendMode.Normal, 0.1);
        let dHidden = triDrawable(2, 0, 15, false, Live2dCore.BlendMode.Normal, 0.2);
        let dAdd = triDrawable(3, 0, 30, true, Live2dCore.BlendMode.Add, 0.3);
        let place: Live2dBatch.Placement = { centerX = 100.0, centerY = 200.0, scale = 100.0 };
        let batches = Live2dBatch.buildBatches(place, Vector#{dAdd, d1, dHidden, d0});
        match batches {
            case b0 :: b1 :: Nil =>
                assertEq(expected = 6, List.length(b0#vertices));
                assertEq(expected = Vector#{0, 1, 2, 3, 4, 5}, b0#triangles);
                assertEq(expected = Live2dCore.BlendMode.Add, b1#blend);
                assertEq(expected = 3, List.length(b1#vertices))
            case _ =>
                assertTrue(false)
        }

    @Test
    def testCoordinateAndUvFlip(): Unit \ Assert =
        let d0 = triDrawable(0, 0, 0, true, Live2dCore.BlendMode.Normal, 0.0);
        let place: Live2dBatch.Placement = { centerX = 100.0, centerY = 200.0, scale = 100.0 };
        match Live2dBatch.buildBatches(place, Vector#{d0}) {
            case b :: Nil =>
                match b#vertices {
                    case v0 :: _ :: v2 :: Nil =>
                        assertEq(expected = 100.0, v0#x);
                        assertEq(expected = 200.0, v0#y);
                        assertEq(expected = 1.0, v0#v);
                        assertEq(expected = 100.0, v2#x);
                        assertEq(expected = 150.0, v2#y);
                        assertEq(expected = 0.0, v2#v)
                    case _ => assertTrue(false)
                }
            case _ => assertTrue(false)
        }
}
