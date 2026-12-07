// ShaderDoc の At（座標を渡して読む）と Triplanar（world の 3 面から読んで法線で混ぜる）の CPU の値・GLSL の読みの数・JSON の往復。
// 生の値を見たいので、読む場は α の席に置く（色の席は 0..1 に丸められる）。
mod TestShaderTriplanar {
    use ShaderDoc.Field
    use ShaderDoc.Shade
    use ShaderDoc.Out
    use ShaderDoc.Axis
    use ShaderDoc.TexChan

    def alphaSpec(f: Field): ShaderDoc.Spec =
        { name = "t", cycleRate = 0.0, bindings = Nil, out = Out.Fill({ shade = Shade.Solid({ r = 0.5, g = 0.5, b = 0.5 }), alpha = f }) }

    def c(v: Float64): Field = Field.Const(v)

    def uvU(): Field = Field.Uv({ axis = Axis.U })

    def uvV(): Field = Field.Uv({ axis = Axis.V })

    def v3(x: Float64, y: Float64, z: Float64): Vec3.Vec3 = { x = x, y = y, z = z }

    def alphaOf(rgba: (Float64, Float64, Float64, Float64)): Float64 =
        let (_, _, _, a) = rgba;
        a

    def alpha2(f: Field, u: Float64, v: Float64): Float64 =
        alphaOf(ShaderEval.evalCompiled(ShaderEval.compile(alphaSpec(f), Map.empty()), u, v, 0.0))

    def alpha3(f: Field, at: Vec3.Vec3, n: Vec3.Vec3): Float64 =
        let point = { world = at, normal = n, uv = { x = 0.0, y = 0.0 }, color = { r = 1.0, g = 1.0, b = 1.0 }, offset = Vec3.zero() };
        alphaOf(ShaderEval.evalCompiled3d(ShaderEval.compile(alphaSpec(f), Map.empty()), point, 0.0))

    def tri(scale: Float64, sharpness: Float64, of: Field): Field = Field.Triplanar({ scale = scale, sharpness = sharpness, of = of })

    def countOf(part: String, s: String): Int32 =
        (String.length(s) - String.length(String.replace(src = part, dst = "", s))) / String.length(part)

    def round3(x: Float64): Float64 = Float64.round(x * 1000.0) / 1000.0

    // ── At ──

    @Test
    def testAtReadsOfAtTheGivenU(): Unit \ Assert =
        Assert.assertEq(expected = 1.5, alpha2(Field.At({ u = c(1.5), v = c(0.5), of = uvU() }), 0.2, 0.3))

    @Test
    def testAtReadsOfAtTheGivenV(): Unit \ Assert =
        Assert.assertEq(expected = 0.5, alpha2(Field.At({ u = c(1.5), v = c(0.5), of = uvV() }), 0.2, 0.3))

    @Test
    def testAtEvaluatesTheCoordinatesAtTheOuterUv(): Unit \ Assert =
        Assert.assertEq(expected = 0.7, alpha2(Field.At({ u = uvV(), v = uvU(), of = uvU() }), 0.2, 0.7))

    @Test
    def testAtOfWorldMatchesAtWorld(): Unit \ Assert =
        let hash = Field.Hash1({ scale = 1.0, seed = 3, bucket = None });
        let byAt = Field.At({ u = Field.World({ axis = ShaderDoc.Axis3.X }), v = Field.World({ axis = ShaderDoc.Axis3.Z }), of = hash });
        Assert.assertEq(expected = alpha3(ShaderDoc.atWorld((ShaderDoc.Axis3.X, ShaderDoc.Axis3.Z), hash), v3(2.5, 1.0, 7.5), v3(0.0, 1.0, 0.0)),
                        alpha3(byAt, v3(2.5, 1.0, 7.5), v3(0.0, 1.0, 0.0)))

    // ── Triplanar ──

    @Test
    def testTriplanarOnTheFloorReadsXAsU(): Unit \ Assert =
        Assert.assertEq(expected = 1.0, alpha3(tri(0.5, 4.0, uvU()), v3(2.0, 3.0, 6.0), v3(0.0, 1.0, 0.0)))

    @Test
    def testTriplanarOnTheFloorReadsMinusZAsV(): Unit \ Assert =
        Assert.assertEq(expected = -3.0, alpha3(tri(0.5, 4.0, uvV()), v3(2.0, 3.0, 6.0), v3(0.0, 1.0, 0.0)))

    @Test
    def testTriplanarOnAnEastWallReadsZAsU(): Unit \ Assert =
        Assert.assertEq(expected = 3.0, alpha3(tri(0.5, 4.0, uvU()), v3(2.0, 3.0, 6.0), v3(1.0, 0.0, 0.0)))

    @Test
    def testTriplanarOnANorthWallReadsMinusYAsV(): Unit \ Assert =
        Assert.assertEq(expected = -1.5, alpha3(tri(0.5, 4.0, uvV()), v3(2.0, 3.0, 6.0), v3(0.0, 0.0, -1.0)))

    @Test
    def testTriplanarHalfwayAveragesTwoFaces(): Unit \ Assert =
        let n = v3(0.7071067811865476, 0.7071067811865476, 0.0);
        Assert.assertEq(expected = 2.0, round3(alpha3(tri(0.5, 4.0, uvU()), v3(2.0, 3.0, 6.0), n)))

    @Test
    def testTriplanarSharpnessFavoursTheNearestFace(): Unit \ Assert =
        let n = v3(0.8, 0.6, 0.0);
        Assert.assertEq(expected = true, alpha3(tri(0.5, 8.0, uvU()), v3(2.0, 3.0, 6.0), n) > alpha3(tri(0.5, 1.0, uvU()), v3(2.0, 3.0, 6.0), n))

    @Test
    def testTriplanarOn2dSurfaceIsZero(): Unit \ Assert =
        Assert.assertEq(expected = 0.0, alpha2(tri(0.5, 4.0, c(1.0)), 0.5, 0.5))

    @Test
    def testTriplanarUsesWorld3d(): Unit \ Assert =
        Assert.assertEq(expected = true, ShaderDoc.usesWorld3d(alphaSpec(tri(1.0, 4.0, c(1.0)))))

    @Test
    def testTriplanarDeclaresTheDivHelper(): Unit \ Assert =
        Assert.assertEq(expected = true, ShaderDoc.usesDiv(alphaSpec(tri(1.0, 4.0, c(1.0)))))

    @Test
    def testTriplanarTextureCountsAsOnePair(): Unit \ Assert =
        Assert.assertEq(expected = ("a", ShaderDoc.FilterMode.Nearest) :: Nil,
                        ShaderDoc.materialTexReads(alphaSpec(tri(1.0, 4.0, Field.Tex({ name = "a", chan = TexChan.R }))), None, None))

    @Test
    def testTriplanarGlslReadsTheTextureThreeTimes(): Unit \ Assert =
        let fns = ShaderGen.compile3d(alphaSpec(tri(1.0, 4.0, Field.Tex({ name = "a", chan = TexChan.R }))), None, None, false)#functions;
        Assert.assertEq(expected = 3, countOf("sg_texMip(uTex0", fns))

    @Test
    def testTriplanarRgbSharesTheThreeReads(): Unit \ Assert =
        let t = (chan: TexChan) -> tri(1.0, 4.0, Field.Tex({ name = "a", chan = chan }));
        let spec = { name = "t", cycleRate = 0.0, bindings = Nil,
                     out = Out.Fill({ shade = Shade.Rgb({ r = t(TexChan.R), g = t(TexChan.G), b = t(TexChan.B) }), alpha = c(1.0) }) };
        Assert.assertEq(expected = 3, countOf("sg_texMip(uTex0", ShaderGen.compile3d(spec, None, None, false)#functions))

    // ── JSON ──

    def roundTrip(f: Field): Bool =
        let spec = alphaSpec(f);
        ShaderJson.parse(ShaderJson.toJson(spec)) |> Result.toOption |> Option.map(back -> ShaderGen.eqSpec(spec, back)) |> Option.getWithDefault(false)

    @Test
    def testJsonRoundTripAt(): Unit \ Assert =
        Assert.assertEq(expected = true, roundTrip(Field.At({ u = Field.World({ axis = ShaderDoc.Axis3.X }), v = c(0.5), of = Field.Tex({ name = "a", chan = TexChan.G }) })))

    @Test
    def testJsonRoundTripTriplanar(): Unit \ Assert =
        Assert.assertEq(expected = true, roundTrip(tri(0.25, 6.0, Field.Tex({ name = "a", chan = TexChan.B }))))

    @Test
    def testJsonTriplanarDefaults(): Unit \ Assert =
        let text = "{\"name\":\"t\",\"out\":{\"kind\":\"fill\",\"shade\":{\"kind\":\"solid\",\"color\":\"#808080\"},\"alpha\":{\"kind\":\"triplanar\",\"of\":{\"kind\":\"const\",\"value\":1}}}}";
        let alpha = Util.Json.parse(text) |> Result.toOption |> Option.flatMap(j -> ShaderJson.parse(j) |> Result.toOption) |> Option.map(sp -> match sp#out {
            case Out.Fill(fl) => ShaderGen.eqSpec(alphaSpec(fl#alpha), alphaSpec(tri(1.0, 4.0, c(1.0))))
        });
        Assert.assertEq(expected = Some(true), alpha)
}
