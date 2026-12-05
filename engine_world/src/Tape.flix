// Tape — flow を流した結果（Flow.Outcome）から、テープの頁が読む tape.json の文字を作る純粋な書き手。
// 芯の欄（シーン・音・画面の物・問い）はいつも書き、ジャンルが足す欄は tracks（区間・点・値の列と、ジャンル固有の data）で書く。
// コマの書き出し・動画・公開・頁は知らない（外が足す欄の名前も持たない。知らない欄は外が足す）。
pub mod Tape {
    use Util.Json.Json
    use Tape.Internal.Values.{changesOf, intJson, numJson, pairJson, probeValue, roundSeconds, secondsAt, valueJson}
    use Tape.Internal.Clips.clipsOfFrames
    use Tape.Internal.Spans.{spanJson, spansOf}

    /// 画面に出ている物 1 つ。id = 物の名前（同じ物は同じ id）、name = 人に見せる名前、rect = design の px。
    pub type alias ScreenObject = { id = String, name = String, rect = Rect2.Rect2 }

    /// 区間（Timeline.Clip）に付けるタグ。id = ref で指される時だけ付ける識別子（空なら書かない）、label = 帯に出す字、
    /// ref = 「種類:id」の結び先（空なら書かない。割るのは最初の「:」だけ）。
    pub type alias ClipTag = { id = String, label = String, ref = String }

    /// 時刻の 1 点。at = 秒、payload = 点に添える JSON（無ければ JNull）。id・label・ref は ClipTag と同じ。
    pub type alias Marker = { at = Float64, id = String, label = String, ref = String, payload = Json }

    /// 値の列。points = (秒, 値)。値は数か文字だけ（数は折れ線・文字は階段で出る）。
    pub type alias Series = { name = String, points = List[(Float64, Json)] }

    /// ジャンルが足す 1 本のトラック。name = 一意の名前（空と重なりは toJson が Err）、version = data と汎用の欄の意味の版、
    /// title = 帯に出す名前（空なら name）、clips・markers・series = ジャンルを知らない読み手も帯に出せる汎用の形、
    /// data = ジャンル固有の JSON（名前と版を知る読み手だけが読む。無ければ JNull）。
    pub type alias Track = { name = String, version = Int32, title = String, clips = List[Timeline.Clip[ClipTag]],
                             markers = List[Marker], series = List[Series], data = Json }

    /// ゲームが渡す表。title = 題名、sceneNames = flow の mark の名前 → 人に見せる名前（無ければ mark の名前）、
    /// soundLabels = 音の素材の論理名 → 人に見せる名前（無ければ論理名）、hiddenSounds = 載せない音（UI の返事など）、
    /// probes = 載せる flow の問いの名前、probeRows = 問いの宣言（Flow.Table の probes。名前と読み方と doc を引く）、
    /// probeNames = 問いの表示名の上書き（無ければ問いの doc の頭）、objects = そのフレームの画面に出ている物（None なら載せない）、
    /// tracks = ジャンルが足すトラックの作り手（Err の文には作り手が自分の名前を入れる）。
    pub type alias Table[w] = {
        title = String,
        sceneNames = Map[String, String],
        soundLabels = Map[String, String],
        hiddenSounds = Set[String],
        probes = List[String],
        probeRows = List[Flow.ProbeRow[w]],
        probeNames = Map[String, String],
        objects = Option[w -> List[ScreenObject]],
        tracks = List[Run[w] -> Result[String, Track]]
    }

    /// 流した 1 回。game = ゲームのフォルダ名、flow = flow のパス、fps = flow の fps、design = 画面の大きさ（物の矩形を割る）、
    /// marks = flow に書いた mark の名前（書いた順。同じ名前は数えて止めるため Outcome の Map とは別に持つ）、outcome = 流した結果（途中で止まった時はそこまで）。
    pub type alias Run[w] = { game = String, flow = String, fps = Float64, design = Vec2.Vec2, marks = List[String], outcome = Flow.Outcome[w] }

    /// 何も差し出さない表（{ 変える欄 = … | Tape.emptyTable() } で要る欄だけ書く）。
    pub def emptyTable(): Table[w] =
        { title = "", sceneNames = Map.empty(), soundLabels = Map.empty(), hiddenSounds = Set.empty(), probes = Nil, probeRows = Nil,
          probeNames = Map.empty(), objects = None, tracks = Nil }

    /// tape.json の文字。同じ名前の mark・知らない問い・トラックの作り手の Err・トラック名の重なりと空は Err（理由の 1 行）。
    pub def toJson(table: Table[w], flowRun: Run[w]): Result[String, String] =
        let frames = flowRun#outcome#frames;
        let worlds = frames |> List.map(played -> played#step#after);
        let fps = flowRun#fps;
        let timeOf = i -> secondsAt(fps, i);
        let fields = forM (
            _      <- uniqueMarks(flowRun#marks);
            probes <- probesOf(table, fps, worlds);
            tracks <- tracksOf(table, flowRun)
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
                "probeNames" => Json.JObject(probeNamesOf(table) |> List.map(match (name, shown) -> (name, Json.JString(shown))) |> List.toMap),
                "tracks" => Json.JArray(tracks |> List.map(trackJson) |> List.toVector)
            };
            core
        };
        fields |> Result.map(all -> Util.Json.toPrettyString(2, Json.JObject(all)))

    // ── 止める所 ──

    /// 同じ名前の mark が無いか（テープのシーンは名前で引くので、2 つ目が 1 つ目を黙って上書きしないように止める）。
    def uniqueMarks(marks: List[String]): Result[String, Unit] =
        let counts = marks |> List.foldLeft((acc, name) -> Map.insertWith((a, b) -> a + b, name, 1, acc), Map.empty());
        let twice = counts |> Map.filter(n -> n > 1) |> Map.keysOf |> Set.toList;
        if (List.isEmpty(twice)) Ok(())
        else Err("同じ名前の mark がある: ${String.intercalate(", ", twice)}（テープのシーンは名前で引くので、mark の名前は 1 つずつにする）")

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
    def soundsOf(table: Table[w], fps: Float64, frames: List[Flow.Played[w]]): List[Json] =
        let (rows, _) = frames |> List.zipWithIndex |> List.foldLeft((acc, pair) -> {
            let (out, before) = acc;
            let (i, played) = pair;
            let now = played#step#sustained |> List.map(s -> s#name) |> List.toSet;
            let started = Set.difference(now, before) |> Set.toList |> List.map(name -> (name, "ambience"));
            let shots = played#step#sounds |> List.map(name -> (name, "se"));
            let here = List.append(started, shots) |> List.filter(match (name, _) -> not Set.memberOf(name, table#hiddenSounds))
                |> List.map(match (name, kind) -> Json.JObject(Map#{
                    "t" => numJson(secondsAt(fps, i)), "name" => Json.JString(name), "kind" => Json.JString(kind),
                    "label" => Json.JString(Map.getWithDefault(name, name, table#soundLabels)) }));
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

    // ── トラック ──

    /// 作り手を流してトラックにする（最初の Err で止める）。名前の空と重なりは Err。
    def tracksOf(table: Table[w], flowRun: Run[w]): Result[String, List[Track]] =
        forM (
            tracks <- table#tracks |> List.map(make -> make(flowRun)) |> Result.sequence;
            _      <- uniqueTrackNames(tracks)
        ) yield tracks

    /// トラックは名前で引くので、空の名前と重なりを止める（2 つ目が 1 つ目を黙って隠さないように）。
    def uniqueTrackNames(tracks: List[Track]): Result[String, Unit] =
        let names = tracks |> List.map(t -> t#name);
        let counts = names |> List.foldLeft((acc, name) -> Map.insertWith((a, b) -> a + b, name, 1, acc), Map.empty());
        let twice = counts |> Map.filter(n -> n > 1) |> Map.keysOf |> Set.toList;
        if (List.exists(String.isEmpty, names)) Err("トラックの名前が空（name は 1 文字以上で、トラックごとに 1 つずつにする）")
        else if (List.isEmpty(twice)) Ok(())
        else Err("同じ名前のトラックがある: ${String.intercalate(", ", twice)}（トラックは名前で引くので、name は 1 つずつにする）")

    def objectOf(fields: List[Map[String, Json]]): Map[String, Json] =
        fields |> List.foldLeft((acc, part) -> Map.union(part, acc), Map.empty())

    /// 空なら欄ごと書かない字の欄。
    def stringField(key: String, value: String): Map[String, Json] =
        if (String.isEmpty(value)) Map.empty() else Map#{ key => Json.JString(value) }

    /// 秒は小数 3 桁に丸め、clips は start 順・markers は at 順・series は秒順に並べ、series は前と同じ値の点を落とす。
    def trackJson(t: Track): Json =
        let clips = t#clips |> Sort.sortStableBy(c -> roundSeconds(c#start)) |> List.map(clipJson);
        let markers = t#markers |> Sort.sortStableBy(m -> roundSeconds(m#at)) |> List.map(markerJson);
        let series = t#series |> List.map(seriesJson);
        Json.JObject(objectOf(List#{
            Map#{ "name" => Json.JString(t#name), "version" => intJson(t#version),
                  "clips" => Json.JArray(List.toVector(clips)), "markers" => Json.JArray(List.toVector(markers)),
                  "series" => Json.JArray(List.toVector(series)) },
            stringField("title", t#title),
            if (t#data == Json.JNull) Map.empty() else Map#{ "data" => t#data }
        }))

    def clipJson(c: Timeline.Clip[ClipTag]): Json =
        Json.JObject(objectOf(List#{
            Map#{ "start" => numJson(roundSeconds(c#start)), "dur" => numJson(roundSeconds(c#dur)), "label" => Json.JString(c#tag#label) },
            stringField("id", c#tag#id),
            stringField("ref", c#tag#ref)
        }))

    def markerJson(m: Marker): Json =
        Json.JObject(objectOf(List#{
            Map#{ "at" => numJson(roundSeconds(m#at)), "label" => Json.JString(m#label) },
            stringField("id", m#id),
            stringField("ref", m#ref),
            if (m#payload == Json.JNull) Map.empty() else Map#{ "payload" => m#payload }
        }))

    def seriesJson(s: Series): Json =
        let points = s#points |> List.map(match (t, v) -> (roundSeconds(t), v)) |> Sort.sortStableBy(match (t, _) -> t) |> droppedRepeats;
        Json.JObject(Map#{ "name" => Json.JString(s#name),
                           "points" => Json.JArray(points |> List.map(match (t, v) -> pairJson(t, v)) |> List.toVector) })

    /// 前に残した点と同じ値の点を落とす（先頭は必ず残る）。
    def droppedRepeats(points: List[(Float64, Json)]): List[(Float64, Json)] =
        let (kept, _) = points |> List.foldLeft((acc, point) -> {
            let (out, prev) = acc;
            let (_, v) = point;
            if (prev == Some(v)) (out, prev) else (point :: out, Some(v))
        }, (Nil, None));
        List.reverse(kept)

    // ── 時刻表から ──

    /// 時刻表から区間を作る。各フレームの World から (時刻表, 再生位置) を引き、tag の Active が続く間を tape の秒の Clip 1 つにまとめる
    /// （待ち・seek があっても時刻表の秒でなく流したフレームの秒）。tags は渡さず各フレームの時刻表の clipsOf から引く。
    /// seek で進みが戻ったら区切り、1 フレーム未満・長さ 0 のクリップも前後のフレームの境で 1 つ出す。秒は素のまま（toJson が丸める）。
    pub def clipsOfTimeline(tagOf: a -> ClipTag, timelineAt: w -> Option[(Timeline.Timeline[a], Timeline.Playhead)],
                            flowRun: Run[w]): List[Timeline.Clip[ClipTag]] with Order[a] =
        let frames = flowRun#outcome#frames |> List.map(played -> timelineAt(played#step#after));
        clipsOfFrames(flowRun#fps, frames) |> List.map(c -> { tag = tagOf(c#tag), start = c#start, dur = c#dur })
}
