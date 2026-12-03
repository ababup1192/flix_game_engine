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

    type alias Notes = { lines = List[String], inner = { gain = Float64 } }

    def notesSpec(): DocSpec.Spec[Notes] = DocSpec.make("notes", List#{
        DocField.textList("lines", r -> r#lines, (v, r) -> { lines = v | r }),
        DocField.record("inner", r -> r#inner, (v, r) -> { inner = v | r }, List#{
            DocField.float("gain", r -> r#gain, (v, r) -> { gain = v | r }) |> DocField.range(0.0, 1.0) })
    })

    def readNotes(text: String): (Notes, List[String]) =
        DocJson.parse(text) |> Option.map(DocSpec.read(notesSpec(), { lines = "a" :: Nil, inner = { gain = 0.5 } }))
            |> Option.getWithDefault(({ lines = Nil, inner = { gain = 0.0 } }, "JSON でない" :: Nil))

    @Test
    def testTextListReadsTheArrayAndKeepsTheSeedOnAWrongShape(): Unit \ Assert =
        let (a, _) = readNotes("{\"lines\": [\"x\", \"y\"]}");
        let (b, said) = readNotes("{\"lines\": [1]}");
        Assert.assertEq(expected = (("x" :: "y" :: Nil, "a" :: Nil), 1), ((a#lines, b#lines), List.length(said)))

    @Test
    def testRecordReadsInnerFieldsAndFallsBackAsAWholeOnABadOne(): Unit \ Assert =
        let (a, _) = readNotes("{\"inner\": {\"gain\": 0.9}}");
        let (b, said) = readNotes("{\"inner\": {\"gain\": 7.0}}");
        let (c, saidTypo) = readNotes("{\"inner\": {\"gane\": 0.9}}");
        Assert.assertEq(expected = ((0.9, 0.5, 0.5), (1, 1)), ((a#inner#gain, b#inner#gain, c#inner#gain), (List.length(said), List.length(saidTypo))))

    @Test
    def testCheckFilesReportsTheMisspelledKeyAndTheStaleSchema(): Unit \ {Assert, Fs.FileRead} =
        let lines = DocSpec.checkFiles(List#{
            DocSpec.file(spec(), seed(), "test/assets/docspec/water-typo.json", "test/assets/docspec/water-stale.schema.json")
        });
        Assert.assertEq(expected = 2, List.length(lines))
}
