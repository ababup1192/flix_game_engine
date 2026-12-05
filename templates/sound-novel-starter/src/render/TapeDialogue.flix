// TapeDialogue — flow を流した結果（Flow.Outcome）から、ノベルが tape.json の tracks へ足す dialogue トラック（Tape.Track）を作る（純粋）。
// 区間（台詞の行）・点（選択肢を選んだ所）・値の列（実行位置）は engine の汎用の形で出し、ノベル固有の中身（話し手の色・行の表・メッセージウィンドウ）は data へ置く。
// 使い方は { tracks = TapeDialogue.dialogueTrack(box, probeNames) :: Nil | Tape.emptyTable() }。
mod TapeDialogue {
    use fge::{App, Color, Emit, Flow, Resources, Tape, Timeline, Yarn}
    use Util.Json.Json
    use TapeJson.{intJson, numJson, secondsAt}

    type alias AppState = Resources.With[Res.Res, World.World]

    /// メッセージウィンドウの寸法（テープの頁が直した台詞を重ねる所）。x0 / x1 = 字の左右の端（画面の幅に対する割合）、
    /// cy = ウィンドウの縦の真ん中、lh = 行の高さ、padTop / padBot = 最初の行の字の下端までと最後の行の下の空き、
    /// font = 字の大きさ（ここまでは画面の高さに対する割合）、cps = 1 秒に出す字の数、
    /// when = 重ねてよいフレームの条件（問いの名前 → 値。全部そろう時だけ重ねる。空ならいつでも）。
    pub type alias MessageBox = { x0 = Float64, x1 = Float64, cy = Float64, lh = Float64, padTop = Float64, padBot = Float64, font = Float64, cps = Float64,
                                  when = Map[String, String] }

    /// 台詞の 1 行。id = 行の番号、node = そのノード、speaker = 話し手の表示名（None ならコマンドの行）、text = 台詞かコマンドの字。
    type alias Line = { id = Int32, node = String, speaker = Option[String], text = String }

    /// 話し手 1 人。id = 話し手の id（地の文は空）、name = 表示名、color・ink = 「#rrggbb」の字。
    type alias Speaker = { id = String, name = String, color = String, ink = String }

    /// 選択肢を選んだ所。at = 選択肢が出たフレーム、line = 最初の選択肢の行、node = そのノード、
    /// options = 選択肢の字（出した順）、picked = 選んだ番号（options の何番目か）、question = 選択肢を出していた時の台詞（無ければ空）。
    pub type alias Choice = { at = Int32, line = Int32, node = String, options = List[String], picked = Int32, question = String }

    /// 流した間に開いたシナリオ。yarn = シナリオのファイル、node = 最初に開いたノード、lines = 開いたノードの行、speakers = 話し手（地の文が先頭）。
    type alias Opened = { yarn = String, node = String, lines = List[Line], speakers = List[Speaker] }

    /// dialogue トラックの名前と版（data と汎用の欄の意味の版）。頁が名前と版で特別に読む。
    pub def trackName(): String = "dialogue"

    pub def trackVersion(): Int32 = 1

    /// dialogue トラックを作る。box = メッセージウィンドウの寸法、probeNames = ゲームが tape.json へ載せる問いの名前（box の when が見る問いはこの中に要る）。
    /// 2 つ以上の .yarn にまたがる flow と、載せない問いを when が見ている時は Err（理由の 1 行）。
    // WhyNot: when の問いを作る時に渡させる — 載っていない問いを頁が読むと、重ねるフレームを決められず黙って重ならない。
    pub def dialogueTrack(box: MessageBox, probeNames: Set[String], flowRun: Tape.Run[AppState]): Result[String, Tape.Track] =
        forM (
            _      <- boxWhenKnown(box, probeNames);
            opened <- openOf(flowRun#outcome)
        ) yield trackOf(box, opened, flowRun)

    // ── 止める所 ──

    /// box の when が見る問いは、載せる問いの中に無いと頁で読めない。
    def boxWhenKnown(box: MessageBox, probeNames: Set[String]): Result[String, Unit] =
        Map.keysOf(box#when) |> Set.toList |> List.find(name -> not Set.memberOf(name, probeNames))
            |> Option.map(name -> Err("dialogue: msg の when の問い '${name}' が probes に無い"))
            |> Option.getWithDefault(Ok())

    /// 開いたノードが 1 つの .yarn に収まっているか（行の番号は 1 つのファイルの行）。
    def singleFile(nodes: List[String], res: Res.Res): Result[String, Unit] =
        let files = nodes |> List.filterMap(n -> Yarn.nodeOf(n, res#dialogue) |> Option.map(found -> found#source#file)) |> List.distinct;
        if (List.length(files) <= 1) Ok(())
        else Err("dialogue: flow が 2 つ以上の .yarn にまたがっている: ${String.intercalate(", ", files)}（行の番号は 1 つのファイルの行。1 つの .yarn の中で止める flow にする）")

    // ── シナリオ ──

    /// 流した結果から開いたシナリオを引く（開いていなければ空）。
    def openOf(outcome: Flow.Outcome[AppState]): Result[String, Opened] =
        let worlds = outcome#frames |> List.map(played -> played#step#after);
        let res = outcome#last#resources;
        let cursors = worlds |> List.map(h -> World.talkCursorOf(h#world));
        let nodes = nodesOf(worlds);
        let node = List.head(nodes) |> Option.getWithDefault("");
        singleFile(nodes, res) |> Result.map(_ ->
            { yarn = yarnOf(node, cursors, res), node = node, lines = nodes |> List.flatMap(n -> linesOf(n, res)), speakers = speakersOf(res) })

    /// 流した間に開いたノード（開いた順・1 つずつ。開いていなければ空）。
    def nodesOf(worlds: List[AppState]): List[String] =
        worlds |> List.map(h -> World.talkNodeOf(h#world)) |> List.filter(n -> not String.isEmpty(n)) |> changesOf |> List.map(snd) |> List.distinct

    /// シナリオのファイル（実行位置のファイル。位置が出なかった時はノードの書いてあるファイル）。
    def yarnOf(node: String, cursors: List[String], res: Res.Res): String =
        let fromCursor = cursors |> List.find(c -> not String.isEmpty(c))
            |> Option.flatMap(c -> String.splitOn({substr = ":"}, c) |> List.head);
        let fromNode = Yarn.nodeOf(node, res#dialogue) |> Option.map(n -> n#source#file);
        (if (Option.isEmpty(fromCursor)) fromNode else fromCursor) |> Option.getWithDefault("")

    /// 地の文と各話し手の色の行（地の文が先頭）。name が空の行は novel.story.json の呼び名。
    def speakerRows(res: Res.Res): List[ThemeDoc.Speaker] =
        ("" :: StoryDoc.speakerIds(res#story)) |> List.map(id -> {
            let row = ThemeDoc.speakerOf(id, res#theme);
            if (String.isEmpty(row#name)) { name = StoryDoc.nameOf(id, res#story) | row } else row
        })

    def speakersOf(res: Res.Res): List[Speaker] =
        speakerRows(res) |> List.map(s -> { id = s#id, name = s#name, color = Color.toHex(s#color), ink = Color.toHex(s#ink) })

    /// ノードの文（選択肢と <<if>> の中も）。字は ScriptEdits.rowsOf と同じ（「ここから遊ぶ」の前の文のハッシュをこの字で作る）。
    def linesOf(node: String, res: Res.Res): List[Line] =
        let names = speakerRows(res) |> List.map(s -> (s#id, s#name)) |> List.toMap;
        Yarn.nodeOf(node, res#dialogue) |> Option.map(ScriptEdits.rowsOf) |> Option.getWithDefault(Nil)
            |> List.map(row -> { id = row#line, node = node, text = row#text,
                                 speaker = row#say |> Option.map(line -> Map.getWithDefault(line#speaker, line#speaker, names)) })

    // ── トラック ──

    def trackOf(box: MessageBox, opened: Opened, flowRun: Tape.Run[AppState]): Tape.Track =
        let frames = flowRun#outcome#frames;
        let fps = flowRun#fps;
        let cursors = frames |> List.map(played -> World.talkCursorOf(played#step#after#world));
        { name = trackName(), version = trackVersion(), title = "台本",
          clips = clipsOf(fps, List.length(frames), cursors, opened#lines),
          markers = choicesOf(frames) |> List.zipWithIndex |> List.map(match (n, c) -> markerOf(fps, n, c)),
          series = { name = "cursor", points = changesOf(cursors) |> List.map(match (i, cursor) -> (secondsAt(fps, i), lineJson(cursor))) } :: Nil,
          data = dataOf(box, opened) }

    /// 行ごとの区間: 実行位置がその行に居た間（位置が出ていない間は作らない）。label = 「話し手: 字」（コマンドは字だけ）。
    def clipsOf(fps: Float64, frameCount: Int32, cursors: List[String], lines: List[Line]): List[Timeline.Clip[Tape.ClipTag]] =
        let changes = changesOf(cursors);
        let ends = List.map(fst, List.drop(1, changes)) ::: (frameCount :: Nil);
        List.zip(changes, ends) |> List.filterMap(match ((i, cursor), end) ->
            lineNumberOf(cursor) |> Option.map(line ->
                { tag = { id = Int32.toString(line), label = labelOf(line, lines), ref = "" },
                  start = Int32.toFloat64(i) / fps, dur = Int32.toFloat64(end - i) / fps }))

    def labelOf(line: Int32, lines: List[Line]): String =
        lines |> List.find(l -> l#id == line) |> Option.map(l -> match l#speaker {
            case Some(who) => "${who}: ${l#text}"
            case None      => l#text
        }) |> Option.getWithDefault("")

    /// 選択肢を選んだ点。ref = 最初の選択肢の行の区間（dialogue:行）。
    def markerOf(fps: Float64, n: Int32, c: Choice): Tape.Marker =
        { at = secondsAt(fps, c#at), id = "choice${Int32.toString(n + 1)}", label = if (String.isEmpty(c#question)) "選択肢" else c#question,
          ref = "${trackName()}:${Int32.toString(c#line)}",
          payload = Json.JObject(Map#{ "line" => intJson(c#line), "node" => Json.JString(c#node),
                                       "options" => Json.JArray(c#options |> List.map(Json.JString) |> List.toVector),
                                       "picked" => intJson(c#picked), "question" => Json.JString(c#question) }) }

    /// ノベル固有の欄（頁が名前と版を知って読む）。lines = 行の番号 → {who, text, node} / {cmd, node}、speaker = 表示名 → id。
    def dataOf(box: MessageBox, opened: Opened): Json =
        Json.JObject(Map#{
            "yarn" => Json.JString(opened#yarn),
            "node" => Json.JString(opened#node),
            "lines" => Json.JObject(opened#lines |> List.map(line -> (Int32.toString(line#id), lineRowJson(line))) |> List.toMap),
            "speaker" => Json.JObject(opened#speakers |> List.map(s -> (s#name, Json.JString(s#id))) |> List.toMap),
            "speakers" => Json.JArray(opened#speakers |> List.map(speakerJson) |> List.toVector),
            "msg" => boxJson(box)
        })

    def lineRowJson(line: Line): Json = match line#speaker {
        case Some(who) => Json.JObject(Map#{ "who" => Json.JString(who), "text" => Json.JString(line#text), "node" => Json.JString(line#node) })
        case None      => Json.JObject(Map#{ "cmd" => Json.JString(line#text), "node" => Json.JString(line#node) })
    }

    def speakerJson(s: Speaker): Json =
        Json.JObject(Map#{ "id" => Json.JString(s#id), "name" => Json.JString(s#name),
                           "color" => Json.JString(s#color), "ink" => Json.JString(s#ink) })

    def boxJson(m: MessageBox): Json =
        Json.JObject(Map#{ "x0" => numJson(m#x0), "x1" => numJson(m#x1), "cy" => numJson(m#cy), "lh" => numJson(m#lh),
                           "padTop" => numJson(m#padTop), "padBot" => numJson(m#padBot), "font" => numJson(m#font), "cps" => numJson(m#cps),
                           "when" => Json.JObject(Map.map(Json.JString, m#when)) })

    // ── 読み方 ──

    /// 値が変わったフレームだけ（先頭のフレームは必ず載る）。
    def changesOf(values: List[a]): List[(Int32, a)] with Eq[a] =
        let (kept, _) = values |> List.zipWithIndex |> List.foldLeft((acc, pair) -> {
            let (out, prev) = acc;
            let (i, v) = pair;
            if (prev == Some(v)) (out, prev) else ((i, v) :: out, Some(v))
        }, (Nil, None));
        List.reverse(kept)

    /// 「ファイル:行」の行の番号（空・読めなければ None）。
    def lineNumberOf(cursor: String): Option[Int32] =
        String.splitOn({substr = ":"}, cursor) |> List.last |> Option.flatMap(Int32.fromString)

    /// 位置が出ていない間は null（値の列の欠け）。
    def lineJson(cursor: String): Json = lineNumberOf(cursor) |> Option.map(intJson) |> Option.getWithDefault(Json.JNull)

    // ── 選択肢 ──

    /// 選択肢を選んだ所（2 つ以上の選択肢だけ・選んだ順）。
    // WhyNot: 選択肢が消えたことで選んだと決めない — 同じ選択肢へすぐ戻る作りでは消えず、バックログで戻った時やロードした時は選ばずに消える。
    pub def choicesOf(frames: List[Flow.Played[AppState]]): List[Choice] =
        let (found, _, _) = frames |> List.zipWithIndex |> List.foldLeft((acc, pair) -> {
            let (out, shown, since) = acc;
            let (i, played) = pair;
            let chosen = if (pickedDuring(played#step)) pickedIn(played#step) |> Option.map(c -> { at = since | c }) else None;
            let now = optionTexts(played#step#after#world);
            let shownSince = if (now == shown and Option.isEmpty(chosen)) since else i;
            (Option.toList(chosen) ::: out, now, shownSince)
        }, (Nil, Nil, 0));
        List.reverse(found)

    def optionTexts(w: World.World): List[String] = World.choicesOf(w) |> List.map(option -> option#line#text)

    /// このフレームの中で選択肢を選んだか（このフレームに溜まった World の出来事に Picked があるか）。
    def pickedDuring(step: App.TraceStep[AppState]): Bool =
        Emit.since(step#before#world#events, step#after#world#events) |> List.exists(e -> e == World.Event.Picked)

    /// 選んだフレームの前に出ていた 2 つ以上の選択肢と、選んだ番号（at は呼ぶ側が埋める）。
    // WhyNot: カーソルだけで番号を決めない — 指で押す時はカーソルを動かさずにその番号を選ぶ。選んだ字（バックログの一番新しい「選んだ」行）で引き、同じ字が 2 つある時だけカーソルを使う。
    def pickedIn(step: App.TraceStep[AppState]): Option[Choice] =
        let before = step#before#world;
        let offered = World.readOf(before) |> Option.map(WorldRead.offeredOf) |> Option.getWithDefault(Nil);
        let options = offered |> List.map(option -> option#line#text);
        let cursor = World.readOf(before) |> Option.map(r -> r#choiceCursor) |> Option.getWithDefault(0);
        forM (
            _      <- if (List.length(options) >= 2) Some(()) else None;
            text   <- World.logOf(step#after#world) |> List.findMap(choseText);
            picked <- if (List.head(List.drop(cursor, options)) == Some(text)) Some(cursor) else List.indexOf(text, options);
            first  <- List.head(offered)
        ) yield { at = 0, line = first#line#source#line, node = World.talkNodeOf(before), options = options, picked = picked,
                  question = World.pageOf(before)#current |> Option.map(line -> line#text) |> Option.getWithDefault("") }

    def choseText(entry: World.Entry): Option[String] = match entry {
        case World.Entry.Chose(text) => Some(text)
        case _                       => None
    }
}
