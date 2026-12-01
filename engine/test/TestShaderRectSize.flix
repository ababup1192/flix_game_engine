// ShaderDoc.Field.RectSize（面の大きさの場）と ShaderDoc.bayer4 / bayer8（Bayer のしきい値の木）のテスト。
// GLSL・WGSL は字で、描き出し（ShaderEval）は値で、実機の GL・WebGPU との一致は gl-parity（bench/gl_parity の WgslRows）が見る。
mod TestShaderRectSize {
    use ShaderDoc.{Field, Shade, Out, Axis, BinOp}

    def grey(): Color = { r = 0.5, g = 0.5, b = 0.5 }

    def alphaSpec(f: Field): ShaderDoc.Spec =
        { name = "t", cycleRate = 0.0, bindings = Nil, out = Out.Fill({ shade = Shade.Solid(grey()), alpha = f }) }

    def rectU(): Field = Field.RectSize({ axis = Axis.U })

    def rectV(): Field = Field.RectSize({ axis = Axis.V })

    /// 面の左上から数えた px の場（Uv × RectSize）。
    def pxU(): Field = Field.Bin({ op = BinOp.Mul, a = Field.Uv({ axis = Axis.U }), b = rectU() })

    def pxV(): Field = Field.Bin({ op = BinOp.Mul, a = Field.Uv({ axis = Axis.V }), b = rectV() })

    /// 面の大きさ size で、uv の位置の α。
    def alphaAt(size: Vec2.Vec2, f: Field, uv: Vec2.Vec2): Float64 =
        ShaderEval.evalAlpha(ShaderDoc.Internal.bindRectSize(size, alphaSpec(f)), uv, 0.0)

    @Test
    def testGlslFragmentDeclaresURectSizeOnlyWhenRead(): Unit \ Assert =
        let used = ShaderGen.compile(alphaSpec(rectV()));
        let unused = ShaderGen.compile(alphaSpec(Field.Const(1.0)));
        Assert.assertEq(expected = (true, true, false),
            (String.contains(substr = "uniform vec2 uRectSize;\n", used), String.contains(substr = "uRectSize.y", used),
             String.contains(substr = "uRectSize", unused)))

    @Test
    def testWgslReadsTheRectSlotsFromSg(): Unit \ Assert =
        let wgsl = ShaderGen.Wgsl.compile(alphaSpec(Field.Bin({ op = BinOp.Add, a = rectU(), b = rectV() })))#module;
        Assert.assertEq(expected = (true, true),
            (String.contains(substr = "sg.uRectSizeX", wgsl), String.contains(substr = "sg.uRectSizeY", wgsl)))

    @Test
    def testBindRectSizeReplacesEachAxisWithThatSidesLength(): Unit \ Assert =
        let size = { x = 96.0, y = 48.0 };
        Assert.assertEq(expected = (96.0, 48.0),
            (alphaAt(size, rectU(), { x = 0.3, y = 0.3 }), alphaAt(size, rectV(), { x = 0.3, y = 0.3 })))

    @Test
    def testUsesRectSizeLooksInsideChildren(): Unit \ Assert =
        let inner = Field.Un({ op = ShaderDoc.UnOp.Fract, of = pxU() });
        Assert.assertEq(expected = (true, false),
            (ShaderDoc.Internal.usesRectSize(alphaSpec(inner)), ShaderDoc.Internal.usesRectSize(ShaderDoc.demoSurface())))

    @Test
    def testRectSizeSurvivesAJsonRoundTrip(): Unit \ Assert =
        let spec = alphaSpec(Field.Bin({ op = BinOp.Add, a = rectU(), b = rectV() }));
        let same = match ShaderJson.parse(ShaderJson.toJson(spec)) {
            case Ok(back) => ShaderGen.eqSpec(spec, back)
            case Err(_)   => false
        };
        Assert.assertEq(expected = true, same)

    @Test
    def testRectSizeAxesHaveDifferentKeys(): Unit \ Assert =
        Assert.assertEq(expected = false, ShaderGen.eqSpec(alphaSpec(rectU()), alphaSpec(rectV())))

    @Test
    def testMaterialThatReadsRectSizeIsFlagged(): Unit \ Assert =
        let glow = Shade.Rgb({ r = rectU(), g = Field.Const(0.0), b = Field.Const(0.0) });
        Assert.assertEq(expected = (true, true, false),
            (ShaderDoc.Internal.materialUsesRectSize(alphaSpec(rectU()), None, None),
             ShaderDoc.Internal.materialUsesRectSize(alphaSpec(Field.Const(1.0)), Some(glow), None),
             ShaderDoc.Internal.materialUsesRectSize(alphaSpec(Field.Const(1.0)), None, None)))

    // ── Bayer ──

    /// 座標 (x, y) の中央の少し先（整数部が x・y になる点）で、木の値を Dither の表と比べた時の食い違いの数。
    def mismatches(tree: (Field, Field) -> Field, table: (Int32, Int32) -> Float64, xs: List[Int32], ys: List[Int32]): Int32 =
        xs |> List.flatMap(x -> ys |> List.map(y -> (x, y)))
           |> List.count(p -> {
               let (x, y) = p;
               let at = ShaderEval.evalField(tree(Field.Const(Int32.toFloat64(x) + 0.3), Field.Const(Int32.toFloat64(y) + 0.7)), { x = 0.0, y = 0.0 }, 0.0);
               Float64.abs(at - table(x, y)) > 0.000000001
           })

    @Test
    def testBayer4TreeMatchesDitherTableOnEveryCell(): Unit \ Assert =
        Assert.assertEq(expected = 0,
            mismatches(ShaderDoc.bayer4, Dither.bayer4, List.range(-9, 20), List.range(-9, 20)))

    @Test
    def testBayer8TreeMatchesDitherTableOnEveryCell(): Unit \ Assert =
        Assert.assertEq(expected = 0,
            mismatches(ShaderDoc.bayer8, Dither.bayer8, List.range(-17, 40), List.range(-17, 40)))

    /// 面の大きさが違っても、design の px が同じなら目は同じ（uv は px の中央）。
    @Test
    def testBayer4OnTwoDifferentlySizedSurfacesAgreesPerDesignPixel(): Unit \ Assert =
        let tree = ShaderDoc.bayer4(pxU(), pxV());
        let small = { x = 64.0, y = 32.0 };
        let large = { x = 200.0, y = 100.0 };
        let at = (size: Vec2.Vec2, x: Int32, y: Int32) ->
            alphaAt(size, tree, { x = (Int32.toFloat64(x) + 0.5) / size#x, y = (Int32.toFloat64(y) + 0.5) / size#y });
        let cells = List.range(0, 16) |> List.flatMap(x -> List.range(0, 16) |> List.map(y -> (x, y)));
        let differing = cells |> List.count(p -> {
            let (x, y) = p;
            Float64.abs(at(small, x, y) - at(large, x, y)) > 0.000000001 or Float64.abs(at(small, x, y) - Dither.bayer4(x, y)) > 0.000000001
        });
        Assert.assertEq(expected = 0, differing)
}
