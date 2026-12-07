// TestDocSpecWrite — Doc の JSON を seed から書く: 無ければ書く・あれば触らない・欄の種類ごとに書いた JSON を loadOr で読むと seed に戻る・
// 鍵 version は 1・schema は writeSchemas が従来どおり書く。
mod TestDocSpecWrite {
    import java.io.File

    enum Mode with Eq, ToString { case Day, Night }

    type alias Inner = { gain = Float64 }

    type alias Rec = {
        f = Float64, i = Int32, t = String, tl = List[String], b = Bool, h = Color, rgb = Color,
        v = Vec2.Vec2, keys = List[GameEngine.Key], mode = Mode, inner = Inner
    }

    def seed(): Rec = {
        f = 2.5, i = 7, t = "written", tl = "a" :: "b" :: Nil, b = true, h = Color.rgb(0.0, 0.2, 0.4), rgb = Color.rgb(0.25, 0.5, 2.0),
        v = Vec2.v2(0.5, 0.25), keys = GameEngine.Key.Left :: GameEngine.Key.A :: Nil, mode = Mode.Night, inner = { gain = 0.75 }
    }

    /// seed のどの欄とも違う値（書いた JSON が効いたかを見分けるため）。
    def other(): Rec = {
        f = 1.0, i = 1, t = "other", tl = Nil, b = false, h = Color.rgb(1.0, 1.0, 1.0), rgb = Color.rgb(0.0, 0.0, 0.0),
        v = Vec2.v2(0.0, 0.0), keys = GameEngine.Key.Space :: Nil, mode = Mode.Day, inner = { gain = 0.0 }
    }

    def modeName(m: Mode): String = match m {
        case Mode.Day   => "day"
        case Mode.Night => "night"
    }

    def spec(): DocSpec.Spec[Rec] = DocSpec.make("rec", List#{
        DocField.float("f", r -> r#f, (v, r) -> { f = v | r }),
        DocField.int("i", r -> r#i, (v, r) -> { i = v | r }),
        DocField.text("t", r -> r#t, (v, r) -> { t = v | r }),
        DocField.textList("tl", r -> r#tl, (v, r) -> { tl = v | r }),
        DocField.bool("b", r -> r#b, (v, r) -> { b = v | r }),
        DocField.hex("h", r -> r#h, (v, r) -> { h = v | r }),
        DocField.rgb("rgb", r -> r#rgb, (v, r) -> { rgb = v | r }),
        DocField.vec2("v", r -> r#v, (v, r) -> { v = v | r }),
        DocField.keyList("keys", r -> r#keys, (v, r) -> { keys = v | r }),
        DocField.choice("mode", r -> r#mode, (v, r) -> { mode = v | r }, modeName, Mode.Day :: Mode.Night :: Nil),
        DocField.record("inner", r -> r#inner, (v, r) -> { inner = v | r }, List#{
            DocField.float("gain", r -> r#gain, (v, r) -> { gain = v | r }) })
    })

    def docPath(name: String): String = "build/test-doc-spec-write/${name}.rec.json"

    def schemaPath(name: String): String = "build/test-doc-spec-write/${name}.schema.json"

    def entries(name: String): List[DocSpec.FileCheck] =
        List#{ DocSpec.file(spec(), seed(), docPath(name), schemaPath(name)) }

    /// 前の実行の残りを消して親のフォルダを用意する。
    def clean(name: String): Unit \ IO =
        discard (new File(docPath(name))).getParentFile().mkdirs();
        discard (new File(docPath(name))).delete();
        discard (new File(schemaPath(name))).delete()

    def writeDocs(name: String): List[String] \ IO =
        run { DocSpec.writeMissingDocs(entries(name)) } with Fs.FileRead.runWithIO with Fs.FileWrite.runWithIO

    def writeSchemas(name: String): List[String] \ IO =
        run { DocSpec.writeSchemas(entries(name)) } with Fs.FileRead.runWithIO with Fs.FileWrite.runWithIO

    def writeText(path: String, text: String): Unit \ IO =
        discard run { Fs.WriteFile.write({ str = text }, path) } with Fs.WriteFile.runWithFileWrite with Fs.FileWrite.runWithIO

    /// 書いた Doc を、seed と全部違う値の上へ読む。
    def loadBack(name: String): Rec \ IO =
        run { DocSpec.loadOr(spec(), other(), docPath(name)) } with Fs.FileRead.runWithIO

    def written(name: String): Rec \ IO =
        clean(name);
        discard writeDocs(name);
        loadBack(name)

    @Test
    def testMissingDocIsWritten(): Unit \ {Assert, IO} =
        clean("missing");
        Assert.assertEq(expected = "書いた: ${docPath("missing")}" :: Nil, writeDocs("missing"))

    @Test
    def testExistingDocIsNotWritten(): Unit \ {Assert, IO} =
        clean("existing");
        writeText(docPath("existing"), "{}");
        Assert.assertEq(expected = Nil, writeDocs("existing"))

    @Test
    def testExistingDocKeepsItsContent(): Unit \ {Assert, IO} =
        clean("kept");
        writeText(docPath("kept"), "{}");
        discard writeDocs("kept");
        Assert.assertEq(expected = true, run { PaletteExport.isSameAsOnDisk(docPath("kept"), "{}") } with Fs.FileRead.runWithIO)

    @Test
    def testSecondWriteChangesNothing(): Unit \ {Assert, IO} =
        clean("twice");
        discard writeDocs("twice");
        Assert.assertEq(expected = Nil, writeDocs("twice"))

    @Test
    def testFloatRoundTrips(): Unit \ {Assert, IO} = Assert.assertEq(expected = 2.5, written("float")#f)

    @Test
    def testIntRoundTrips(): Unit \ {Assert, IO} = Assert.assertEq(expected = 7, written("int")#i)

    @Test
    def testTextRoundTrips(): Unit \ {Assert, IO} = Assert.assertEq(expected = "written", written("text")#t)

    @Test
    def testTextListRoundTrips(): Unit \ {Assert, IO} = Assert.assertEq(expected = "a" :: "b" :: Nil, written("textList")#tl)

    @Test
    def testBoolRoundTrips(): Unit \ {Assert, IO} = Assert.assertEq(expected = true, written("bool")#b)

    @Test
    def testHexRoundTrips(): Unit \ {Assert, IO} = Assert.assertEq(expected = "#003366", Color.toHex(written("hex")#h))

    @Test
    def testRgbRoundTrips(): Unit \ {Assert, IO} =
        let c = written("rgb")#rgb;
        Assert.assertEq(expected = 0.25 :: 0.5 :: 2.0 :: Nil, c#r :: c#g :: c#b :: Nil)

    @Test
    def testVec2RoundTrips(): Unit \ {Assert, IO} =
        let p = written("vec2")#v;
        Assert.assertEq(expected = 0.5 :: 0.25 :: Nil, p#x :: p#y :: Nil)

    @Test
    def testKeyListRoundTrips(): Unit \ {Assert, IO} =
        Assert.assertEq(expected = "Left" :: "A" :: Nil, written("keys")#keys |> List.map(k -> "${k}"))

    @Test
    def testChoiceRoundTrips(): Unit \ {Assert, IO} = Assert.assertEq(expected = Mode.Night, written("choice")#mode)

    @Test
    def testRecordRoundTrips(): Unit \ {Assert, IO} = Assert.assertEq(expected = 0.75, written("record")#inner#gain)

    @Test
    def testToJsonHasVersionOne(): Unit \ Assert =
        let version = JsonCodec.expectObject(DocSpec.toJson(spec(), seed())) |> Option.flatMap(Map.get("version")) |> Option.flatMap(JsonCodec.expectInt);
        Assert.assertEq(expected = Some(1), version)

    @Test
    def testToJsonReadsWithoutAnyLine(): Unit \ Assert =
        Assert.assertEq(expected = Nil, snd(DocSpec.read(spec(), other(), DocSpec.toJson(spec(), seed()))))

    @Test
    def testSchemaIsStillWrittenByWriteSchemas(): Unit \ {Assert, IO} =
        clean("schema");
        Assert.assertEq(expected = "書いた: ${schemaPath("schema")}" :: Nil, writeSchemas("schema"))

    @Test
    def testWrittenSchemaMatchesTheSpec(): Unit \ {Assert, IO} =
        clean("schema2");
        discard writeSchemas("schema2");
        Assert.assertEq(expected = Nil, writeSchemas("schema2"))
}
