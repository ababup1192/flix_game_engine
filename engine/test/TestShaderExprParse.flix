// ShaderDoc の式の字: 字の区切り・式の木・型（数・vec2・色）・誤りの文・version の上限。
mod TestShaderExprParse {
    use ShaderJson.Internal.ExprLower.Ctx
    use ShaderJson.Internal.ExprLower.Prop

    def ctxWith(props: Map[String, Prop], shared: Set[String]): Ctx =
        { props = props, shared = shared, palette = Map#{ "sky" => { r = 0.2, g = 0.4, b = 0.6 } }, cycleRate = 0.0 }

    def ctx0(): Ctx = ctxWith(Map.empty(), Set.empty())

    def ctxProps(): Ctx =
        ctxWith(Map#{ "grass"    => Prop.PColor("#7aa04a"),
                      "rockFrom" => Prop.PNum(numJson("0.24"), 0.24) }, Set#{ "slope" })

    def numJson(s: String): Util.Json.Json =
        Util.Json.parse(s) |> Result.getWithDefault(Util.Json.Json.JNull)

    /// 場の欄に置いた式を JSON の字（成功）か誤りの文（失敗）にする。
    def field(ctx: Ctx, place: String, src: String): String =
        match ShaderJson.Internal.ExprLower.lowerFieldSrc(ctx, src) {
            case Ok(j)  => Util.Json.toCompactString(j)
            case Err(e) => ShaderJson.Internal.ExprParser.message(place, src, e)
        }

    def shade(ctx: Ctx, src: String): String =
        match ShaderJson.Internal.ExprLower.lowerShadeSrc(ctx, src) {
            case Ok(j)  => Util.Json.toCompactString(j)
            case Err(e) => ShaderJson.Internal.ExprParser.message("out.shade", src, e)
        }

    def jsonOf(text: String): String =
        Util.Json.parse(text) |> Result.map(Util.Json.toCompactString) |> Result.getWithDefault("bad json")

    // ── 字の区切りと式の木 ─────────────────────────────────

    @Test
    def testNumberIsConst(): Unit \ Assert =
        Assert.assertEq(expected = jsonOf("{\"kind\":\"const\",\"value\":0.25}"), field(ctx0(), "out.alpha", "0.25"))

    @Test
    def testNegativeNumberIsOneConst(): Unit \ Assert =
        Assert.assertEq(expected = jsonOf("{\"kind\":\"const\",\"value\":-0.008}"), field(ctx0(), "out.alpha", "-0.008"))

    @Test
    def testNegatedParenIsNeg(): Unit \ Assert =
        Assert.assertEq(expected = jsonOf("{\"kind\":\"math1\",\"op\":\"neg\",\"of\":{\"kind\":\"const\",\"value\":0.008}}"),
                        field(ctx0(), "out.alpha", "-(0.008)"))

    @Test
    def testMultiplyBindsTighterThanAdd(): Unit \ Assert =
        Assert.assertEq(expected = jsonOf("{\"kind\":\"math2\",\"op\":\"add\",\"a\":{\"kind\":\"uv\",\"axis\":\"u\"},\"b\":{\"kind\":\"math2\",\"op\":\"mul\",\"a\":{\"kind\":\"uv\",\"axis\":\"v\"},\"b\":{\"kind\":\"const\",\"value\":2}}}"),
                        field(ctx0(), "out.alpha", "uv.x + uv.y * 2"))

    @Test
    def testSubtractIsLeftAssociative(): Unit \ Assert =
        Assert.assertEq(expected = jsonOf("{\"kind\":\"math2\",\"op\":\"sub\",\"a\":{\"kind\":\"math2\",\"op\":\"sub\",\"a\":{\"kind\":\"const\",\"value\":1},\"b\":{\"kind\":\"const\",\"value\":2}},\"b\":{\"kind\":\"const\",\"value\":3}}"),
                        field(ctx0(), "out.alpha", "1 - 2 - 3"))

    @Test
    def testFbmNamedArgs(): Unit \ Assert =
        Assert.assertEq(expected = jsonOf("{\"kind\":\"fbm\",\"octaves\":3,\"scale\":4.0,\"seed\":22}"),
                        field(ctx0(), "out.alpha", "fbm(uv, octaves: 3, scale: 4.0, seed: 22)"))

    @Test
    def testOneMinusIsMath1(): Unit \ Assert =
        Assert.assertEq(expected = jsonOf("{\"kind\":\"math1\",\"op\":\"oneMinus\",\"of\":{\"kind\":\"normal\",\"axis\":\"y\"}}"),
                        field(ctx0(), "out.alpha", "oneMinus(normal.y)"))

    @Test
    def testClampZeroOneIsSaturate(): Unit \ Assert =
        Assert.assertEq(expected = jsonOf("{\"kind\":\"math1\",\"op\":\"sat\",\"of\":{\"kind\":\"uv\",\"axis\":\"u\"}}"),
                        field(ctx0(), "out.alpha", "clamp(uv.x, 0, 1)"))

    @Test
    def testMixWithNumberIsMix(): Unit \ Assert =
        Assert.assertEq(expected = jsonOf("{\"kind\":\"mix\",\"a\":{\"kind\":\"uv\",\"axis\":\"u\"},\"b\":{\"kind\":\"uv\",\"axis\":\"v\"},\"t\":0.25}"),
                        field(ctx0(), "out.alpha", "mix(uv.x, uv.y, 0.25)"))

    @Test
    def testMixWithFieldIsBlend(): Unit \ Assert =
        Assert.assertEq(expected = jsonOf("{\"kind\":\"blend\",\"a\":{\"kind\":\"const\",\"value\":0},\"b\":{\"kind\":\"const\",\"value\":1},\"by\":{\"kind\":\"uv\",\"axis\":\"u\"}}"),
                        field(ctx0(), "out.alpha", "mix(0, 1, uv.x)"))

    @Test
    def testPropertyFoldsInNumberOnlySlot(): Unit \ Assert =
        Assert.assertEq(expected = jsonOf("{\"kind\":\"smoothstep\",\"lo\":0.24,\"hi\":0.33999999999999997,\"of\":{\"kind\":\"use\",\"name\":\"slope\"}}"),
                        field(ctxProps(), "out.alpha", "smoothstep(rockFrom, rockFrom + 0.1, slope)"))

    // ── 座標の下ろし方 ────────────────────────────────────

    @Test
    def testWarpThenScaleNestsScaledInside(): Unit \ Assert =
        Assert.assertEq(expected = jsonOf("{\"kind\":\"warp\",\"amount\":0.1,\"scale\":2,\"seed\":1,\"of\":{\"kind\":\"scaled\",\"factor\":5,\"scroll\":{\"x\":0.0,\"y\":0.0},\"of\":{\"kind\":\"worley\",\"scale\":1,\"seed\":2,\"out\":\"f1\"}}}"),
                        field(ctx0(), "out.alpha", "worley(warp(uv, amount: 0.1, scale: 2, seed: 1) * 5, scale: 1, seed: 2, out: 'f1')"))

    @Test
    def testScaleThenWarpNestsWarpInside(): Unit \ Assert =
        Assert.assertEq(expected = jsonOf("{\"kind\":\"scaled\",\"factor\":5,\"scroll\":{\"x\":0.0,\"y\":0.0},\"of\":{\"kind\":\"warp\",\"amount\":0.1,\"scale\":2,\"seed\":1,\"of\":{\"kind\":\"fbm\",\"octaves\":1,\"scale\":1,\"seed\":0}}}"),
                        field(ctx0(), "out.alpha", "fbm(warp(uv * 5, amount: 0.1, scale: 2, seed: 1), octaves: 1, scale: 1, seed: 0)"))

    @Test
    def testWarpPlusUvFallsBackToAt(): Unit \ Assert =
        Assert.assertEq(expected = jsonOf("{\"kind\":\"at\",\"u\":{\"kind\":\"math2\",\"op\":\"add\",\"a\":{\"kind\":\"warp\",\"amount\":0.1,\"scale\":2,\"seed\":1,\"of\":{\"kind\":\"uv\",\"axis\":\"u\"}},\"b\":{\"kind\":\"uv\",\"axis\":\"u\"}},\"v\":{\"kind\":\"math2\",\"op\":\"add\",\"a\":{\"kind\":\"warp\",\"amount\":0.1,\"scale\":2,\"seed\":1,\"of\":{\"kind\":\"uv\",\"axis\":\"v\"}},\"b\":{\"kind\":\"uv\",\"axis\":\"v\"}},\"of\":{\"kind\":\"fbm\",\"octaves\":1,\"scale\":1,\"seed\":0}}"),
                        field(ctx0(), "out.alpha", "fbm(warp(uv, amount: 0.1, scale: 2, seed: 1) + uv, octaves: 1, scale: 1, seed: 0)"))

    @Test
    def testUvTimesUvIsAt(): Unit \ Assert =
        Assert.assertEq(expected = jsonOf("{\"kind\":\"at\",\"u\":{\"kind\":\"math2\",\"op\":\"mul\",\"a\":{\"kind\":\"uv\",\"axis\":\"u\"},\"b\":{\"kind\":\"uv\",\"axis\":\"u\"}},\"v\":{\"kind\":\"math2\",\"op\":\"mul\",\"a\":{\"kind\":\"uv\",\"axis\":\"v\"},\"b\":{\"kind\":\"uv\",\"axis\":\"v\"}},\"of\":{\"kind\":\"fbm\",\"octaves\":1,\"scale\":1,\"seed\":0}}"),
                        field(ctx0(), "out.alpha", "fbm(uv * uv, octaves: 1, scale: 1, seed: 0)"))

    @Test
    def testUvTimesParamIsAt(): Unit \ Assert =
        Assert.assertEq(expected = jsonOf("{\"kind\":\"at\",\"u\":{\"kind\":\"math2\",\"op\":\"mul\",\"a\":{\"kind\":\"uv\",\"axis\":\"u\"},\"b\":{\"kind\":\"param\",\"name\":\"k\"}},\"v\":{\"kind\":\"math2\",\"op\":\"mul\",\"a\":{\"kind\":\"uv\",\"axis\":\"v\"},\"b\":{\"kind\":\"param\",\"name\":\"k\"}},\"of\":{\"kind\":\"fbm\",\"octaves\":1,\"scale\":1,\"seed\":0}}"),
                        field(ctx0(), "out.alpha", "fbm(uv * param.k, octaves: 1, scale: 1, seed: 0)"))

    @Test
    def testScrollTermIsScaledScroll(): Unit \ Assert =
        Assert.assertEq(expected = jsonOf("{\"kind\":\"scaled\",\"factor\":1.0,\"scroll\":{\"x\":0.01,\"y\":0.004},\"of\":{\"kind\":\"fbm\",\"octaves\":3,\"scale\":5.0,\"seed\":41}}"),
                        field(ctx0(), "out.alpha", "fbm(uv * 1.0 + time * vec2(0.01, 0.004), octaves: 3, scale: 5.0, seed: 41)"))

    @Test
    def testFractTimesVec2IsTiling(): Unit \ Assert =
        Assert.assertEq(expected = jsonOf("{\"kind\":\"tile\",\"tiles\":{\"x\":4,\"y\":2},\"of\":{\"kind\":\"uv\",\"axis\":\"u\"}}"),
                        field(ctx0(), "out.alpha", "fract(uv * vec2(4, 2)).x"))

    @Test
    def testWorldXzScaledIsAtOutside(): Unit \ Assert =
        Assert.assertEq(expected = jsonOf("{\"kind\":\"at\",\"u\":{\"kind\":\"world\",\"axis\":\"x\"},\"v\":{\"kind\":\"world\",\"axis\":\"z\"},\"of\":{\"kind\":\"scaled\",\"factor\":0.3,\"scroll\":{\"x\":0.0,\"y\":0.0},\"of\":{\"kind\":\"tex\",\"name\":\"grass\",\"chan\":\"g\"}}}"),
                        field(ctx0(), "out.alpha", "tex('grass', world.xz * 0.3).g"))

    // ── 色 ───────────────────────────────────────────────

    @Test
    def testMixOfConstColorsIsRamp(): Unit \ Assert =
        Assert.assertEq(expected = jsonOf("{\"kind\":\"ramp\",\"lo\":\"#7aa04a\",\"hi\":\"@sky\",\"field\":{\"kind\":\"uv\",\"axis\":\"v\"}}"),
                        shade(ctxProps(), "mix(grass, @sky, uv.y)"))

    @Test
    def testHexIsSolid(): Unit \ Assert =
        Assert.assertEq(expected = jsonOf("{\"kind\":\"solid\",\"color\":\"#d6ecc8\"}"), shade(ctx0(), "#d6ecc8"))

    @Test
    def testTexRgbIsRgb(): Unit \ Assert =
        Assert.assertEq(expected = jsonOf("{\"kind\":\"rgb\",\"r\":{\"kind\":\"tex\",\"name\":\"t\",\"chan\":\"r\"},\"g\":{\"kind\":\"tex\",\"name\":\"t\",\"chan\":\"g\"},\"b\":{\"kind\":\"tex\",\"name\":\"t\",\"chan\":\"b\"}}"),
                        shade(ctx0(), "tex('t').rgb"))

    @Test
    def testMixOfTexAndConstOpensToBlends(): Unit \ Assert =
        Assert.assertEq(expected = true,
                        String.startsWith({ prefix = "{\"b\":{\"a\":{\"chan\":\"b\"" }, shade(ctx0(), "mix(tex('t').rgb, #ffffff, uv.x)")))

    @Test
    def testMixOfTexColorStopsWhenCycling(): Unit \ Assert =
        Assert.assertEq(expected = "out.shade の 1 字目: 色を場で開くのは cycleRate が 0 の時だけ（Rgb には cycleRate が掛からない）",
                        shade({ props = Map.empty(), shared = Set.empty(), palette = Map.empty(), cycleRate = 0.5 }, "mix(tex('t').rgb, #ffffff, uv.x)"))

    @Test
    def testGradientStops(): Unit \ Assert =
        Assert.assertEq(expected = jsonOf("{\"kind\":\"gradient\",\"stops\":[[0.0,\"#0f7a78\"],[1.0,{\"r\":1,\"g\":0.5,\"b\":0}]],\"field\":{\"kind\":\"uv\",\"axis\":\"u\"}}"),
                        shade(ctx0(), "gradient(uv.x, [0.0: #0f7a78, 1.0: rgb(1, 0.5, 0)])"))

    // ── 誤りの文（位置・近い名前） ─────────────────────────────

    @Test
    def testUnknownFunctionNamesNearOne(): Unit \ Assert =
        Assert.assertEq(expected = "shared \"slope\" の 18 字目: fmb という関数は無い（近い名前: fbm）",
                        field(ctx0(), "shared \"slope\"", "oneMinus(uv.x) + fmb(uv, octaves: 3, scale: 1, seed: 0)"))

    @Test
    def testUnknownNameNamesNearProperty(): Unit \ Assert =
        Assert.assertEq(expected = "out.alpha の 1 字目: rockFrm という名前は無い（近い名前: rockFrom）",
                        field(ctxProps(), "out.alpha", "rockFrm"))

    @Test
    def testUnknownArgNamesNearOne(): Unit \ Assert =
        Assert.assertEq(expected = "out.alpha の 31 字目: fbm に seeds という引数は無い（近い名前: seed）",
                        field(ctx0(), "out.alpha", "fbm(uv, octaves: 3, scale: 1, seeds: 0)"))

    @Test
    def testMissingArgIsNamed(): Unit \ Assert =
        Assert.assertEq(expected = "out.alpha の 1 字目: fbm に seed: が要る",
                        field(ctx0(), "out.alpha", "fbm(uv, octaves: 3, scale: 1)"))

    @Test
    def testErrorOnSecondLineCountsLine(): Unit \ Assert =
        Assert.assertEq(expected = "out.alpha の 2 行 3 字目: ) の所に値が要る",
                        field(ctx0(), "out.alpha", "uv.x\n+ ) 1"))

    @Test
    def testBadCharacter(): Unit \ Assert =
        Assert.assertEq(expected = "out.alpha の 6 字目: '$' は式に使えない字", field(ctx0(), "out.alpha", "uv.x $ 1"))

    @Test
    def testOctavesMustBeInteger(): Unit \ Assert =
        Assert.assertEq(expected = "out.alpha の 18 字目: fbm の octaves は整数を書く（丸めない）",
                        field(ctx0(), "out.alpha", "fbm(uv, octaves: 2.5, scale: 1, seed: 0)"))

    // ── 型の誤り（3 種） ─────────────────────────────────────

    @Test
    def testColorPropertyInFieldSlot(): Unit \ Assert =
        Assert.assertEq(expected = "shared \"slope\" の 10 字目: grass は色。ここは数が要る",
                        field(ctxProps(), "shared \"slope\"", "oneMinus(grass)"))

    @Test
    def testFieldInNumberOnlySlot(): Unit \ Assert =
        Assert.assertEq(expected = "out.alpha の 12 字目: smoothstep の lo に場は置けない（数か、数に畳める properties だけ）",
                        field(ctx0(), "out.alpha", "smoothstep(uv.x, 1.0, uv.y)"))

    @Test
    def testVec2LeftInSlot(): Unit \ Assert =
        Assert.assertEq(expected = "out.alpha の 1 字目: world.xz は vec2。world.x のように 1 成分を選ぶ",
                        field(ctx0(), "out.alpha", "world.xz"))

    @Test
    def testVec2PlusNumberStops(): Unit \ Assert =
        Assert.assertEq(expected = "out.alpha の 8 字目: vec2 と数は + でつなげない（vec2(x, x) にそろえる）",
                        field(ctx0(), "out.alpha", "fbm(uv + 1, octaves: 1, scale: 1, seed: 0)"))

    // ── version ─────────────────────────────────────────────

    @Test
    def testVersionAboveTwoNeedsNewerEngine(): Unit \ Assert =
        let text = "{\"version\":3,\"name\":\"s\",\"out\":{\"kind\":\"fill\",\"shade\":{\"kind\":\"solid\",\"color\":\"#ffffff\"},\"alpha\":{\"kind\":\"const\",\"value\":1.0}}}";
        let got = match Util.Json.parse(text) |> Result.flatMap(ShaderJson.parse) {
            case Ok(_)  => "ok"
            case Err(Util.Json.JsonError.JsonError.Decode(_, Util.Json.JsonError.DecodeErrorKind.TypeMismatch(m))) => m
            case Err(_) => "other"
        };
        Assert.assertEq(expected = "version 3 の ShaderDoc は新しい engine が要る（この engine が読めるのは version 2 まで）", got)

    @Test
    def testVersionTwoIsRead(): Unit \ Assert =
        let text = "{\"version\":2,\"name\":\"s\",\"out\":{\"kind\":\"fill\",\"shade\":{\"kind\":\"solid\",\"color\":\"#ffffff\"},\"alpha\":{\"kind\":\"const\",\"value\":1.0}}}";
        Assert.assertEq(expected = true, Util.Json.parse(text) |> Result.flatMap(ShaderJson.parse) |> Result.isOk)

}
