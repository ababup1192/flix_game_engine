// JsonCodec の書く口（encode*）が、読む口（*Or・expect*）で読み戻せることのテスト。
mod TestJsonCodecEncode {

    use Util.Json.Json

    def fieldsOf(json: Json): Map[String, Json] =
        JsonCodec.expectObject(json) |> Option.getWithDefault(Map.empty())

    def sample(): Map[String, Json] =
        fieldsOf(JsonCodec.encodeObject(
            ("hp", JsonCodec.encodeInt(7)) :: ("speed", JsonCodec.encodeFloat(1.5)) ::
            ("name", JsonCodec.encodeString("slime")) :: ("alive", JsonCodec.encodeBool(true)) :: Nil))

    @Test
    def testEncodeIntReadsBack(): Unit \ Assert =
        Assert.assertEq(expected = 7, JsonCodec.intOr("hp", 0, sample()))

    @Test
    def testEncodeFloatReadsBack(): Unit \ Assert =
        Assert.assertEq(expected = 1.5, JsonCodec.floatOr("speed", 0.0, sample()))

    @Test
    def testEncodeStringReadsBack(): Unit \ Assert =
        Assert.assertEq(expected = "slime", JsonCodec.stringOr("name", "", sample()))

    @Test
    def testEncodeBoolReadsBack(): Unit \ Assert =
        Assert.assertEq(expected = true, JsonCodec.boolOr("alive", false, sample()))

    @Test
    def testEncodeFloatWritesNullForNaNAndInfinity(): Unit \ Assert =
        Assert.assertEq(expected = (Json.JNull, Json.JNull), (JsonCodec.encodeFloat(Float64.nan()), JsonCodec.encodeFloat(Float64.positiveInfinity())))

    @Test
    def testEncodeObjectKeepsTheLaterDuplicate(): Unit \ Assert =
        let dup = JsonCodec.encodeObject(("a", JsonCodec.encodeInt(1)) :: ("a", JsonCodec.encodeInt(2)) :: Nil);
        Assert.assertEq(expected = 2, JsonCodec.intOr("a", 0, fieldsOf(dup)))
}
