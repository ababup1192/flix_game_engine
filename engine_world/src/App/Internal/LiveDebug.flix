// App.Internal.LiveDebug — ライブエディタ向けの観測・巻き戻し・Doc 即時差し替え（App.RemoteDebug から切り出した部品）。

pub mod App.Internal.LiveDebug {

    /// objects ビューの JSON（HUD テキスト・スプライト・矩形を手前順で返し、全面背景とシェーダは除外）。
    pub def objectsJson(rect: Rect2.Rect2, hitList: List[Annotate.Hit], limit: Int32): String =
        let vpArea = Float64.max(1.0, rect#size#x * rect#size#y);
        let areaOf = h -> Float64.max(0.0, h#aabb#size#x * h#aabb#size#y);
        let isBg = h -> h#kind == "shader" or (h#kind == "box" and areaOf(h) >= vpArea * 0.85);
        let entries =
            hitList |> List.filter(h -> not isBg(h)) |> Sort.sortStableBy(areaOf) |> Sort.sortStableBy(h -> 0 - h#zIndex)
                |> List.take(limit) |> List.zipWithIndex |> List.map(match (idx, h) -> objectEntryJson(idx, h));
        "{\"objects\":[${String.intercalate(",", entries)}]}"

    def objectEntryJson(idx: Int32, h: Annotate.Hit): String =
        let r = v -> Float64.tryToInt32(Float64.round(v)) |> Option.getWithDefault(0);
        let esc = s -> s |> String.replace(src = "\\", dst = "\\\\") |> String.replace(src = "\"", dst = "\\\"") |> String.replace(src = "\n", dst = "\\n");
        let lbl = if (h#name == "") h#kind else h#name;
        "{\"id\":\"${esc("${h#kind}_${idx}")}\",\"kind\":\"${esc(h#kind)}\",\"label\":\"${esc(lbl)}\",\"x\":${r(h#aabb#position#x)},\"y\":${r(h#aabb#position#y)},\"w\":${r(h#aabb#size#x)},\"h\":${r(h#aabb#size#y)},\"z\":${h#zIndex}}"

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
        let modeName = if (paused) "halted" else "running";
        let evPart =
            if (List.isEmpty(events)) ""
            else " events=" + (events |> List.reverse |> List.map(match (f, name) -> "${f}:${name}") |> String.intercalate(","));
        "ok frame=${shownFrame} mode=${modeName} history=${histLen} scrub=${scrub}${evPart}\n"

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
}
