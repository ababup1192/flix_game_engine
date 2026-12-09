// YarnLines（ノードの行の一覧・始める行・文のハッシュ）と Yarn.mapLines のテスト。
// 見本のシナリオは下の programText（YarnPatch・YarnStatus のテストも使う）。ハッシュの表は testdata/yarn-lines/hash.json
// （Go の tape のテストも同じ表を読む）。
mod TestYarnLines {

    /// 見本のシナリオ（t.yarn・ノード Station）。
    ///   10 地の文 11 地の文 12 <<audio se se_slap>> 13 <<if>> の中に 14 15 選択肢 16 → 17 18 chinatsu の台詞 19 <<jump Field>>
    ///   <<set>> と <<stop>> は行に載らない。ノード Field（21）: 23 25 と 24 <<camera zoom=1.3 time=1.2>>
    pub def programText(): String =
        "{\"version\": 3, \"files\": [\"t.yarn\"], \"variables\": [" +
        "{\"name\": \"$own_pace\", \"value\": false, \"file\": \"t.yarn\", \"line\": 2}," +
        "{\"name\": \"$trust\", \"value\": 0, \"file\": \"t.yarn\", \"line\": 3}," +
        "{\"name\": \"$label\", \"value\": \"a\", \"file\": \"t.yarn\", \"line\": 4}], \"nodes\": [" +
        "{\"title\": \"Station\", \"file\": \"t.yarn\", \"line\": 8, \"headers\": [], \"body\": [" +
        "{\"kind\": \"line\", \"line\": 10, \"text\": \"こいつを持っていきな\"}," +
        "{\"kind\": \"line\", \"line\": 11, \"text\": \"二つ目の行\"}," +
        "{\"kind\": \"command\", \"line\": 12, \"name\": \"audio\", \"args\": [\"se\", \"se_slap\"]}," +
        "{\"kind\": \"if\", \"line\": 13, \"clauses\": [{\"body\": [{\"kind\": \"line\", \"line\": 14, \"text\": \"枝の中の行\"}]}]}," +
        "{\"kind\": \"options\", \"line\": 15, \"options\": [{\"line\": 16, \"text\": \"選ぶ\", \"body\": [{\"kind\": \"line\", \"line\": 17, \"text\": \"選んだ後\"}]}]}," +
        "{\"kind\": \"line\", \"line\": 18, \"speaker\": \"chinatsu\", \"text\": \"最後\"}," +
        "{\"kind\": \"jump\", \"line\": 19, \"node\": \"Field\"}]}," +
        "{\"title\": \"Field\", \"file\": \"t.yarn\", \"line\": 21, \"headers\": [], \"body\": [" +
        "{\"kind\": \"line\", \"line\": 23, \"text\": \"野原の行\"}," +
        "{\"kind\": \"command\", \"line\": 24, \"name\": \"camera\", \"args\": [\"zoom=1.3\", \"time=1.2\"]}," +
        "{\"kind\": \"line\", \"line\": 25, \"text\": \"野原の続き\"}]}]}"

    pub def program(): Yarn.Program =
        Yarn.fromJson(programText()) |> Option.getWithDefault(Yarn.empty())

    /// 見本のノード Station の行。
    pub def stationRows(): List[YarnLines.Row] =
        Yarn.nodeOf("Station", program()) |> Option.map(YarnLines.rowsOf) |> Option.getWithDefault(Nil)

    def hashTable(): List[(String, String)] \ Fs.FileRead =
        let table = DocJson.readJson("../../testdata/yarn-lines/hash.json") |> Result.toOption
            |> Option.flatMap(JsonCodec.expectObject) |> Option.getWithDefault(Map.empty());
        table |> Map.toList |> List.filterMap(match (key, value) -> match value {
            case Util.Json.Json.JString(hash) => Some((key, hash))
            case _                            => None
        })

    // ── textHashOf ──

    @Test
    def testHashTableHasEntries(): Unit \ {Assert, Fs.FileRead} =
        Assert.assertTrue(List.length(hashTable()) >= 7)

    @Test
    def testHashOfEveryTableEntryMatches(): Unit \ {Assert, Fs.FileRead} =
        let wrong = hashTable() |> List.filter(match (text, want) -> YarnLines.textHashOf(text) != want);
        Assert.assertEq(expected = Nil, wrong)

    // ── rowsOf ──

    @Test
    def testRowsAreInWrittenOrderWithChoicesAndIfBodies(): Unit \ Assert =
        Assert.assertEq(expected = 10 :: 11 :: 12 :: 14 :: 16 :: 17 :: 18 :: 19 :: Nil, stationRows() |> List.map(r -> r#line))

    @Test
    def testCommandRowTextIsNameAndArgsInAngleBrackets(): Unit \ Assert =
        Assert.assertEq(expected = Some("<<audio se se_slap>>"), stationRows() |> List.find(r -> r#line == 12) |> Option.map(r -> r#text))

    @Test
    def testJumpRowTextIsTheJumpCommand(): Unit \ Assert =
        Assert.assertEq(expected = Some("<<jump Field>>"), stationRows() |> List.find(r -> r#line == 19) |> Option.map(r -> r#text))

    @Test
    def testCommandRowHasNoSay(): Unit \ Assert =
        Assert.assertEq(expected = Some(true), stationRows() |> List.find(r -> r#line == 12) |> Option.map(r -> Option.isEmpty(r#say)))

    @Test
    def testFileRowsIncludeEveryNodeOfTheFile(): Unit \ Assert =
        Assert.assertEq(expected = true, YarnLines.fileRowsOf("t.yarn", program()) |> List.exists(r -> r#line == 23))

    @Test
    def testFileRowsOfAnotherFileAreEmpty(): Unit \ Assert =
        Assert.assertEq(expected = Nil, YarnLines.fileRowsOf("u.yarn", program()) |> List.map(r -> r#line))

    // ── startLineOf ──

    @Test
    def testStartLineWithoutAtIsTheLine(): Unit \ Assert =
        Assert.assertEq(expected = 11, YarnLines.startLineOf(stationRows(), Some(11), None))

    @Test
    def testStartLineWithMatchingAtIsTheLine(): Unit \ Assert =
        Assert.assertEq(expected = 11, YarnLines.startLineOf(stationRows(), Some(11), Some(YarnLines.textHashOf("二つ目の行"))))

    @Test
    def testStartLineWithWrongAtFindsTheSameText(): Unit \ Assert =
        Assert.assertEq(expected = 11, YarnLines.startLineOf(stationRows(), Some(10), Some(YarnLines.textHashOf("二つ目の行"))))

    @Test
    def testStartLineWithUnknownAtIsTheHead(): Unit \ Assert =
        Assert.assertEq(expected = 0, YarnLines.startLineOf(stationRows(), Some(11), Some(YarnLines.textHashOf("消えた文"))))

    @Test
    def testStartLineOfACommandFindsItByItsText(): Unit \ Assert =
        Assert.assertEq(expected = 12, YarnLines.startLineOf(stationRows(), Some(10), Some(YarnLines.textHashOf("<<audio se se_slap>>"))))

    // ── sayLineBefore ──

    @Test
    def testSayLineBeforeACommandIsThePreviousSay(): Unit \ Assert =
        Assert.assertEq(expected = Some(11), YarnLines.sayLineBefore(stationRows(), 12))

    @Test
    def testSayLineBeforeASayLineIsNone(): Unit \ Assert =
        Assert.assertEq(expected = None, YarnLines.sayLineBefore(stationRows(), 11))

    @Test
    def testSayLineBeforeACommandWithNoSayBeforeIsNone(): Unit \ Assert =
        let rows = { line = 5, text = "<<bg a>>", say = None } :: Nil;
        Assert.assertEq(expected = None, YarnLines.sayLineBefore(rows, 5))

    // ── Yarn.mapLines ──

    def upper(line: Yarn.Line): Yarn.Line = { text = "#${line#text}" | line }

    def mappedTexts(): List[String] =
        let mapped = Yarn.mapLines(upper, program());
        Yarn.nodeOf("Station", mapped) |> Option.map(YarnLines.rowsOf) |> Option.getWithDefault(Nil)
            |> List.filter(r -> Option.nonEmpty(r#say)) |> List.map(r -> r#text)

    @Test
    def testMapLinesReachesChoicesAndIfBodies(): Unit \ Assert =
        Assert.assertEq(expected = "#こいつを持っていきな" :: "#二つ目の行" :: "#枝の中の行" :: "#選ぶ" :: "#選んだ後" :: "#最後" :: Nil, mappedTexts())

    @Test
    def testMapLinesLeavesCommandsAlone(): Unit \ Assert =
        let mapped = Yarn.mapLines(upper, program());
        Assert.assertEq(expected = Some("<<audio se se_slap>>"),
                        Yarn.nodeOf("Station", mapped) |> Option.flatMap(n -> YarnLines.rowsOf(n) |> List.find(r -> r#line == 12)) |> Option.map(r -> r#text))

    @Test
    def testMapLinesKeepsTheOriginal(): Unit \ Assert =
        let original = program();
        let mapped = Yarn.mapLines(upper, original);
        let firstOf = (p: Yarn.Program) -> Yarn.nodeOf("Station", p) |> Option.flatMap(n -> List.head(YarnLines.rowsOf(n))) |> Option.map(r -> r#text);
        Assert.assertEq(expected = (Some("#こいつを持っていきな"), Some("こいつを持っていきな")), (firstOf(mapped), firstOf(original)))
}
