// engine の Tape.toJson が、今の TapeOut.toJson と同じ Outcome で同じ tape.json を書くこと。
// 下の openOf・speakersOf は、ノベルが Tape.Dialogue を組む時の写し（TapeOut の同名の関数と同じ読み方）。
mod TestTapeCore {

    use fge::{App, Color, DocJson, Flow, JsonCodec, Resources, Tape, Yarn}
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

    // ── Dialogue の写し ──

    def singleFile(nodes: List[String], res: Res.Res): Result[String, Unit] =
        let files = nodes |> List.filterMap(n -> Yarn.nodeOf(n, res#dialogue) |> Option.map(found -> found#source#file)) |> List.distinct;
        if (List.length(files) <= 1) Ok(()) else Err("flow が 2 つ以上の .yarn にまたがっている")

    def yarnOf(node: String, cursors: List[String], res: Res.Res): String =
        let fromCursor = cursors |> List.find(c -> not String.isEmpty(c))
            |> Option.flatMap(c -> String.splitOn({substr = ":"}, c) |> List.head);
        let fromNode = Yarn.nodeOf(node, res#dialogue) |> Option.map(n -> n#source#file);
        (if (Option.isEmpty(fromCursor)) fromNode else fromCursor) |> Option.getWithDefault("")

    def speakerRows(res: Res.Res): List[ThemeDoc.Speaker] =
        ("" :: StoryDoc.speakerIds(res#story)) |> List.map(id -> {
            let row = ThemeDoc.speakerOf(id, res#theme);
            if (String.isEmpty(row#name)) { name = StoryDoc.nameOf(id, res#story) | row } else row
        })

    def speakersOf(res: Res.Res): List[Tape.Speaker] =
        speakerRows(res) |> List.map(s -> { id = s#id, name = s#name, color = Color.toHex(s#color), ink = Color.toHex(s#ink) })

    def linesOf(node: String, res: Res.Res): List[Tape.Line] =
        let names = speakerRows(res) |> List.map(s -> (s#id, s#name)) |> List.toMap;
        Yarn.nodeOf(node, res#dialogue) |> Option.map(ScriptEdits.rowsOf) |> Option.getWithDefault(Nil)
            |> List.map(row -> { id = row#line, node = node, text = row#text,
                                 speaker = row#say |> Option.map(line -> Map.getWithDefault(line#speaker, line#speaker, names)) })

    def openOf(outcome: Flow.Outcome[AppState]): Result[String, Tape.Opened] =
        let worlds = outcome#frames |> List.map(played -> played#step#after);
        let res = outcome#last#resources;
        let cursors = worlds |> List.map(h -> World.talkCursorOf(h#world));
        let nodes = worlds |> List.map(h -> World.talkNodeOf(h#world)) |> List.filter(n -> not String.isEmpty(n)) |> List.distinct;
        let node = List.head(nodes) |> Option.getWithDefault("");
        singleFile(nodes, res) |> Result.map(_ ->
            { yarn = yarnOf(node, cursors, res), node = node, lines = nodes |> List.flatMap(n -> linesOf(n, res)), speakers = speakersOf(res) })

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

    def newTable(old: TapeOut.Table): Tape.Table[AppState] =
        { title = old#title, sceneNames = old#sceneNames, soundLabels = old#soundLabels, hiddenSounds = old#hiddenSounds,
          probes = old#probes, probeRows = E2e.table()#probes, probeNames = old#probeNames,
          objects = Some(old#objects),
          dialogue = Some({ open = openOf, cursor = h -> World.talkCursorOf(h#world), choices = TapeOut.choicesOf, messageBox = Some(old#msg) }) }

    /// 同じ Outcome から、今の TapeOut と Tape の tape.json（木）を作る。
    def bothOf(): Result[String, (Map[String, Json], Map[String, Json])] \ Fs.FileRead =
        let r = resOf(programText());
        let app = TestKit.app(r, TestKit.w0(r));
        let design = Layout.size(Layout.Fit.Regular);
        let title = Resources.of(r, TestKit.w0(r));
        let marks = "start" :: "opening" :: Nil;
        let toTree = (text: String) -> DocJson.parse(text) |> Option.flatMap(JsonCodec.expectObject) |> Option.toOk("tape.json が JSON でない");
        forM (
            script  <- Flow.Parse.parseText(Flow.vocabOf(app, title), "tape-test.flow", flowText()) |> Result.mapErr(Flow.Parse.problemsText);
            outcome <- Flow.play(app, { design = design, limit = 600 }, script, { world = title, state = App.freshStepState() }) |> Result.mapErr(f -> f#why);
            oldText <- TapeOut.toJson(oldTable(), { game = "g", flow = "tape-test.flow", fps = script#fps, design = design, marks = marks, outcome = outcome });
            newText <- Tape.toJson(newTable(oldTable()), { game = "g", flow = "tape-test.flow", fps = script#fps, design = design, marks = marks, outcome = outcome });
            before  <- toTree(oldText);
            after   <- toTree(newText)
        ) yield (before, after)

    def printed(tree: Map[String, Json]): String = Util.Json.toPrettyString(2, Json.JObject(tree))

    @Test
    def testToJsonWritesTheSameTextAsTapeOut(): Unit \ {Assert, Fs.FileRead} =
        // 外の欄（playUrl）と schema を除いて、字まで一致する。
        let same = bothOf() |> Result.map(match (before, after) -> (printed(Map.remove("playUrl", before)), printed(Map.remove("schema", after))));
        Assert.assertEq(expected = Ok(true), same |> Result.map(match (a, b) -> a == b))

    @Test
    def testOutcomeCoversChoicesSoundsAndScenes(): Unit \ {Assert, Fs.FileRead} =
        // 一致の確かめが空の欄どうしの比べにならないよう、選択肢・音・シーンが載っている。
        let counts = bothOf() |> Result.map(match (_, after) -> (arrayLength("choices", after), arrayLength("sounds", after), arrayLength("scenes", after)));
        Assert.assertEq(expected = Ok(true), counts |> Result.map(match (a, b, c) -> a >= 1 and b >= 2 and c == 2))

    @Test
    def testSchemaIsTwo(): Unit \ {Assert, Fs.FileRead} =
        Assert.assertEq(expected = Ok(Some(2)), bothOf() |> Result.map(match (_, after) -> Map.get("schema", after) |> Option.flatMap(JsonCodec.expectInt)))

    def arrayLength(key: String, root: Map[String, Json]): Int32 = match Map.get(key, root) {
        case Some(Json.JArray(items)) => Vector.length(items)
        case _                        => 0
    }
}
