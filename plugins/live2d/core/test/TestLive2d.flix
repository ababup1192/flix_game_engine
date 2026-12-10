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
                        assertEq(expected = 100.0, v0#pos#x);
                        assertEq(expected = 200.0, v0#pos#y);
                        assertEq(expected = 1.0, v0#uv#y);
                        assertEq(expected = 100.0, v2#pos#x);
                        assertEq(expected = 150.0, v2#pos#y);
                        assertEq(expected = 0.0, v2#uv#y)
                    case _ => assertTrue(false)
                }
            case _ => assertTrue(false)
        }

    @Test
    def testPose3ParseAndExclusivePartSwitch(): Unit \ Assert =
        let json = "{\"Type\":\"Live2D Pose\",\"FadeInTime\":0.5,\"Groups\":[[{\"Id\":\"PartArmA\",\"Link\":[]},{\"Id\":\"PartArmB\",\"Link\":[]}]]}";
        match Live2dPose.parse(json) {
            case Err(_) => assertTrue(false)
            case Ok(doc) =>
                let partMap = Map#{"PartArmA" => 0, "PartArmB" => 1};
                // モーション指定なし → 先頭 PartArmA=1.0, PartArmB=0.0
                let res0 = Live2dPose.resolvePartOpacities(doc, partMap, Map.empty());
                assertEq(expected = Vector#{(0, 1.0), (1, 0.0)}, res0);
                // モーションで PartArmB=1.0 指定 → PartArmA=0.0, PartArmB=1.0
                let res1 = Live2dPose.resolvePartOpacities(doc, partMap, Map#{"PartArmB" => 1.0});
                assertEq(expected = Vector#{(0, 0.0), (1, 1.0)}, res1)
        }

    @Test
    def testMotion3ParseAndLinearBezierEval(): Unit \ Assert =
        let json = "{\"Version\":3,\"Meta\":{\"Duration\":2.0,\"Fps\":30.0,\"Loop\":true},\"Curves\":[{\"Target\":\"Parameter\",\"Id\":\"ParamAngleX\",\"Segments\":[0,0,0,1,10,2,2,20]}]}";
        match Live2dMotion.parse(json) {
            case Err(_) => assertTrue(false)
            case Ok(clip) =>
                let sHalf = Live2dMotion.sampleAt(clip, 0.5);
                assertEq(expected = Some(5.0), Map.get("ParamAngleX", sHalf#params));
                let sStep = Live2dMotion.sampleAt(clip, 1.5);
                assertEq(expected = Some(10.0), Map.get("ParamAngleX", sStep#params))
        }

    @Test
    def testPhysics3ParseAndStepProducesSway(): Unit \ Assert =
        let json = "{\"Version\":3,\"PhysicsSettings\":[{\"Id\":\"P1\",\"Input\":[{\"Source\":{\"Target\":\"Parameter\",\"Id\":\"ParamAngleX\"},\"Weight\":100,\"Type\":\"X\",\"Reflect\":false}],\"Output\":[{\"Destination\":{\"Target\":\"Parameter\",\"Id\":\"ParamHairFront\"},\"VertexIndex\":1,\"Scale\":1.5,\"Weight\":100,\"Type\":\"Angle\",\"Reflect\":false}],\"Vertices\":[{\"Mobility\":1,\"Delay\":1,\"Acceleration\":1,\"Radius\":0},{\"Mobility\":0.95,\"Delay\":0.9,\"Acceleration\":1.5,\"Radius\":3}]}]}";
        match Live2dPhysics.parse(json) {
            case Err(_) => assertTrue(false)
            case Ok(doc) =>
                let st0 = Live2dPhysics.initialState(doc);
                let (st1, _o1) = Live2dPhysics.step(doc, Map#{"ParamAngleX" => 30.0}, 0.016, st0);
                let (_st2, o2) = Live2dPhysics.step(doc, Map#{"ParamAngleX" => 30.0}, 0.016, st1);
                let sway = Option.getWithDefault(0.0, Map.get("ParamHairFront", o2));
                assertTrue(sway > 0.0)
        }

    @Test
    def testMaskAtlasPacksUniqueGroupsIntoChannels(): Unit \ Assert =
        let maskA = triDrawable(0, 0, 1, true, Live2dCore.BlendMode.Normal, 0.0);
        let maskB = triDrawable(1, 0, 2, true, Live2dCore.BlendMode.Normal, 0.2);
        let masked1 = { maskIndices = Vector#{0} | triDrawable(2, 0, 3, true, Live2dCore.BlendMode.Normal, 0.0) };
        let masked2 = { maskIndices = Vector#{0} | triDrawable(3, 0, 4, true, Live2dCore.BlendMode.Normal, 0.1) };
        let masked3 = { maskIndices = Vector#{1} | triDrawable(4, 0, 5, true, Live2dCore.BlendMode.Normal, 0.2) };
        let ds = Vector#{maskA, maskB, masked1, masked2, masked3};
        let pl = { centerX = 320.0, centerY = 360.0, scale = 200.0 };
        let plan = Live2dMask.buildPlan(640.0, 720.0, pl, ds);
        let ch0 = Map.get(Vector#{0}, plan#slots) |> Option.map(s -> s#channel);
        let ch1 = Map.get(Vector#{1}, plan#slots) |> Option.map(s -> s#channel);
        assertEq(expected = (Some(Live2dMask.MaskChannel.Red), Some(Live2dMask.MaskChannel.Green), 2),
                 (ch0, ch1, List.length(plan#draws)))
}
