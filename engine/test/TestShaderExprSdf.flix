// ShaderDoc の式の形の距離の関数（sd* と smin）: 手で書いた式の値と ShaderEval が一致し、GLSL の字にも出る。
// 展開先は math1 / math2 だけなので、描き先（CPU・GLSL・WGSL）の差は既存の演算の差に等しい。
mod TestShaderExprSdf {

    def specOf(alpha: String): Option[ShaderDoc.Spec] =
        let text = "{\"version\":2,\"name\":\"sdf\",\"out\":{\"kind\":\"fill\",\"shade\":\"#ffffff\",\"alpha\":\"${alpha}\"}}";
        Util.Json.parse(text) |> Result.flatMap(ShaderJson.parse) |> Result.toOption

    def alphaAt(src: String, u: Float64, v: Float64): Float64 =
        specOf(src) |> Option.map(s -> ShaderEval.evalAlpha(s, { x = u, y = v }, 0.0)) |> Option.getWithDefault(-99.0)

    def close(a: Float64, b: Float64): Bool = Float64.abs(a - b) < 1.0e-6

    def points(): List[(Float64, Float64)] = (0.5, 0.5) :: (0.8, 0.5) :: (0.2, 0.7) :: (0.9, 0.1) :: (0.35, 0.3) :: Nil

    /// 全部の点で、式の値が手で書いた値と一致するか（値は alpha に 0.5 を足して 0..1 に収める）。
    def matches(src: String, ref: (Float64, Float64) -> Float64): Bool =
        points() |> List.forAll(p -> close(alphaAt("${src} + 0.5", fst(p), snd(p)), ref(fst(p), snd(p)) + 0.5))

    @Test
    def testEllipseMatchesFormula(): Unit \ Assert =
        let ref = (u, v) -> {
            let dx = u - 0.5;
            let dy = v - 0.5;
            let a = 0.4;
            let p = (dx * Num.cos(a) + dy * Num.sin(a)) / 0.3;
            let q = (dy * Num.cos(a) - dx * Num.sin(a)) / 0.2;
            (Num.sqrt(p * p + q * q) - 1.0) * 0.2
        };
        Assert.assertEq(expected = true, matches("sdEllipse(uv.x, uv.y, 0.5, 0.5, 0.3, 0.2, 0.4)", ref))

    @Test
    def testSminMatchesFormula(): Unit \ Assert =
        let ref = (u, v) -> {
            let a = u * 0.5;
            let b = v * 0.5;
            let h = Float64.max(0.2 - Float64.abs(a - b), 0.0) / 0.2;
            Float64.min(a, b) - h * h * 0.2 * 0.25
        };
        Assert.assertEq(expected = true, matches("smin(uv.x * 0.5, uv.y * 0.5, 0.2)", ref))

    @Test
    def testConvexPolyTriangleSignsAndDistance(): Unit \ Assert =
        let tri = "sdConvexPoly(uv.x, uv.y, 0.2, 0.2, 0.8, 0.2, 0.5, 0.8)";
        // 底辺 y = 0.2 の 0.1 下は外側へ 0.1・重心は内側
        Assert.assertEq(expected = true,
            close(alphaAt("${tri} + 0.5", 0.5, 0.1), 0.6) and alphaAt("${tri} + 0.5", 0.5, 0.4) < 0.5)

    @Test
    def testBezierBandPassesThroughCurveMidpoint(): Unit \ Assert =
        // 中点 t = 0.5 は折れ線の頂点: (0.25 * 0.1 + 0.5 * 0.5 + 0.25 * 0.9, 0.25 * 0.8 + 0.5 * 0.1 + 0.25 * 0.8)
        let src = "sdBezier(uv.x, uv.y, 0.1, 0.8, 0.5, 0.1, 0.9, 0.8, 0.04, 0.02) + 0.5";
        Assert.assertEq(expected = true, close(alphaAt(src, 0.5, 0.45), 0.5 - 0.03))

    @Test
    def testBezierFarPointIsOutside(): Unit \ Assert =
        Assert.assertEq(expected = true,
            alphaAt("sdBezier(uv.x, uv.y, 0.1, 0.8, 0.5, 0.1, 0.9, 0.8, 0.04, 0.02) + 0.5", 0.5, 0.95) > 0.5)

    @Test
    def testWrongArityNamesUsage(): Unit \ Assert =
        let text = "{\"version\":2,\"name\":\"sdf\",\"out\":{\"kind\":\"fill\",\"shade\":\"#ffffff\",\"alpha\":\"sdEllipse(uv.x, uv.y)\"}}";
        let got = match Util.Json.parse(text) |> Result.flatMap(ShaderJson.parse) {
            case Err(Util.Json.JsonError.JsonError.Decode(_, Util.Json.JsonError.DecodeErrorKind.TypeMismatch(m))) => String.contains({ substr = "(x, y, cx, cy, rx, ry, angle)" }, m)
            case _ => false
        };
        Assert.assertEq(expected = true, got)

    @Test
    def testGlslUsesOnlyPlainMath(): Unit \ Assert =
        let glsl = specOf("sdEllipse(uv.x, uv.y, 0.5, 0.5, 0.3, 0.2, 0.4)") |> Option.map(ShaderGen.compile) |> Option.getWithDefault("");
        Assert.assertEq(expected = true, String.contains({ substr = "sqrt" }, glsl))

    // 凹みのある L 字: 内側が負・凹みの外は 0.15 だけ外・遠い点は最寄りの頂点まで。回る向きを変えても同じ。
    def ell(): String = "0.2, 0.2, 0.8, 0.2, 0.8, 0.5, 0.5, 0.5, 0.5, 0.8, 0.2, 0.8"
    def ellRev(): String = "0.2, 0.8, 0.5, 0.8, 0.5, 0.5, 0.8, 0.5, 0.8, 0.2, 0.2, 0.2"

    @Test
    def testPolygonConcaveSignsAndDistances(): Unit \ Assert =
        let src = "sdPolygon(uv.x, uv.y, ${ell()}) + 0.5";
        Assert.assertEq(expected = true,
            close(alphaAt(src, 0.3, 0.3), 0.4) and close(alphaAt(src, 0.65, 0.65), 0.65) and
            close(alphaAt(src, 0.9, 0.9), 0.5 + Num.sqrt(0.17)))

    @Test
    def testPolygonSameForReversedWinding(): Unit \ Assert =
        Assert.assertEq(expected = true,
            points() |> List.forAll(p -> close(alphaAt("sdPolygon(uv.x, uv.y, ${ell()}) + 0.5", fst(p), snd(p)),
                                               alphaAt("sdPolygon(uv.x, uv.y, ${ellRev()}) + 0.5", fst(p), snd(p)))))
}
