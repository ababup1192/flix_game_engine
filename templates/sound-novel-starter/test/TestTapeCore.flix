// TapeOut.toJson が書くセリフの欄と、Tape.toJson に TapeDialogue.dialogueTrack を足して書く tracks の dialogue が、同じ Outcome で同じ中身になること。
mod TestTapeCore {

    use fge::{App, DocJson, Flow, JsonCodec, Resources, Tape, Yarn}
    use Util.Json.Json

    type alias AppState = Resources.With[Res.Res, World.World]

    /// 見本のシナリオ（t.yarn・ノード Station → 選択肢 → Field）。
    ///   Station（8）: 9 <<audio ambience amb_river>> 10 <<audio se se_slap>> 11 地の文 12 選択肢
    ///     13「右へ」→ 14 <<jump Field>> / 15「左へ」→ 16 千夏の台詞 17 <<jump Field>>
    ///   Field（19）: 21 地の文
    def programText(): String =
        let say = (n: Int32, who: String) -> "{\"kind\": \"line\", \"line\": ${Int32.toString(n)}, " + who + "\"text\": \"夏草の駅に降りると、蜩の声が押し寄せてきた。\"}";
        "{\"version\": 3, \"files\": [\"t.yarn\"], \"variables\": [], \"nodes\": [" +
        "{\"title\": \"Station\", \"file\": \"t.yarn\", \"line\": 8, \"headers\": [], \"body\": [" +
        "{\"kind\": \"command\", \"line\": 9, \"name\": \"audio\", \"args\": [\"ambience\", \"amb_river\"]}," +
        "{\"kind\": \"command\", \"line\": 10, \"name\": \"audio\", \"args\": [\"se\", \"se_slap\"]}," +
        say(11, "") + "," +
        "{\"kind\": \"options\", \"line\": 12, \"options\": [" +
        "{\"line\": 13, \"text\": \"右へ\", \"body\": [{\"kind\": \"jump\", \"line\": 14, \"node\": \"Field\"}]}," +
        "{\"line\": 15, \"text\": \"左へ\", \"body\": [" + say(16, "\"speaker\": \"chinatsu\", ") + "," +
        "{\"kind\": \"jump\", \"line\": 17, \"node\": \"Field\"}]}]}]}," +
        "{\"title\": \"Field\", \"file\": \"t.yarn\", \"line\": 19, \"headers\": [], \"body\": [" + say(21, "") + "]}]}"

    def flowText(): String =
        "fps 10\nmark start\nwait 0.5\ntap confirm\nmark opening\ndrive reader until choice max 30\nwait 0.3\ntap next\nwait 0.3\ntap confirm\n" +
        "drive reader until talkLine=t.yarn:21 max 30\nwait 0.5\n"

    def resOf(text: String): Res.Res \ Fs.FileRead =
        let program = Yarn.fromJson(text) |> Option.getWithDefault(Yarn.empty());
        Res.withDialogue(program, TestKit.res()) |> TestKit.withOpening("Station")

    // ── 表 ──

    def oldTable(): TapeOut.Table =
        { title = "見本", sceneNames = Map#{ "opening" => "はじめ" }, soundLabels = Map#{ "se_slap" => "叩く" },
          hiddenSounds = Set#{ "ui_open" },
          msg = { x0 = 0.1, x1 = 0.9, cy = 0.8, lh = 0.05, padTop = 0.1, padBot = 0.1, font = 0.04, cps = 30.0, when = Map#{ "logSize" => "3" } },
          probes = "logSize" :: Nil, probeNames = Map.empty(), playUrl = "",
          objects = h -> FlowVideo.objectsOf(View.emptyFonts(), Layout.Fit.Regular, h#resources, h#world) }

    /// whens = ゲームが tape.json へ載せる問いの名前（メッセージウィンドウの when が見る問いが居る所）。
    def newTable(old: TapeOut.Table, whens: Set[String]): Tape.Table[AppState] =
        { title = old#title, sceneNames = old#sceneNames, soundLabels = old#soundLabels, hiddenSounds = old#hiddenSounds,
          probes = old#probes, probeRows = E2e.table()#probes, probeNames = old#probeNames,
          objects = Some(old#objects),
          tracks = TapeDialogue.dialogueTrack(old#msg, whens) :: Nil }

    def runOf(): Result[String, Tape.Run[AppState]] \ Fs.FileRead =
        let r = resOf(programText());
        let app = TestKit.app(r, TestKit.w0(r));
        let design = Layout.size(Layout.Fit.Regular);
        let title = Resources.of(r, TestKit.w0(r));
        forM (
            script  <- Flow.Parse.parseText(Flow.vocabOf(app, title), "tape-test.flow", flowText()) |> Result.mapErr(Flow.Parse.problemsText);
            outcome <- Flow.play(app, { design = design, limit = 600 }, script, { world = title, state = App.freshStepState() }) |> Result.mapErr(f -> f#why)
        ) yield { game = "g", flow = "tape-test.flow", fps = script#fps, design = design, marks = "start" :: "opening" :: Nil, outcome = outcome }

    def toTree(text: String): Result[String, Map[String, Json]] =
        DocJson.parse(text) |> Option.flatMap(JsonCodec.expectObject) |> Option.toOk("tape.json が JSON でない")

    /// 同じ Outcome から、今の TapeOut と Tape（dialogue トラック付き）の tape.json（木）を作る。
    def bothOf(): Result[String, (Map[String, Json], Map[String, Json])] \ Fs.FileRead =
        forM (
            flowRun <- runOf();
            oldText <- TapeOut.toJson(oldTable(), flowRun);
            newText <- Tape.toJson(newTable(oldTable(), List.toSet(oldTable()#probes)), flowRun);
            before  <- toTree(oldText);
            after   <- toTree(newText)
        ) yield (before, after)

    // ── 木の読み方 ──

    def itemsOf(key: String, root: Map[String, Json]): List[Json] = match Map.get(key, root) {
        case Some(Json.JArray(items)) => Vector.toList(items)
        case _                        => Nil
    }

    def objectOf(json: Json): Map[String, Json] = match json {
        case Json.JObject(fields) => fields
        case _                    => Map.empty()
    }

    def dialogueOf(tree: Map[String, Json]): Map[String, Json] =
        itemsOf("tracks", tree) |> List.map(objectOf) |> List.find(t -> Map.get("name", t) == Some(Json.JString("dialogue"))) |> Option.getWithDefault(Map.empty())

    def fieldsOf(keys: List[String], tree: Map[String, Json]): Map[String, Json] =
        tree |> Map.filterWithKey((key, _) -> List.memberOf(key, keys))

    def cursorPoints(track: Map[String, Json]): List[Json] =
        itemsOf("series", track) |> List.map(objectOf) |> List.find(s -> Map.get("name", s) == Some(Json.JString("cursor")))
            |> Option.map(s -> itemsOf("points", s)) |> Option.getWithDefault(Nil)

    /// 点を旧の choices の 1 行の形（t と payload の欄）に戻す。
    def asChoice(marker: Json): Json =
        let m = objectOf(marker);
        Json.JObject(Map.union(Map.get("payload", m) |> Option.map(objectOf) |> Option.getWithDefault(Map.empty()),
                               Map.get("at", m) |> Option.map(at -> Map#{ "t" => at }) |> Option.getWithDefault(Map.empty())))

    def idOf(clip: Json): Json = Map.get("id", objectOf(clip)) |> Option.getWithDefault(Json.JNull)

    /// 旧の timeline の [秒, 行] のうち行がある物の行を、区間の id（字）に。
    def lineIdOf(point: Json): List[Json] = match point {
        case Json.JArray(pair) => Vector.nth(1, pair) |> Option.flatMap(JsonCodec.expectInt) |> Option.map(n -> Json.JString(Int32.toString(n))) |> Option.toList
        case _                 => Nil
    }

    // ── テスト ──

    @Test
    def testTrackDataHoldsTheScriptFieldsOfTheOldWriter(): Unit \ {Assert, Fs.FileRead} =
        let keys = "yarn" :: "node" :: "lines" :: "speaker" :: "speakers" :: "msg" :: Nil;
        let same = bothOf() |> Result.map(match (before, after) ->
            (fieldsOf(keys, before), Map.get("data", dialogueOf(after)) |> Option.map(objectOf) |> Option.getWithDefault(Map.empty())));
        Assert.assertEq(expected = Ok(true), same |> Result.map(match (a, b) -> a == b))

    @Test
    def testCursorSeriesIsTheOldTimeline(): Unit \ {Assert, Fs.FileRead} =
        let same = bothOf() |> Result.map(match (before, after) -> (itemsOf("timeline", before), cursorPoints(dialogueOf(after))));
        Assert.assertEq(expected = Ok(true), same |> Result.map(match (a, b) -> a == b))

    @Test
    def testMarkersAreTheOldChoices(): Unit \ {Assert, Fs.FileRead} =
        let same = bothOf() |> Result.map(match (before, after) -> (itemsOf("choices", before), itemsOf("markers", dialogueOf(after)) |> List.map(asChoice)));
        Assert.assertEq(expected = Ok(true), same |> Result.map(match (a, b) -> a == b))

    @Test
    def testClipsAreTheLinesTheCursorStoodOn(): Unit \ {Assert, Fs.FileRead} =
        let same = bothOf() |> Result.map(match (before, after) ->
            (itemsOf("timeline", before) |> List.flatMap(lineIdOf), itemsOf("clips", dialogueOf(after)) |> List.map(idOf)));
        Assert.assertEq(expected = Ok(true), same |> Result.map(match (a, b) -> a == b))

    @Test
    def testOutcomeCoversChoicesSoundsAndScenes(): Unit \ {Assert, Fs.FileRead} =
        // 一致の確かめが空の欄どうしの比べにならないよう、選択肢・区間・音・シーンが載っている。
        let counts = bothOf() |> Result.map(match (_, after) ->
            (List.length(itemsOf("markers", dialogueOf(after))), List.length(itemsOf("clips", dialogueOf(after))),
             List.length(itemsOf("sounds", after)), List.length(itemsOf("scenes", after))));
        Assert.assertEq(expected = Ok(true), counts |> Result.map(match (a, b, c, d) -> a >= 1 and b >= 3 and c >= 2 and d == 2))

    @Test
    def testSchemaIsTwo(): Unit \ {Assert, Fs.FileRead} =
        Assert.assertEq(expected = Ok(Some(2)), bothOf() |> Result.map(match (_, after) -> Map.get("schema", after) |> Option.flatMap(JsonCodec.expectInt)))

    @Test
    def testWhenOfAProbeThatIsNotCarriedIsRejected(): Unit \ {Assert, Fs.FileRead} =
        let written = runOf() |> Result.flatMap(flowRun -> Tape.toJson(newTable(oldTable(), Set.empty()), flowRun));
        Assert.assertEq(expected = true, Result.isErr(written))
}
