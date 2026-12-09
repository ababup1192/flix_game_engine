// Plugin.NovelStage — ノベルゲームの舞台状態（背景・時間帯・立ち絵/小物・NVL/Bottom/Off・環境音・エフェクト・揺れ）。
// 描く物も固有名詞も持たず、標準コマンド（bg / show / hide / window / audio / fx / shake）を論理状態へ畳み、
// Conversation.Hooks の snapshot / reset で巻き戻し・ロード復元まで一括で引き受ける。
//
// 対応コマンド:
//   <<bg <name> [grade=<g>] [time=<sec>]>>      背景と時間帯グレードの切替（Live はクロスフェード・Silent は即反映）
//   <<show <id> [<expr>] [at=<pos>]>>           立ち絵・小物の表示/更新（id ごとに表情と位置を保持）
//   <<hide <id>>>                               立ち絵・小物の非表示
//   <<window nvl | bottom | clear | off>>       表示モード切替と NVL 頁クリア
//   <<audio ambience <name|off>>>               環境音名の切替
//   <<fx <name|off>>>                           画面エフェクト名の切替（rain 等）
//   <<shake [amount]>>                          画面揺れ＋フラッシュ（Live のみ発動）
pub mod Plugin.NovelStage {

    use fge::{CameraRig, JsonCodec, RichText, Vec2, Yarn}
    use Plugin.Conversation
    use Util.Json.Json

    pub enum WindowMode with Eq, ToString {
        case Nvl
        case Bottom
        case Off
    }

    pub type alias Actor = {
        id = String,
        expr = String,
        pos = String
    }

    pub type alias NvlLine = {
        speaker = String,
        text = String,
        rubies = List[RichText.Ruby],
        wasRead = Bool,
        serial = Int32
    }

    type alias Data = {
        bg = String,
        grade = String,
        prevBg = String,
        prevGrade = String,
        bgFade = Float64,
        bgFadeDur = Float64,
        actors = List[Actor],
        windowMode = WindowMode,
        nvlLines = List[NvlLine],
        ambience = String,
        fx = String,
        trauma = Float64,
        fxClock = Float64,
        flash = Float64
    }

    // WhyNot: record をそのまま出さない — World の型展開を抑える（record-wrap）。
    enum StageData {
        case StageData(Data)
    }

    pub type alias State = StageData

    pub type alias View = {
        bg = String,
        grade = String,
        prevBg = String,
        prevGrade = String,
        bgFade = Float64,
        actors = List[Actor],
        windowMode = WindowMode,
        nvlLines = List[NvlLine],
        ambience = String,
        fx = String,
        shakeOffset = Vec2.Vec2,
        flash = Float64
    }

    def dataOf(s: State): Data = match s { case StageData.StageData(d) => d }
    def stateOf(d: Data): State = StageData.StageData(d)
    def withData(f: Data -> Data, w: { stage = State | r }): { stage = State | r } = { stage = stateOf(f(dataOf(w#stage))) | w }

    pub def shakeSpec(): CameraRig.ShakeSpec =
        { maxOffset = 14.0, freq = 22.0, decayPerSecond = 1.6 }

    pub def empty(): State = stateOf({
        bg = "",
        grade = "",
        prevBg = "",
        prevGrade = "",
        bgFade = 1.0,
        bgFadeDur = 1.0,
        actors = Nil,
        windowMode = WindowMode.Bottom,
        nvlLines = Nil,
        ambience = "",
        fx = "",
        trauma = 0.0,
        fxClock = 0.0,
        flash = 0.0
    })

    pub def view(w: { stage = State | r }): View =
        let d = dataOf(w#stage);
        {
            bg = d#bg,
            grade = d#grade,
            prevBg = d#prevBg,
            prevGrade = d#prevGrade,
            bgFade = d#bgFade,
            actors = d#actors,
            windowMode = d#windowMode,
            nvlLines = d#nvlLines,
            ambience = d#ambience,
            fx = d#fx,
            shakeOffset = CameraRig.shakeOffset(shakeSpec(), d),
            flash = d#flash
        }

    pub def actorOf(id: String, w: { stage = State | r }): Option[Actor] =
        List.find(a -> a#id == id, dataOf(w#stage)#actors)

    /// 毎フレーム 1 回呼ぶ（背景フェード・揺れ減衰・フラッシュ減衰）。ポーズ中は呼ばない。
    pub def tick(dt: Float64, w: { stage = State | r }): { stage = State | r } =
        withData(d -> {
            let d1 = CameraRig.tick(dt, shakeSpec(), d);
            let fade = if (d1#bgFade >= 1.0) 1.0
                       else Float64.min(1.0, d1#bgFade + dt / Float64.max(0.05, d1#bgFadeDur));
            let flash = Float64.max(0.0, d1#flash - dt * 2.4);
            { bgFade = fade, flash = flash | d1 }
        }, w)

    // ── Conversation.Hooks へ繋ぐ関数 ──

    pub def onCommand(replay: Conversation.Replay, cmd: Yarn.Command, w: { stage = State | r }): ({ stage = State | r }, Conversation.Wants) =
        let isSilent = replay == Conversation.Replay.Silent;
        let d = dataOf(w#stage);
        let dNext = match cmd#name {
            case "bg" =>
                let place = List.head(cmd#args) |> Option.getWithDefault(d#bg);
                let grade = kvOf("grade", cmd#args) |> Option.getWithDefault(d#grade);
                let dur = kvOf("time", cmd#args) |> Option.flatMap(Float64.fromString) |> Option.getWithDefault(1.5);
                if (isSilent or d#bg == "" or dur <= 0.0)
                    { bg = place, grade = grade, prevBg = place, prevGrade = grade, bgFade = 1.0, bgFadeDur = dur | d }
                else
                    { prevBg = d#bg, prevGrade = d#grade, bg = place, grade = grade, bgFade = 0.0, bgFadeDur = dur | d }
            case "window" =>
                match List.head(cmd#args) {
                    case Some("nvl")    => { windowMode = WindowMode.Nvl, nvlLines = Nil | d }
                    case Some("bottom") => { windowMode = WindowMode.Bottom, nvlLines = Nil | d }
                    case Some("clear")  => { nvlLines = Nil | d }
                    case Some("off")    => { windowMode = WindowMode.Off, nvlLines = Nil | d }
                    case _              => d
                }
            case "audio" =>
                match cmd#args {
                    case "ambience" :: "off" :: _ => { ambience = "" | d }
                    case "ambience" :: name :: _  => { ambience = name | d }
                    case _                        => d
                }
            case "fx" =>
                match List.head(cmd#args) {
                    case Some("off") => { fx = "" | d }
                    case Some(name)  => { fx = name | d }
                    case None        => d
                }
            case "shake" =>
                if (isSilent) d
                else {
                    let amount = List.head(cmd#args) |> Option.flatMap(Float64.fromString) |> Option.getWithDefault(0.9);
                    let sh = CameraRig.addTrauma(amount, d);
                    { flash = Float64.min(1.0, amount) | sh }
                }
            case "show" =>
                match cmd#args {
                    case id :: rest =>
                        let prev = List.find(a -> a#id == id, d#actors);
                        let expr = List.head(rest)
                            |> Option.filter(a -> not String.contains(substr = "=", a))
                            |> Option.getWithDefault(prev |> Option.map(a -> a#expr) |> Option.getWithDefault(""));
                        let pos = kvOf("at", rest)
                            |> Option.getWithDefault(prev |> Option.map(a -> a#pos) |> Option.getWithDefault("center"));
                        let actor = { id = id, expr = expr, pos = pos };
                        { actors = upsertActor(actor, d#actors) | d }
                    case Nil => d
                }
            case "hide" =>
                match List.head(cmd#args) {
                    case Some(id) => { actors = List.filter(a -> a#id != id, d#actors) | d }
                    case None     => d
                }
            case _ => d
        };
        ({ stage = stateOf(dNext) | w }, Conversation.Wants.Nothing)

    /// hooks#line から呼ぶ。NVL モードの時だけ行を頁へ積む（同一 serial は 1 回だけ）。
    pub def onLine(_replay: Conversation.Replay, line: Yarn.Line, wasRead: Bool,
                   w: { stage = State, conversation = Conversation.State[c] | r }): { stage = State, conversation = Conversation.State[c] | r } =
        let d = dataOf(w#stage);
        match d#windowMode {
            case WindowMode.Nvl =>
                let serial = Conversation.view(w)#serial;
                let dup = List.exists(n -> n#serial == serial, d#nvlLines);
                if (dup) w
                else {
                    let entry = { speaker = line#speaker, text = line#text, rubies = Yarn.rubiesOf(line), wasRead = wasRead, serial = serial };
                    withData(x -> { nvlLines = List.append(x#nvlLines, entry :: Nil) | x }, w)
                }
            case _ => w
        }

    def upsertActor(actor: Actor, actors: List[Actor]): List[Actor] =
        if (List.exists(a -> a#id == actor#id, actors))
            List.map(a -> if (a#id == actor#id) actor else a, actors)
        else
            List.append(actors, actor :: Nil)

    def kvOf(key: String, args: List[String]): Option[String] =
        let prefix = "${key}=";
        List.find(a -> String.startsWith(prefix = prefix, a), args)
            |> Option.map(a -> String.dropLeft(String.length(prefix), a))

    // ── スナップショット（Conversation.Hooks の snapshot / reset へそのまま渡せる）──

    pub def snapshot(w: { stage = State | r }): Json =
        let d = dataOf(w#stage);
        let wm = match d#windowMode {
            case WindowMode.Nvl    => "nvl"
            case WindowMode.Bottom => "bottom"
            case WindowMode.Off    => "off"
        };
        let actorsJson = List.map(a ->
            JsonCodec.encodeObject(("id", JsonCodec.encodeString(a#id))
                :: ("expr", JsonCodec.encodeString(a#expr))
                :: ("pos", JsonCodec.encodeString(a#pos)) :: Nil), d#actors);
        JsonCodec.encodeObject(
            ("bg", JsonCodec.encodeString(d#bg)) ::
            ("grade", JsonCodec.encodeString(d#grade)) ::
            ("actors", Json.JArray(List.toVector(actorsJson))) ::
            ("windowMode", JsonCodec.encodeString(wm)) ::
            ("ambience", JsonCodec.encodeString(d#ambience)) ::
            ("fx", JsonCodec.encodeString(d#fx)) ::
            Nil
        )

    pub def reset(json: Json, w: { stage = State | r }): { stage = State | r } =
        let base = dataOf(empty());
        let restored = match JsonCodec.expectObject(json) {
            case None => base
            case Some(o) =>
                let bg = JsonCodec.stringOr("bg", "", o);
                let grade = JsonCodec.stringOr("grade", "", o);
                let wm = match JsonCodec.stringOr("windowMode", "bottom", o) {
                    case "nvl" => WindowMode.Nvl
                    case "off" => WindowMode.Off
                    case _     => WindowMode.Bottom
                };
                let actors = match Map.get("actors", o) {
                    case Some(Json.JArray(vec)) =>
                        Vector.toList(vec) |> List.filterMap(decodeActor)
                    case _ => Nil
                };
                {
                    bg = bg,
                    grade = grade,
                    prevBg = bg,
                    prevGrade = grade,
                    bgFade = 1.0,
                    bgFadeDur = 1.0,
                    actors = actors,
                    windowMode = wm,
                    nvlLines = Nil,
                    ambience = JsonCodec.stringOr("ambience", "", o),
                    fx = JsonCodec.stringOr("fx", "", o),
                    trauma = 0.0,
                    fxClock = 0.0,
                    flash = 0.0
                }
        };
        { stage = stateOf(restored) | w }

    def decodeActor(j: Json): Option[Actor] =
        JsonCodec.expectObject(j) |> Option.map(o -> {
            id = JsonCodec.stringOr("id", "", o),
            expr = JsonCodec.stringOr("expr", "", o),
            pos = JsonCodec.stringOr("pos", "center", o)
        })
}
