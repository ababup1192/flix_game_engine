// ShaderDoc の式の往復: read(write(t)) と canon(t) が JSON でも ShaderGen の字でも一致し、t と canon(t) の CPU の画素の差が 0。
// テンプレの 4 本と、docs/shader-doc.md の「world の座標で絵を読む」の地面で確かめる。括り出しの冪等と、括り出しの決まりもここ。
mod TestShaderExprRoundTrip {
    import java.nio.file.Files
    import java.nio.file.Paths
    use Util.Json.Json

    // ── 読み書きの道具 ─────────────────────────────────────

    def readText(path: String): String \ IO =
        Files.readString(Paths.get(path))

    def jsonOf(text: String): Json =
        Util.Json.parse(text) |> Result.getWithDefault(Util.Json.Json.JNull)

    def templateDoc(path: String): Json \ IO = jsonOf(readText("../templates/${path}"))

    def g2GroundDoc(): Json = jsonOf(String.replace({ src = "'" }, { dst = "\"" },
        "{ 'version': 1, 'name': 'ground_and_cliff', 'cycleRate': 0.0," +
        "  'shared': [" +
        "    ['gx', { 'kind': 'math2', 'op': 'mul', 'a': { 'kind': 'world', 'axis': 'x' }, 'b': { 'kind': 'const', 'value': 0.3 } }]," +
        "    ['gz', { 'kind': 'math2', 'op': 'mul', 'a': { 'kind': 'world', 'axis': 'z' }, 'b': { 'kind': 'const', 'value': 0.3 } }]," +
        "    ['grass', { 'kind': 'mix', 't': 0.45," +
        "      'a': { 'kind': 'at', 'u': { 'kind': 'use', 'name': 'gx' }, 'v': { 'kind': 'use', 'name': 'gz' }, 'of': { 'kind': 'tex', 'name': 'tex3d:grass', 'chan': 'g' } }," +
        "      'b': { 'kind': 'at'," +
        "             'u': { 'kind': 'math2', 'op': 'add', 'a': { 'kind': 'math2', 'op': 'mul', 'a': { 'kind': 'use', 'name': 'gx' }, 'b': { 'kind': 'const', 'value': 0.31 } }, 'b': { 'kind': 'const', 'value': 0.37 } }," +
        "             'v': { 'kind': 'math2', 'op': 'mul', 'a': { 'kind': 'use', 'name': 'gz' }, 'b': { 'kind': 'const', 'value': 0.31 } }," +
        "             'of': { 'kind': 'tex', 'name': 'tex3d:grass', 'chan': 'g' } } }]," +
        "    ['rock', { 'kind': 'triplanar', 'scale': 0.16, 'sharpness': 4, 'of': { 'kind': 'tex', 'name': 'tex3d:rock', 'chan': 'r' } }]," +
        "    ['cliff', { 'kind': 'smoothstep', 'lo': 0.24, 'hi': 0.42," +
        "      'of': { 'kind': 'math1', 'op': 'oneMinus', 'of': { 'kind': 'normal', 'axis': 'y' } } }]" +
        "  ]," +
        "  'out': { 'kind': 'fill'," +
        "    'shade': { 'kind': 'rgb'," +
        "      'r': { 'kind': 'blend', 'a': { 'kind': 'math2', 'op': 'mul', 'a': { 'kind': 'use', 'name': 'grass' }, 'b': { 'kind': 'const', 'value': 0.55 } }, 'b': { 'kind': 'use', 'name': 'rock' }, 'by': { 'kind': 'use', 'name': 'cliff' } }," +
        "      'g': { 'kind': 'blend', 'a': { 'kind': 'use', 'name': 'grass' }, 'b': { 'kind': 'use', 'name': 'rock' }, 'by': { 'kind': 'use', 'name': 'cliff' } }," +
        "      'b': { 'kind': 'blend', 'a': { 'kind': 'math2', 'op': 'mul', 'a': { 'kind': 'use', 'name': 'grass' }, 'b': { 'kind': 'const', 'value': 0.35 } }, 'b': { 'kind': 'use', 'name': 'rock' }, 'by': { 'kind': 'use', 'name': 'cliff' } } }," +
        "    'alpha': { 'kind': 'const', 'value': 1.0 } } }"))

    def canon(t: Json): Json = ShaderJson.Internal.ExprCanon.canon(t)

    /// 書いて読み戻した木（書けない・読めないなら JNull）。
    def readBack(t: Json): Json =
        ShaderJson.Internal.ExprWriter.writeDoc(t)
            |> Result.flatMap(e -> ShaderJson.Internal.ExprRead.expand(Map.empty(), e) |> Result.mapErr(err -> "${err}"))
            |> Result.getWithDefault(Util.Json.Json.JNull)

    def same(a: Json, b: Json): Bool =
        ShaderJson.Internal.ExprCanon.forCompare(a) == ShaderJson.Internal.ExprCanon.forCompare(b)

    def specOf(tree: Json): Option[ShaderDoc.Spec] =
        ShaderJson.Internal.parseTreeWith(Map.empty(), tree) |> Result.toOption

    def glslOf(tree: Json): String =
        specOf(tree) |> Option.map(ShaderGen.compile) |> Option.getWithDefault("unreadable")

    /// 16 × 16 の点と 2 つの時刻で、色と alpha が 1 つも違わないか。
    def samePixels(a: Json, b: Json): Bool = match (specOf(a), specOf(b)) {
        case (Some(sa), Some(sb)) =>
            List.range(0, 16 * 16 * 2) |> List.forAll(i -> {
                let uv = { x = Int32.toFloat64(Int32.remainder(i, 16)) / 15.0, y = Int32.toFloat64(Int32.remainder(i / 16, 16)) / 15.0 };
                let t = if (i >= 256) 1.7 else 0.0;
                Color.channels(ShaderEval.evalPixel(sa, uv, t)) == Color.channels(ShaderEval.evalPixel(sb, uv, t)) and
                ShaderEval.evalAlpha(sa, uv, t) == ShaderEval.evalAlpha(sb, uv, t)
            })
        case _ => false
    }

    // ── テンプレの 4 本 ────────────────────────────────────

    def background(): Json \ IO = templateDoc("game-starter/assets/__NAME__.shader.json")
    def rock(): Json \ IO = templateDoc("tidepool-starter/assets/rock.shader.json")
    def water(): Json \ IO = templateDoc("tidepool-starter/assets/water.shader.json")
    def caustics(): Json \ IO = templateDoc("tidepool-starter/assets/caustics.shader.json")

    @Test
    def testBackgroundRoundTripJson(): Unit \ IO + Assert = let t = background(); Assert.assertEq(expected = true, same(readBack(t), canon(t)))

    @Test
    def testRockRoundTripJson(): Unit \ IO + Assert = let t = rock(); Assert.assertEq(expected = true, same(readBack(t), canon(t)))

    @Test
    def testWaterRoundTripJson(): Unit \ IO + Assert = let t = water(); Assert.assertEq(expected = true, same(readBack(t), canon(t)))

    @Test
    def testCausticsRoundTripJson(): Unit \ IO + Assert = let t = caustics(); Assert.assertEq(expected = true, same(readBack(t), canon(t)))

    @Test
    def testG2GroundRoundTripJson(): Unit \ Assert = let t = g2GroundDoc(); Assert.assertEq(expected = true, same(readBack(t), canon(t)))

    @Test
    def testBackgroundRoundTripGlsl(): Unit \ IO + Assert = let t = background(); Assert.assertEq(expected = glslOf(canon(t)), glslOf(readBack(t)))

    @Test
    def testRockRoundTripGlsl(): Unit \ IO + Assert = let t = rock(); Assert.assertEq(expected = glslOf(canon(t)), glslOf(readBack(t)))

    @Test
    def testWaterRoundTripGlsl(): Unit \ IO + Assert = let t = water(); Assert.assertEq(expected = glslOf(canon(t)), glslOf(readBack(t)))

    @Test
    def testCausticsRoundTripGlsl(): Unit \ IO + Assert = let t = caustics(); Assert.assertEq(expected = glslOf(canon(t)), glslOf(readBack(t)))

    @Test
    def testG2GroundRoundTripGlsl(): Unit \ Assert = let t = g2GroundDoc(); Assert.assertEq(expected = glslOf(canon(t)), glslOf(readBack(t)))

    @Test
    def testBackgroundCanonSamePixels(): Unit \ IO + Assert = let t = background(); Assert.assertEq(expected = true, samePixels(t, canon(t)))

    @Test
    def testRockCanonSamePixels(): Unit \ IO + Assert = let t = rock(); Assert.assertEq(expected = true, samePixels(t, canon(t)))

    @Test
    def testWaterCanonSamePixels(): Unit \ IO + Assert = let t = water(); Assert.assertEq(expected = true, samePixels(t, canon(t)))

    @Test
    def testCausticsCanonSamePixels(): Unit \ IO + Assert = let t = caustics(); Assert.assertEq(expected = true, samePixels(t, canon(t)))

    @Test
    def testG2GroundCanonSamePixels(): Unit \ Assert = let t = g2GroundDoc(); Assert.assertEq(expected = true, samePixels(t, canon(t)))

    /// 読み戻した木も、元の木と同じ画素（往復で絵が変わらない）。
    @Test
    def testRockReadBackSamePixels(): Unit \ IO + Assert = let t = rock(); Assert.assertEq(expected = true, samePixels(t, readBack(t)))

    @Test
    def testWaterWrittenAlpha(): Unit \ IO + Assert =
        let alpha = match ShaderJson.Internal.ExprWriter.writeDoc(water()) {
            case Ok(Util.Json.Json.JObject(top)) => match Map.get("out", top) {
                case Some(Util.Json.Json.JObject(out)) => Map.get("alpha", out) |> Option.map(Util.Json.toCompactString) |> Option.getWithDefault("none")
                case _ => "none"
            }
            case _ => "none"
        };
        Assert.assertEq(expected = "\"(0.37 + fbm(uv * 1.0 + time * vec2(-0.008, 0.006), octaves: 2, scale: 9.0, seed: 42) * 0.08) * 1.4\"", alpha)

    // ── 括り出し ──────────────────────────────────────────

    /// 括り出しは 2 回当てても変わらない。
    @Test
    def testHoistIdempotentOnRock(): Unit \ IO + Assert = let t = rock(); Assert.assertEq(expected = true, same(canon(canon(t)), canon(t)))

    def exprDoc(shared: String, alpha: String): Json = jsonOf(String.replace({ src = "'" }, { dst = "\"" },
        "{'version': 2, 'name': 'e', 'shared': [${shared}], 'out': {'kind': 'fill', 'shade': '#ffffff', 'alpha': '${alpha}'}}"))

    def expanded(doc: Json): String =
        ShaderJson.Internal.ExprRead.expand(Map.empty(), doc) |> Result.map(Util.Json.toCompactString) |> Result.getWithDefault("err")

    def sharedNamesOf(doc: Json): List[String] = match ShaderJson.Internal.ExprRead.expand(Map.empty(), doc) {
        case Ok(Util.Json.Json.JObject(top)) => ShaderJson.Internal.ExprCanon.bindingsOf(top) |> Option.getWithDefault(Nil) |> List.map(fst)
        case _                               => "err" :: Nil
    }

    @Test
    def testRepeatedSubtreeIsHoisted(): Unit \ Assert =
        Assert.assertEq(expected = "_s1" :: Nil,
                        sharedNamesOf(exprDoc("", "smoothstep(0.1, 0.4, uv.x * uv.y) * smoothstep(0.1, 0.4, uv.x * uv.y)")))

    @Test
    def testHoistedTwiceIsSame(): Unit \ Assert =
        let doc = exprDoc("", "smoothstep(0.1, 0.4, uv.x * uv.y) * smoothstep(0.1, 0.4, uv.x * uv.y)");
        let once = ShaderJson.Internal.ExprRead.expand(Map.empty(), doc) |> Result.getWithDefault(Util.Json.Json.JNull);
        Assert.assertEq(expected = true, same(ShaderJson.Internal.ExprCanon.hoistDoc(once), once))

    @Test
    def testSubtreeInsideScaledIsNotHoisted(): Unit \ Assert =
        Assert.assertEq(expected = Nil,
                        sharedNamesOf(exprDoc("", "scaled(smoothstep(0.1, 0.4, uv.x * uv.y), factor: 2.0) + smoothstep(0.1, 0.4, uv.x * uv.y)")))

    @Test
    def testSubtreeWithBlurIsNotHoisted(): Unit \ Assert =
        Assert.assertEq(expected = Nil,
                        sharedNamesOf(exprDoc("", "blur(\\'t\\').r * 2.0 + blur(\\'t\\').r * 2.0")))

    @Test
    def testSubtreeInsideSamplerIsNotHoisted(): Unit \ Assert =
        Assert.assertEq(expected = Nil,
                        sharedNamesOf(exprDoc("", "linear(smoothstep(0.1, 0.4, uv.x * uv.y) + smoothstep(0.1, 0.4, uv.x * uv.y))")))

    @Test
    def testSameAsUserSharedUsesItsName(): Unit \ Assert =
        Assert.assertEq(expected = "slope" :: Nil,
                        sharedNamesOf(exprDoc("['slope', 'smoothstep(0.1, 0.4, uv.x * uv.y)']", "smoothstep(0.1, 0.4, uv.x * uv.y) * 2.0")))

    @Test
    def testSameAsUserSharedBecomesRef(): Unit \ Assert =
        Assert.assertEq(expected = true,
                        String.contains({ substr = "\"alpha\":{\"a\":{\"kind\":\"use\",\"name\":\"slope\"}" },
                                        expanded(exprDoc("['slope', 'smoothstep(0.1, 0.4, uv.x * uv.y)']", "smoothstep(0.1, 0.4, uv.x * uv.y) * 2.0"))))

    // ── 名前の決まり ────────────────────────────────────────

    def errorOf(text: String): String =
        match jsonOf(String.replace({ src = "'" }, { dst = "\"" }, text)) |> ShaderJson.parse {
            case Err(Util.Json.JsonError.JsonError.Decode(_, Util.Json.JsonError.DecodeErrorKind.TypeMismatch(m))) => m
            case Err(_) => "other"
            case Ok(_)  => "ok"
        }

    @Test
    def testGeneratedNameIsReservedInTreeDoc(): Unit \ Assert =
        Assert.assertEq(expected = "shared \"_s1\": _s と数字で始まる名前は使えない（同じ部分式を括り出す名前に取ってある）",
                        errorOf("{'name': 'x', 'shared': [['_s1', {'kind': 'uv', 'axis': 'u'}]], 'out': {'kind': 'fill', 'shade': {'kind': 'solid', 'color': '#ffffff'}, 'alpha': {'kind': 'use', 'name': '_s1'}}}"))

    @Test
    def testPropertyCollidesWithFunction(): Unit \ Assert =
        Assert.assertEq(expected = "properties \"fbm\": 組み込みの名前・関数の名前とぶつかる",
                        errorOf("{'version': 2, 'properties': {'fbm': 1.0}, 'out': {'kind': 'fill', 'shade': '#ffffff', 'alpha': 1.0}}"))

    @Test
    def testPropertyCollidesWithShared(): Unit \ Assert =
        Assert.assertEq(expected = "shared \"k\": properties・組み込みの名前・関数の名前とぶつかる",
                        errorOf("{'version': 2, 'properties': {'k': 1.0}, 'shared': [['k', 'uv.x']], 'out': {'kind': 'fill', 'shade': '#ffffff', 'alpha': 'k'}}"))

    @Test
    def testPropertyReservedName(): Unit \ Assert =
        Assert.assertEq(expected = "properties \"_s2x\": _s と数字で始まる名前は使えない（同じ部分式を括り出す名前に取ってある）",
                        errorOf("{'version': 2, 'properties': {'_s2x': 1.0}, 'out': {'kind': 'fill', 'shade': '#ffffff', 'alpha': 1.0}}"))

    @Test
    def testExprErrorNamesPlace(): Unit \ Assert =
        Assert.assertEq(expected = "shared \"slope\" の 1 字目: fmb という関数は無い（近い名前: fbm）",
                        errorOf("{'version': 2, 'shared': [['slope', 'fmb(uv, octaves: 3, scale: 1, seed: 0)']], 'out': {'kind': 'fill', 'shade': '#ffffff', 'alpha': 'slope'}}"))

    // ── 文書としての読み ────────────────────────────────────

    /// 式も properties も無い木の文書は、前段が 1 字も変えない。
    @Test
    def testTreeDocPassesUnchanged(): Unit \ IO + Assert =
        let t = rock();
        Assert.assertEq(expected = Ok(t), ShaderJson.Internal.ExprRead.expand(Map.empty(), t))

    /// 計画の例の地面（properties・shared・out の式）が読める。
    @Test
    def testPlanExampleParses(): Unit \ Assert =
        let text = "{'version': 2, 'properties': {'rockFrom': 0.24, 'rockTo': 0.42, 'grainScale': 0.004, 'grain': 0.2, 'grass': '#7aa04a', 'rock': '#8a8278'}," +
                   " 'shared': [['slope', 'oneMinus(normal.y) + (fbm(world.xz * grainScale, octaves: 3, scale: 1.0, seed: 0) - 0.5) * grain']," +
                   "            ['rockMask', 'smoothstep(rockFrom, rockTo, slope)']]," +
                   " 'out': {'kind': 'fill', 'shade': 'mix(grass, rock, rockMask)', 'alpha': 1.0}}";
        Assert.assertEq(expected = "ok", errorOf(text))

    /// 木と式を混ぜて書ける（kind の物の中の場の欄に式の字）。
    @Test
    def testMixedTreeAndExpr(): Unit \ Assert =
        let text = "{'name': 'm', 'out': {'kind': 'fill', 'shade': {'kind': 'ramp', 'lo': '#000000', 'hi': '#ffffff', 'field': 'uv.x * 0.5'}, 'alpha': {'kind': 'smoothstep', 'lo': 0.1, 'hi': 0.9, 'of': 'uv.y'}}}";
        Assert.assertEq(expected = "ok", errorOf(text))

}
