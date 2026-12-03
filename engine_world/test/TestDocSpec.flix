// TestDocSpec — 欄の宣言から読む: 書かない欄は seed のまま・vec2 は [x, y] も rgb は {r, g, b} も読む・
// 形の違い・範囲の外・知らない鍵は seed のまま 1 行・schema の default は seed・checkFiles は Doc の鍵の誤りと古い schema を 1 行ずつ拾う。
mod TestDocSpec {
    type alias Water = { tiling = Float64, scroll = Vec2.Vec2, tint = Color, deep = Color, steps = Int32, on = Bool }

    def seed(): Water =
        { tiling = 4.0, scroll = Vec2.v2(0.1, 0.0), tint = Color.rgb(1.0, 1.0, 1.0), deep = Color.rgb(0.0, 0.2, 0.4), steps = 3, on = true }

    def spec(): DocSpec.Spec[Water] = DocSpec.make("water", List#{
        DocField.float("tiling", r -> r#tiling, (v, r) -> { tiling = v | r }) |> DocField.range(0.5, 16.0),
        DocField.vec2("scroll", r -> r#scroll, (v, r) -> { scroll = v | r }),
        DocField.rgb("tint", r -> r#tint, (v, r) -> { tint = v | r }),
        DocField.hex("deep", r -> r#deep, (v, r) -> { deep = v | r }),
        DocField.int("steps", r -> r#steps, (v, r) -> { steps = v | r }),
        DocField.bool("on", r -> r#on, (v, r) -> { on = v | r })
    })

    def readText(text: String): (Water, List[String]) =
        DocJson.parse(text) |> Option.map(DocSpec.read(spec(), seed())) |> Option.getWithDefault((seed(), "JSON でない" :: Nil))

    @Test
    def testScrollWrittenAsPairIsRead(): Unit \ Assert =
        let (w, _) = readText("{\"scroll\": [0.3, -0.2]}");
        Assert.assertEq(expected = (0.3, -0.2), (w#scroll#x, w#scroll#y))

    @Test
    def testScrollWrittenAsNumberKeepsTheSeedAndSaysOneLine(): Unit \ Assert =
        let (w, lines) = readText("{\"scroll\": 0.3}");
        Assert.assertEq(expected = (0.1, 1), (w#scroll#x, List.length(lines)))

    @Test
    def testOutOfRangeKeepsTheSeedAndSaysOneLine(): Unit \ Assert =
        let (w, lines) = readText("{\"tiling\": 40.0}");
        Assert.assertEq(expected = (4.0, 1), (w#tiling, List.length(lines)))

    @Test
    def testUnwrittenFieldsKeepTheSeed(): Unit \ Assert =
        let (w, _) = readText("{\"steps\": 5}");
        Assert.assertEq(expected = (4.0, 5), (w#tiling, w#steps))

    @Test
    def testFractionInAnIntFieldKeepsTheSeed(): Unit \ Assert =
        let (w, _) = readText("{\"steps\": 2.5}");
        Assert.assertEq(expected = 3, w#steps)

    @Test
    def testMisspelledKeySaysOneLine(): Unit \ Assert =
        let (_, lines) = readText("{\"version\": 1, \"note\": \"…\", \"tilng\": 2.0}");
        Assert.assertEq(expected = 1, List.length(lines))

    @Test
    def testRgbWrittenAsObjectIsRead(): Unit \ Assert =
        let (w, _) = readText("{\"tint\": {\"r\": 1.5, \"g\": 1.0, \"b\": 0.5}}");
        Assert.assertEq(expected = 1.5, w#tint#r)

    @Test
    def testSchemaDefaultIsTheSeedWritten(): Unit \ Assert =
        let defaultOf = (key: String) -> JsonCodec.expectObject(DocSpec.toSchema(spec(), seed()))
            |> Option.flatMap(Map.get("sections")) |> Option.flatMap(JsonCodec.expectObject)
            |> Option.flatMap(Map.get(key)) |> Option.flatMap(JsonCodec.expectObject)
            |> Option.flatMap(Map.get("default")) |> Option.flatMap(JsonCodec.expectString);
        Assert.assertEq(expected = Some("#003366"), defaultOf("deep"))

    @Test
    def testCheckFilesReportsTheMisspelledKeyAndTheStaleSchema(): Unit \ {Assert, Fs.FileRead} =
        let lines = DocSpec.checkFiles(List#{
            DocSpec.file(spec(), seed(), "test/assets/docspec/water-typo.json", "test/assets/docspec/water-stale.schema.json")
        });
        Assert.assertEq(expected = 2, List.length(lines))
}
