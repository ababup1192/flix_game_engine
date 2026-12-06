// fbmTile の period は格子のマス数なので、shader.json に小数や 0 が書かれても 1 以上の整数で読み、直したことを 1 行言うこと。
// これが無いと CPU と GPU で格子の折り返しがずれ、0 なら CPU は 0 で割って止まる。
mod TestShaderJsonPeriod {
    import java.io.{ByteArrayOutputStream, PrintStream}
    import java.lang.System

    def docText(period: String): String =
        "{\"name\":\"s\",\"out\":{\"kind\":\"fill\"," +
        "\"shade\":{\"kind\":\"solid\",\"color\":{\"r\":1.0,\"g\":1.0,\"b\":1.0}}," +
        "\"alpha\":{\"kind\":\"fbmTile\",\"period\":${period}}}}"

    def periodOf(text: String): Result[String, (Float64, Float64)] =
        Util.Json.parse(text)
            |> Result.flatMap(json -> ShaderJson.parseWith(Map#{}, json))
            |> Result.mapErr(e -> "${e}")
            |> Result.flatMap(spec -> match spec#out {
                   case ShaderDoc.Out.Fill(f) => match f#alpha {
                       case ShaderDoc.Field.FbmTile(b) => Ok((b#period#x, b#period#y))
                       case _                          => Err("alpha が fbmTile でない")
                   }
               })

    /// periodOf と、読む間に stderr へ period を名指す 1 行が出たか（TestUvs2.firstPartUvs2Warned と同じ受け方）。
    def periodOfWarned(text: String): (Result[String, (Float64, Float64)], Bool) \ IO =
        let old = System.err;
        let buf = new ByteArrayOutputStream();
        System.setErr(new PrintStream(buf, true));
        let p = periodOf(text);
        System.setErr(old);
        (p, String.contains(substr = "fbmTile の period", buf.toString()))

    @Test
    def testFractionalPeriodIsFlooredAndTold(): Unit \ {Assert, IO} =
        Assert.assertEq(expected = (Ok((2.0, 3.0)), true), periodOfWarned(docText("{\"x\":2.5,\"y\":3.0}")))

    @Test
    def testZeroPeriodBecomesOneAndTold(): Unit \ {Assert, IO} =
        Assert.assertEq(expected = (Ok((1.0, 4.0)), true), periodOfWarned(docText("{\"x\":0.0,\"y\":4.0}")))

    @Test
    def testWholePeriodIsKeptSilently(): Unit \ {Assert, IO} =
        Assert.assertEq(expected = (Ok((3.0, 4.0)), false), periodOfWarned(docText("{\"x\":3.0,\"y\":4.0}")))
}
