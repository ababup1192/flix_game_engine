// TestRender3dUniformRetain — 光の uniform は、プログラムが前に受け取った値と同じなら GL を呼ばず、
// 値が変わった時・別のプログラム・組み直したプログラムでは差し直す事を、呼び出しを控える偽の GL で固定する。
mod Render3d.TestUniformRetain {
    import fge.gl.GlContext
    use Render3d.FakeGl.{freshRecorded, recordingGl, recordingGlWithLocationBase, timesCalled}
    use Render3d.Light.{lightDataOf}
    use Render3d.GlLight.{putLights}
    use Render3d.Uniforms.{R3dUniform, locationsOf, put1f, putChanged1f}

    /// 光の uniform のうち、このテストが宣言するもの（ambient・hemisphere・toonSteps・psx の 4 つ）。
    def sources(): List[String] =
        "uniform vec3 uAmbient;\nuniform float uHemisphere;\nuniform int uToonSteps;\nuniform vec4 uPsx;" :: Nil

    def lights(): Render3d.LightData \ IO = lightDataOf(Render3d.FakeGl.sceneOf(Nil), 0)

    /// 偽の GL へ渡した uniform* の呼び出しの数。
    def uniformCalls(log: Render3d.FakeGl.Recorded): Int32 \ IO = unsafe { Read[Global], Write[Global] } as IO {
        Ref.get(log#calls) |> List.count(name -> String.startsWith(prefix = "uniform", name))
    }

    // 同じ光を続けて渡すと、2 回目は GL の uniform を 1 本も呼ばない。
    @Test
    def testSameLightsAreNotPutAgain(): Unit \ {Assert, IO} =
        let log = freshRecorded();
        let gl = recordingGl(log);
        let locs = locationsOf(gl, 2, sources());
        putLights(gl, locs, lights());
        let first = uniformCalls(log);
        putLights(gl, locs, lights());
        Assert.assertEq(expected = (4, 4), (first, uniformCalls(log)))

    // 値が変わった欄だけ差し直す（ambient の 3 つ組だけ変えると uniform3fv が 1 回増える）。
    @Test
    def testChangedValueIsPutAlone(): Unit \ {Assert, IO} = unsafe { Read[Global], Write[Global] } as IO {
        let log = freshRecorded();
        let gl = recordingGl(log);
        let locs = locationsOf(gl, 2, sources());
        let d = lights();
        putLights(gl, locs, d);
        let before = uniformCalls(log);
        putLights(gl, locs, { ambient = Array#{ 0.25f32, 0.5f32, 0.75f32 } @ Global | d });
        Assert.assertEq(expected = (1, 2), (uniformCalls(log) - before, timesCalled("uniform3fv", log)))
    }

    // 整数の欄（toonSteps）も、変わった時だけ差し直す。
    @Test
    def testChangedIntIsPut(): Unit \ {Assert, IO} =
        let log = freshRecorded();
        let gl = recordingGl(log);
        let locs = locationsOf(gl, 2, sources());
        let d = lights();
        putLights(gl, locs, d);
        putLights(gl, locs, { toonSteps = d#toonSteps + 3 | d });
        Assert.assertEq(expected = 2, timesCalled("uniform1i", log))

    // 渡した配列を後から書き換えて同じ配列を渡し直しても、変わった値として差し直す（控えは値の写しで、配列そのものではない）。
    @Test
    def testMutatedArrayIsPutAgain(): Unit \ {Assert, IO} = unsafe { Read[Global], Write[Global] } as IO {
        let log = freshRecorded();
        let gl = recordingGl(log);
        let locs = locationsOf(gl, 2, sources());
        let d = lights();
        putLights(gl, locs, d);
        Array.put(0.5f32, 1, d#ambient);
        putLights(gl, locs, d);
        Assert.assertEq(expected = 2, timesCalled("uniform3fv", log))
    }

    // 0 と -0 は別の値として差し直す。
    @Test
    def testNegativeZeroIsPutAgain(): Unit \ {Assert, IO} =
        let log = freshRecorded();
        let gl = recordingGl(log);
        let locs = locationsOf(gl, 2, sources());
        let d = lights();
        putLights(gl, locs, { hemisphere = 0.0f32 | d });
        putLights(gl, locs, { hemisphere = -1.0f32 * 0.0f32 | d });
        Assert.assertEq(expected = 2, timesCalled("uniform1f", log))

    // プログラムごとに控える: 別のプログラム（別の UniformLocations）へは同じ光でも差し、元のプログラムへ戻っても差し直さない。
    @Test
    def testEachProgramKeepsItsOwnValues(): Unit \ {Assert, IO} =
        let log = freshRecorded();
        let gl = recordingGl(log);
        let a = locationsOf(gl, 2, sources());
        let b = locationsOf(gl, 3, sources());
        let d = lights();
        putLights(gl, a, d);
        putLights(gl, b, d);
        let both = uniformCalls(log);
        putLights(gl, a, d);
        putLights(gl, b, d);
        Assert.assertEq(expected = (8, 8), (both, uniformCalls(log)))

    // プログラムを組み直す（新しい UniformLocations になる）と、同じ光でも差し直す。
    @Test
    def testRebuiltProgramPutsAgain(): Unit \ {Assert, IO} =
        let log = freshRecorded();
        let gl = recordingGl(log);
        let d = lights();
        putLights(gl, locationsOf(gl, 2, sources()), d);
        putLights(gl, locationsOf(gl, 2, sources()), d);
        Assert.assertEq(expected = 8, uniformCalls(log))

    // 控えを使わない put1f で差した後は、同じ値でも putChanged1f が差し直す（GL の値が控えと違う可能性があるため）。
    @Test
    def testPlainPutDropsRetainedValue(): Unit \ {Assert, IO} =
        let log = freshRecorded();
        let gl = recordingGl(log);
        let locs = locationsOf(gl, 2, sources());
        putChanged1f(gl, locs, R3dUniform.Hemisphere, 0.5f32);
        put1f(gl, locs, R3dUniform.Hemisphere, 0.9f32);
        putChanged1f(gl, locs, R3dUniform.Hemisphere, 0.5f32);
        Assert.assertEq(expected = 3, timesCalled("uniform1f", log))

    // 宣言していない handle への putChanged は何も呼ばず、控えも作らない。
    @Test
    def testUndeclaredHandleIsIgnored(): Unit \ {Assert, IO} =
        let log = freshRecorded();
        let gl = recordingGl(log);
        let locs = locationsOf(gl, 2, sources());
        putChanged1f(gl, locs, R3dUniform.Curve, 0.5f32);
        Assert.assertEq(expected = 0, uniformCalls(log))

    // location が 21 億台でも控えは宣言の数で足りる（location を添字にすると配列が作れず落ちる）。差す・差さないも変わらない。
    @Test
    def testHugeLocationsStillRetain(): Unit \ {Assert, IO} =
        let log = freshRecorded();
        let gl = recordingGlWithLocationBase(log, 2000000000);
        let locs = locationsOf(gl, 2, sources());
        putLights(gl, locs, lights());
        putLights(gl, locs, lights());
        Assert.assertEq(expected = 4, uniformCalls(log))
}

mod Render3d.Uniforms.TestSlots {
    use Render3d.Uniforms.{R3dUniform, plainHandles, fixedSlot, locationsWith, locationOf}

    @Test
    def testSlotOrderAndSparseLocations(): Unit \ {Assert, IO} =
        List.forEach(e -> {
            let (index, u) = e;
            Assert.assertEq(expected = index, fixedSlot(u))
        }, List.zipWithIndex(plainHandles()));
        let table = locationsWith(List.toMap((R3dUniform.Ambient, 9) :: (R3dUniform.Param(177), 33) :: Nil));
        Assert.assertEq(expected = Some(9), Option.map(fst, locationOf(R3dUniform.Ambient, table)));
        Assert.assertEq(expected = Some(33), Option.map(fst, locationOf(R3dUniform.Param(177), table)));
        Assert.assertEq(expected = None, locationOf(R3dUniform.Eye, table));
        Assert.assertEq(expected = None, locationOf(R3dUniform.Param(178), table))
}
