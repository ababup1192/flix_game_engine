// App.Internal.LiveDebug — ライブエディタ向けの観測・巻き戻し・Doc 即時差し替え（App.RemoteDebug から切り出した部品）。

pub mod App.Internal.LiveDebug {

    use Util.Json.Json

    /// objects ビューの JSON（HUD テキスト・スプライト・矩形を手前順で返し、全面背景とシェーダは除外）。
    pub def objectsJson(rect: Rect2.Rect2, hitList: List[Annotate.Hit], limit: Int32): String =
        objectsJsonWithRoles(rect, Nil, hitList, limit)

    /// 対話層の z 範囲（dialogueZ）から各 Hit の意味ロール（"dialogue" | "hud" | "entity"）を導出して JSON 化。
    pub def objectsJsonWithRoles(rect: Rect2.Rect2, dialogueZ: List[(Int32, Int32)], hitList: List[Annotate.Hit], limit: Int32): String =
        let vpArea = Float64.max(1.0, rect#size#x * rect#size#y);
        let areaOf = h -> Float64.max(0.0, h#aabb#size#x * h#aabb#size#y);
        let isBg = h -> h#kind == "shader" or (h#kind == "box" and areaOf(h) >= vpArea * 0.85);
        let entries =
            hitList |> List.filter(h -> not isBg(h)) |> Sort.sortStableBy(areaOf) |> Sort.sortStableBy(h -> 0 - h#zIndex)
                |> List.take(limit) |> List.zipWithIndex |> List.map(match (idx, h) -> objectEntryJson(idx, roleOfZ(dialogueZ, h#zIndex), h));
        JsonCodec.encodeObject(("objects", Json.JArray(List.toVector(entries))) :: Nil) |> Util.Json.ToJson.toJson |> Json.toCompactString

    def roleOfZ(dialogueZ: List[(Int32, Int32)], z: Int32): String =
        let inDialogue = List.exists(match (lo, hi) -> z >= lo and z <= hi, dialogueZ);
        if (inDialogue) "dialogue"
        else if (z >= ZBand.hudBase()) "hud"
        else "entity"

    def objectEntryJson(idx: Int32, role: String, h: Annotate.Hit): Json =
        let r = v -> Float64.tryToInt32(Float64.round(v)) |> Option.getWithDefault(0);
        let lbl = if (h#name == "") h#kind else h#name;
        JsonCodec.encodeObject(
            ("id", Json.JString("${h#kind}_${idx}"))
            :: ("kind", Json.JString(h#kind))
            :: ("role", Json.JString(role))
            :: ("label", Json.JString(lbl))
            :: ("x", Json.JNumber(Int32.toBigDecimal(r(h#aabb#position#x))))
            :: ("y", Json.JNumber(Int32.toBigDecimal(r(h#aabb#position#y))))
            :: ("w", Json.JNumber(Int32.toBigDecimal(r(h#aabb#size#x))))
            :: ("h", Json.JNumber(Int32.toBigDecimal(r(h#aabb#size#y))))
            :: ("z", Json.JNumber(Int32.toBigDecimal(h#zIndex)))
            :: Nil
        )

    /// 構造化ライブイベントのカテゴリ名を短い文字列へ変換する。
    pub def categoryName(cat: App.LiveEventCategory): String = match cat {
        case App.LiveEventCategory.Audio     => "audio"
        case App.LiveEventCategory.Dialogue  => "dialogue"
        case App.LiveEventCategory.Gameplay  => "gameplay"
        case App.LiveEventCategory.Custom(s) => s
    }

    /// 音キュー＋プラグインライブイベントを直近 256 件リングバッファへ積む。
    pub def appendLiveEvents(frame: Int64, sounds: List[String], custom: List[App.LiveEvent],
                             prev: List[Annotate.RecordedEvent], prevTruncated: Bool): (List[Annotate.RecordedEvent], Bool) =
        let audioEvs = sounds |> List.map(s -> { frame = frame, category = "audio", id = s, label = s });
        let customEvs = custom |> List.map(e -> { frame = frame, category = categoryName(e#category), id = e#id, label = e#label });
        let added = List.append(audioEvs, customEvs);
        if (List.isEmpty(added)) (prev, prevTruncated)
        else {
            let combined = List.append(added, prev);
            let over = List.length(combined) > 256;
            (List.take(256, combined), prevTruncated or over)
        }

    /// GET /state?view=events&since=<frame> の JSON 応答（時系列順・増分取得・truncated 付き）。
    pub def eventsJson(sinceFrame: Option[Int64], events: List[Annotate.RecordedEvent], truncated: Bool): String =
        let filtered = match sinceFrame {
            case None    => events
            case Some(s) => events |> List.filter(e -> e#frame > s)
        };
        let rows = filtered |> List.reverse |> List.map(e -> JsonCodec.encodeObject(
            ("frame", Json.JNumber(Int64.toBigDecimal(e#frame)))
            :: ("category", Json.JString(e#category))
            :: ("id", Json.JString(e#id))
            :: ("label", Json.JString(e#label))
            :: Nil
        ));
        JsonCodec.encodeObject(
            ("truncated", Json.JBool(truncated))
            :: ("events", Json.JArray(List.toVector(rows)))
            :: Nil
        ) |> Json.toCompactString

    /// GET で許可する読み取り専用経路のホワイトリスト（それ以外の GET は HTTP 405 / WASM error:405）。
    pub def isReadOnlyGetRoute(path: String): Bool = match path {
        case "/help"   => true
        case "/state"  => true
        case "/diag"   => true
        case "/starts" => true
        case "/shots"  => true
        case _         => false
    }

    /// スクラブの戻りフレーム数を履歴長（0..histLen-1）へ丸める。
    pub def clampScrub(asked: Int32, histLen: Int32): Int32 =
        let maxBack = Int32.max(0, histLen - 1);
        Int32.max(0, Int32.min(maxBack, asked))

    /// 鳴った効果音キューを直近イベント列（新しい順・最大 64 件）へ積む。
    pub def appendEvents(frame: Int64, sounds: List[String], prev: List[(Int64, String)]): List[(Int64, String)] =
        if (List.isEmpty(sounds)) prev
        else List.take(64, List.append(sounds |> List.map(s -> (frame, s)), prev))

    /// GET /state の 1 行目ヘッダ（frame / mode / history / scrub / events）を組み立てる。
    pub def stateHeader(shownFrame: Int64, paused: Bool, histLen: Int32, scrub: Int32, events: List[(Int64, String)]): String =
        stateHeaderWithInputs(shownFrame, paused, histLen, scrub, events, "")

    /// stateHeader に RewindHistory 由来の入力スパン（inputs=s-e:tok,...）を付与する。
    pub def stateHeaderWithInputs(shownFrame: Int64, paused: Bool, histLen: Int32, scrub: Int32,
                                  events: List[(Int64, String)], inputsToken: String): String =
        let modeName = if (paused) "halted" else "running";
        let evPart =
            if (List.isEmpty(events)) ""
            else " events=" + (events |> List.reverse |> List.map(match (f, name) -> "${f}:${name}") |> String.intercalate(","));
        let inPart = if (String.isEmpty(inputsToken)) "" else " inputs=${inputsToken}";
        "ok frame=${shownFrame} mode=${modeName} history=${histLen} scrub=${scrub}${evPart}${inPart}\n"

    /// RewindHistory の時系列フレーム入力列から、連続押下スパン文字列（"start-end:tok,..."）を生成する（最大 maxSpans 件）。
    pub def inputSpansToken(frames: List[App.Internal.RewindHistory.FrameInput], maxSpans: Int32): String =
        let (active, closedRev) = List.foldLeft(stepInputFrame, (Map.empty(), Nil), frames);
        let remaining = Map.toList(active) |> List.map(match (tok, (s, e)) -> (s, e, tok));
        let all: List[(Int64, Int64, String)] = List.append(List.reverse(closedRev), remaining) |> Sort.sortStableBy(match (s, _, tok) -> (s, tok));
        let total = List.length(all);
        let kept = if (total > maxSpans) List.drop(total - maxSpans, all) else all;
        kept |> List.map(match (s, e, tok) -> "${s}-${e}:${tok}") |> String.intercalate(",")

    def stepInputFrame(acc: (Map[String, (Int64, Int64)], List[(Int64, Int64, String)]),
                       fi: App.Internal.RewindHistory.FrameInput): (Map[String, (Int64, Int64)], List[(Int64, Int64, String)]) =
        let (active, closedRev) = acc;
        let f = fi#frame;
        let toks0 = Set.toList(fi#input#down) |> List.map(inputKeyToken) |> List.toSet;
        let toks = if (fi#input#mouseDown) Set.insert("Mouse", toks0) else toks0;
        let closedNow = Map.toList(active) |> List.filterMap(match (tok, (s, e)) ->
            if (Set.memberOf(tok, toks)) None else Some((s, e, tok))
        );
        let nextActive = Set.toList(toks) |> List.foldLeft((m, tok) -> match Map.get(tok, active) {
            case Some((s, _)) => Map.insert(tok, (s, f), m)
            case None         => Map.insert(tok, (f, f), m)
        }, Map.empty());
        (nextActive, List.append(closedNow, closedRev))

    def inputKeyToken(k: GameEngine.Key): String = match k {
        case GameEngine.Key.Left      => "L"
        case GameEngine.Key.A         => "L"
        case GameEngine.Key.Right     => "R"
        case GameEngine.Key.D         => "R"
        case GameEngine.Key.Up        => "U"
        case GameEngine.Key.W         => "U"
        case GameEngine.Key.Down      => "D"
        case GameEngine.Key.S         => "D"
        case GameEngine.Key.Space     => "F"
        case GameEngine.Key.Enter     => "F"
        case GameEngine.Key.Z         => "F"
        case GameEngine.Key.X         => "X"
        case GameEngine.Key.Backspace => "X"
        case _                        => ToString.toString(k)
    }

    /// 監視中の Doc のパスから、POST /doc の対象パスを選ぶ（明示指定 -> 最初の *.game.json -> 先頭）。
    pub def resolveDocPath(requested: Option[String], watchPaths: List[String]): Option[String] =
        match requested |> Option.map(String.trim) |> Option.filter(s -> not String.isEmpty(s)) {
            case Some(p) =>
                if (List.memberOf(p, watchPaths)) Some(p)
                else watchPaths |> List.find(w -> String.endsWith(suffix = "/" + p, w) or w == p)
            case None =>
                match watchPaths |> List.find(w -> String.endsWith(suffix = ".game.json", w)) {
                    case Some(p) => Some(p)
                    case None    => List.head(watchPaths)
                }
        }

    /// 特定のパスだけメモリ上の JSON 文字列を返す Fs.FileRead ハンドラで f を実行する。
    pub def withMemoryFile(targetPath: String, text: String, f: Unit -> a \ ef + Fs.FileRead): a \ ef + Fs.FileRead =
        run { f() } with handler Fs.FileRead {
            def read(path, k) =
                if (path == targetPath) k(Ok(text))
                else k(Fs.FileRead.read(path))
            def readLines(path, k) =
                if (path == targetPath) k(Ok(TextSplit.lines(text)))
                else k(Fs.FileRead.readLines(path))
            def readBytes(path, k) =
                if (path == targetPath) k(Ok(String.toBytes(text)))
                else k(Fs.FileRead.readBytes(path))
        }

    /// App.withDocTable / watchFile で登録された Doc リローダを使って World の Doc を即時差し替える。
    /// body が空なら実ファイルから再読込し、非空ならメモリ上の JSON で差し替える（Web WASM でも即効く）。
    pub def applyDoc(app: App.App[w, ef], requestedPath: Option[String], body: String, world: w): Result[String, (String, w)] \ Fs.FileRead =
        applyDocNoInline(0, app, requestedPath, body, world)

    // WhyNot: depth を受けて自己再帰の形にする — Flix のインライナが DevTools.handled へ丸ごと展開して JVM 64KB 上限を超えるのを防ぐ。
    def applyDocNoInline(depth: Int32, app: App.App[w, ef], requestedPath: Option[String], body: String, world: w): Result[String, (String, w)] \ Fs.FileRead =
        if (depth > 0) applyDocNoInline(depth - 1, app, requestedPath, body, world)
        else {
            let watches = App.Internal.RecFields.simOf(App.rec(app))#watch;
            let paths = watches |> List.map(fst);
            match resolveDocPath(requestedPath, paths) {
                case None => Err("no watched doc registered (use App.withDocTable or App.watchFile)")
                case Some(chosenPath) =>
                    let reloaders = watches |> List.filter(match (p, _) -> p == chosenPath) |> List.map(snd);
                    let runAll = () -> reloaders |> List.foldLeft((acc, reload) -> reload(acc), world);
                    let nextWorld =
                        if (String.isEmpty(String.trim(body))) runAll()
                        else withMemoryFile(chosenPath, body, runAll);
                    Ok((chosenPath, nextWorld))
            }
        }

    /// ループバックのホスト（127.0.0.1 / localhost / [::1]、ポート付き可）か。
    pub def isLoopbackHost(hostport: String): Bool =
        let s = String.toLowerCase(String.trim(hostport));
        let host =
            if (String.startsWith({ prefix = "[" }, s)) {
                match String.indexOfLeft({ substr = "]" }, s) {
                    case Some(i) => String.slice({ start = 1 }, { end = i }, s)
                    case None    => s
                }
            } else {
                match String.indexOfLeft({ substr = ":" }, s) {
                    case Some(i) => String.takeLeft(i, s)
                    case None    => s
                }
            };
        host == "127.0.0.1" or host == "localhost" or host == "::1"

    /// Origin ヘッダが空（CLI 等）またはループバック由来か。
    pub def isAllowedOrigin(origin: String): Bool =
        let s = String.toLowerCase(String.trim(origin));
        if (String.isEmpty(s)) true
        else {
            let afterScheme =
                if (String.startsWith({ prefix = "http://" }, s)) Some(String.dropLeft(7, s))
                else if (String.startsWith({ prefix = "https://" }, s)) Some(String.dropLeft(8, s))
                else None;
            match afterScheme {
                case None => false
                case Some(rest) =>
                    let hostport = match String.indexOfLeft({ substr = "/" }, rest) {
                        case Some(i) => String.takeLeft(i, rest)
                        case None    => rest
                    };
                    isLoopbackHost(hostport)
            }
        }

    /// HTTP リクエストの Host / Origin / Sec-Fetch-Site がローカル利用として許可されるか。
    pub def isAllowedHttpHeaders(host: String, origin: String, secFetchSite: String): Bool =
        let hostOk = String.isEmpty(String.trim(host)) or isLoopbackHost(host);
        let originOk = isAllowedOrigin(origin);
        let sfsOk = String.toLowerCase(String.trim(secFetchSite)) != "cross-site";
        hostOk and originOk and sfsOk

    /// HTTP ボディの上限（8MB）。
    pub def maxHttpBodyBytes(): Int32 = 8 * 1024 * 1024

    /// GET /help の本文。
    pub def helpText(maxFrames: Int32): String =
        "remote debug protocol (all responses are text/plain)\n"
        + "\n"
        + "GET  /help                    this text\n"
        + "GET  /state?view=&rect=&since= observe without advancing (view=status|summary|full|scene|objects|events|shot|none)\n"
        + "GET  /diag                    last drawn frame's diagnostics and timing as one JSON line (frame, diag, timing).\n"
        + "     not updated while halted or during POST /step: it answers the frame before the halt\n"
        + "POST /halt                    pause the game (lockstep mode)\n"
        + "POST /resume                  resume realtime play\n"
        + "POST /scrub?back=N            pause and display N frames ago from history\n"
        + "POST /doc[?path=]             hot-swap Doc from JSON body (in-memory) or disk\n"
        + "POST /render                  run the game's registered render (App.onRenderRequest)\n"
        + "POST /render?async=1          accept and answer \"ok accepted job=N\" at once\n"
        + "GET  /render                  requested= done= running= job numbers, then [last] result.\n"
        + "GET  /starts                  the start registry (App.withStarts): name, default args, doc\n"
        + "GET  /shots                   the render scenes (App.withShots): shot:NAME and doc (POST /start?name=shot:NAME)\n"
        + "POST /start?name=N&k=v[&view=shot]  rebuild a fresh world from start N and swap it in\n"
        + "POST /step?view=&rect=&until=&max=&trace=&dt=\n"
        + "POST /flow?path=&apply=1&repeat=N\n"
        + "POST /duck?on=1|0[&bus=a,b]   drop the mixer buses to volume 0; on=0 restores.\n"
        + "POST /<path>?k=v              game-registered handler (App.onRequest), if wired\n"
        + "\n"
        + "query params:\n"
        + "  view=status|summary|full|scene|objects|events|shot|none\n"
        + "  since=N        for view=events: only return events with frame > N\n"
        + "  max=N          frame cap for this request (default 1200, max ${maxFrames})\n"
}
