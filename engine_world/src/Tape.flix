// Tape — flow を流した結果（Flow.Outcome）から、テープの頁が読む tape.json の文字を作る純粋な書き手。
// 芯の欄（シーン・音・画面の物・問い）はいつも書き、セリフの欄（台詞・選択肢・メッセージウィンドウ）は Dialogue を渡した時だけ書く。
// コマの書き出し・動画・公開・頁は知らない（外が足す欄の名前も持たない。知らない欄は外が足す）。
pub mod Tape {
    use Util.Json.Json
    use Tape.Internal.Values.{changesOf, intJson, numJson, pairJson, probeValue, secondsAt, valueJson}
    use Tape.Internal.Spans.{spanJson, spansOf}

    /// 画面に出ている物 1 つ。id = 物の名前（同じ物は同じ id）、name = 人に見せる名前、rect = design の px。
    pub type alias ScreenObject = { id = String, name = String, rect = Rect2.Rect2 }

    /// メッセージウィンドウの寸法（テープの頁が直した台詞を重ねる所）。x0 / x1 = 字の左右の端（画面の幅に対する割合）、
    /// cy = ウィンドウの縦の真ん中、lh = 行の高さ、padTop / padBot = 最初の行の字の下端までと最後の行の下の空き、
    /// font = 字の大きさ（ここまでは画面の高さに対する割合）、cps = 1 秒に出す字の数、
    /// when = 重ねてよいフレームの条件（問いの名前 → 値。全部そろう時だけ重ねる。空ならいつでも）。
    pub type alias MessageBox = { x0 = Float64, x1 = Float64, cy = Float64, lh = Float64, padTop = Float64, padBot = Float64, font = Float64, cps = Float64,
                                  when = Map[String, String] }

    /// 台詞の 1 行。id = 行の番号、node = そのノード、speaker = 話し手の表示名（None ならコマンドの行）、text = 台詞かコマンドの字。
    pub type alias Line = { id = Int32, node = String, speaker = Option[String], text = String }

    /// 話し手 1 人。id = 話し手の id（地の文は空）、name = 表示名、color・ink = 「#rrggbb」の字。
    pub type alias Speaker = { id = String, name = String, color = String, ink = String }

    /// 選択肢を選んだ所。at = 選択肢が出たフレーム、line = 最初の選択肢の行、node = そのノード、
    /// options = 選択肢の字（出した順）、picked = 選んだ番号（options の何番目か）、question = 選択肢を出していた時の台詞（無ければ空）。
    pub type alias Choice = { at = Int32, line = Int32, node = String, options = List[String], picked = Int32, question = String }

    /// 流した間に開いたシナリオ。yarn = シナリオのファイル、node = 最初に開いたノード、lines = 開いたノードの行、speakers = 話し手（地の文が先頭）。
    pub type alias Opened = { yarn = String, node = String, lines = List[Line], speakers = List[Speaker] }

    /// セリフの口。open = 流した結果からシナリオを引く（2 つ以上のファイルにまたがる等は Err）、
    /// cursor = World の実行位置「ファイル:行」（無ければ空）、choices = 流した全フレームから選んだ所を出す、
    /// messageBox = 載せるならメッセージウィンドウの寸法（when の問いは Table の probes に居ること）。
    pub type alias Dialogue[w] = {
        open = Flow.Outcome[w] -> Result[String, Opened],
        cursor = w -> String,
        choices = List[Flow.Played[w]] -> List[Choice],
        messageBox = Option[MessageBox]
    }

    /// ゲームが渡す表。title = 題名、sceneNames = flow の mark の名前 → 人に見せる名前（無ければ mark の名前）、
    /// soundLabels = 音の素材の論理名 → 人に見せる名前（無ければ論理名）、hiddenSounds = 載せない音（UI の返事など）、
    /// probes = 載せる flow の問いの名前、probeRows = 問いの宣言（Flow.Table の probes。名前と読み方と doc を引く）、
    /// probeNames = 問いの表示名の上書き（無ければ問いの doc の頭）、objects = そのフレームの画面に出ている物（None なら載せない）、
    /// dialogue = セリフの口（None ならセリフの欄は書かない）。
    pub type alias Table[w] = {
        title = String,
        sceneNames = Map[String, String],
        soundLabels = Map[String, String],
        hiddenSounds = Set[String],
        probes = List[String],
        probeRows = List[Flow.ProbeRow[w]],
        probeNames = Map[String, String],
        objects = Option[w -> List[ScreenObject]],
        dialogue = Option[Dialogue[w]]
    }

    /// 流した 1 回。game = ゲームのフォルダ名、flow = flow のパス、fps = flow の fps、design = 画面の大きさ（物の矩形を割る）、
    /// marks = flow に書いた mark の名前（書いた順。同じ名前は数えて止めるため Outcome の Map とは別に持つ）、outcome = 流した結果（途中で止まった時はそこまで）。
    pub type alias Run[w] = { game = String, flow = String, fps = Float64, design = Vec2.Vec2, marks = List[String], outcome = Flow.Outcome[w] }

    /// 何も差し出さない表（{ 変える欄 = … | Tape.emptyTable() } で要る欄だけ書く）。
    pub def emptyTable(): Table[w] =
        { title = "", sceneNames = Map.empty(), soundLabels = Map.empty(), hiddenSounds = Set.empty(), probes = Nil, probeRows = Nil,
          probeNames = Map.empty(), objects = None, dialogue = None }

    /// tape.json の文字。同じ名前の mark・知らない問い・Dialogue が開けない時は Err（理由の 1 行）。
    pub def toJson(table: Table[w], flowRun: Run[w]): Result[String, String] =
        let frames = flowRun#outcome#frames;
        let worlds = frames |> List.map(played -> played#step#after);
        let fps = flowRun#fps;
        let timeOf = i -> secondsAt(fps, i);
        let fields = forM (
            _        <- uniqueMarks(flowRun#marks);
            _        <- messageBoxKnown(table);
            probes   <- probesOf(table, fps, worlds);
            dialogue <- dialogueFields(table, flowRun, worlds)
        ) yield {
            let core = Map#{
                "schema" => intJson(2),
                "game" => Json.JString(flowRun#game),
                "title" => Json.JString(table#title),
                "flow" => Json.JString(flowRun#flow),
                "fps" => intJson(Float64.tryToInt32(Float64.round(fps)) |> Option.getWithDefault(30)),
                "duration" => numJson(timeOf(List.length(frames))),
                "scenes" => Json.JArray(scenesOf(table, flowRun) |> List.toVector),
                "sounds" => Json.JArray(soundsOf(table, fps, frames) |> List.toVector),
                "objects" => Json.JArray(spansOf(fps, flowRun#design, worlds |> List.map(objectsOf(table))) |> List.map(spanJson) |> List.toVector),
                "probes" => Json.JObject(probes),
                "probeNames" => Json.JObject(probeNamesOf(table) |> List.map(match (name, shown) -> (name, Json.JString(shown))) |> List.toMap)
            };
            Map.union(dialogue, core)
        };
        fields |> Result.map(all -> Util.Json.toPrettyString(2, Json.JObject(all)))

    // ── 止める所 ──

    /// 同じ名前の mark が無いか（テープのシーンは名前で引くので、2 つ目が 1 つ目を黙って上書きしないように止める）。
    def uniqueMarks(marks: List[String]): Result[String, Unit] =
        let counts = marks |> List.foldLeft((acc, name) -> Map.insertWith((a, b) -> a + b, name, 1, acc), Map.empty());
        let twice = counts |> Map.filter(n -> n > 1) |> Map.keysOf |> Set.toList;
        if (List.isEmpty(twice)) Ok(())
        else Err("同じ名前の mark がある: ${String.intercalate(", ", twice)}（テープのシーンは名前で引くので、mark の名前は 1 つずつにする）")

    /// メッセージウィンドウの when が見る問いは、載せる問い（probes）の中に無いと頁で読めない。
    def messageBoxKnown(table: Table[w]): Result[String, Unit] =
        let probes = List.toSet(table#probes);
        let whens = table#dialogue |> Option.flatMap(d -> d#messageBox) |> Option.map(m -> m#when) |> Option.getWithDefault(Map.empty());
        Map.keysOf(whens) |> Set.toList |> List.find(name -> not Set.memberOf(name, probes))
            |> Option.map(name -> Err("msg の when の問い '${name}' が probes に無い"))
            |> Option.getWithDefault(Ok())

    // ── 欄ごと ──

    def objectsOf(table: Table[w]): w -> List[ScreenObject] = match table#objects {
        case Some(f) => f
        case None    => _ -> Nil
    }

    /// mark → シーン（書いた順）。
    def scenesOf(table: Table[w], flowRun: Run[w]): List[Json] =
        flowRun#marks |> List.filterMap(name -> Map.get(name, flowRun#outcome#marks) |> Option.map(at ->
            Json.JObject(Map#{
                "id" => Json.JString(name),
                "name" => Json.JString(Map.getWithDefault(name, name, table#sceneNames)),
                "t" => numJson(secondsAt(flowRun#fps, at))
            })))

    /// 鳴った音: 一発の音（ambience 以外は se）と、鳴り続ける音の鳴り始め（前のフレームに無かった物 = ambience）。
    /// Dialogue があれば line = 同じフレームの実行位置。
    def soundsOf(table: Table[w], fps: Float64, frames: List[Flow.Played[w]]): List[Json] =
        let lineAt = (played: Flow.Played[w]) -> match table#dialogue {
            case Some(d) => Map#{ "line" => lineJson(d#cursor(played#step#after)) }
            case None    => Map.empty()
        };
        let (rows, _) = frames |> List.zipWithIndex |> List.foldLeft((acc, pair) -> {
            let (out, before) = acc;
            let (i, played) = pair;
            let now = played#step#sustained |> List.map(s -> s#name) |> List.toSet;
            let line = lineAt(played);
            let started = Set.difference(now, before) |> Set.toList |> List.map(name -> (name, "ambience"));
            let shots = played#step#sounds |> List.map(name -> (name, "se"));
            let here = List.append(started, shots) |> List.filter(match (name, _) -> not Set.memberOf(name, table#hiddenSounds))
                |> List.map(match (name, kind) -> Json.JObject(Map.union(line, Map#{
                    "t" => numJson(secondsAt(fps, i)), "name" => Json.JString(name), "kind" => Json.JString(kind),
                    "label" => Json.JString(Map.getWithDefault(name, name, table#soundLabels)) })));
            (List.reverse(here) ::: out, now)
        }, (Nil, Set.empty()));
        List.reverse(rows)

    /// 選んだ問いをフレームごとに読み、変わった所だけ [秒, 値] に。
    def probesOf(table: Table[w], fps: Float64, worlds: List[w]): Result[String, Map[String, Json]] =
        let rows = table#probeRows |> List.map(row -> (row#name, row#read)) |> List.toMap;
        table#probes |> List.map(name -> match Map.get(name, rows) {
            case Some(read) =>
                let values = worlds |> List.map(probeValue(read));
                Ok((name, Json.JArray(changesOf(values) |> List.map(match (i, v) -> pairJson(secondsAt(fps, i), valueJson(v))) |> List.toVector)))
            case None => Err("知らない問い '${name}'（Flow.Table の probes の名前を書く）")
        }) |> Result.sequence |> Result.map(List.toMap)

    /// 問いの表示名: 上書きが無ければ doc の頭（「（」か「。」の前）。
    def probeNamesOf(table: Table[w]): List[(String, String)] =
        let docs = table#probeRows |> List.map(row -> (row#name, row#doc)) |> List.toMap;
        table#probes |> List.map(name -> (name, Map.get(name, table#probeNames)
            |> Option.getWithDefault(shortDoc(Map.getWithDefault(name, name, docs)))))

    def shortDoc(doc: String): String =
        let cut = (sep, text) -> String.splitOn({substr = sep}, text) |> List.head |> Option.getWithDefault(text);
        cut("。", cut("（", doc))

    // ── セリフの欄 ──

    /// Dialogue がある時だけの欄（無ければ空）。
    def dialogueFields(table: Table[w], flowRun: Run[w], worlds: List[w]): Result[String, Map[String, Json]] =
        match table#dialogue {
            case None    => Ok(Map.empty())
            case Some(d) => d#open(flowRun#outcome) |> Result.map(opened -> dialogueJson(d, opened, flowRun, worlds))
        }

    def dialogueJson(d: Dialogue[w], opened: Opened, flowRun: Run[w], worlds: List[w]): Map[String, Json] =
        let fps = flowRun#fps;
        let cursors = worlds |> List.map(d#cursor);
        Map#{
            "yarn" => Json.JString(opened#yarn),
            "node" => Json.JString(opened#node),
            "timeline" => Json.JArray(changesOf(cursors) |> List.map(match (i, cursor) -> pairJson(secondsAt(fps, i), lineJson(cursor))) |> List.toVector),
            "lines" => Json.JObject(opened#lines |> List.map(line -> (Int32.toString(line#id), lineRowJson(line))) |> List.toMap),
            "speaker" => Json.JObject(opened#speakers |> List.map(s -> (s#name, Json.JString(s#id))) |> List.toMap),
            "speakers" => Json.JArray(opened#speakers |> List.map(speakerJson) |> List.toVector),
            "branches" => Json.JArray(Vector.empty()),
            "choices" => Json.JArray(d#choices(flowRun#outcome#frames) |> List.map(choiceJson(fps)) |> List.toVector),
            "msg" => d#messageBox |> Option.map(messageBoxJson) |> Option.getWithDefault(Json.JNull)
        }

    /// 「ファイル:行」の行の番号（空・読めなければ None）。
    def lineNumberOf(cursor: String): Option[Int32] =
        String.splitOn({substr = ":"}, cursor) |> List.last |> Option.flatMap(Int32.fromString)

    def lineJson(cursor: String): Json = lineNumberOf(cursor) |> Option.map(intJson) |> Option.getWithDefault(Json.JNull)

    def lineRowJson(line: Line): Json = match line#speaker {
        case Some(who) => Json.JObject(Map#{ "who" => Json.JString(who), "text" => Json.JString(line#text), "node" => Json.JString(line#node) })
        case None      => Json.JObject(Map#{ "cmd" => Json.JString(line#text), "node" => Json.JString(line#node) })
    }

    def speakerJson(s: Speaker): Json =
        Json.JObject(Map#{ "id" => Json.JString(s#id), "name" => Json.JString(s#name),
                           "color" => Json.JString(s#color), "ink" => Json.JString(s#ink) })

    def choiceJson(fps: Float64, c: Choice): Json =
        Json.JObject(Map#{ "t" => numJson(secondsAt(fps, c#at)), "line" => intJson(c#line), "node" => Json.JString(c#node),
                           "options" => Json.JArray(c#options |> List.map(Json.JString) |> List.toVector), "picked" => intJson(c#picked),
                           "question" => Json.JString(c#question) })

    def messageBoxJson(m: MessageBox): Json =
        Json.JObject(Map#{ "x0" => numJson(m#x0), "x1" => numJson(m#x1), "cy" => numJson(m#cy), "lh" => numJson(m#lh),
                           "padTop" => numJson(m#padTop), "padBot" => numJson(m#padBot), "font" => numJson(m#font), "cps" => numJson(m#cps),
                           "when" => Json.JObject(Map.map(Json.JString, m#when)) })
}
