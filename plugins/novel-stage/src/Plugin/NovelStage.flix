// Plugin.NovelStage — 画風・デバイスサイズに依存しないノベル舞台の接着プラグイン。
// 既存 6 プラグイン（Conversation / Backlog / AutoSkip / Portraits / Backdrop / MessagePage）を合成し、
// 標準コマンド（bg / show / hide / move / text / window / audio / fx / shake / flash）と
// ライブエディタ接続口（attachLive: addStart("talk")・POST /dialogue・POST /vars・appendStatusLine・YarnPatch）を 1 本で提供する。
// 描画物（Render.PlacedItem）や解像度定数は一切持たず、任意の viewport に対する純粋な ViewModel のみを返す。
pub mod Plugin.NovelStage {

    use fge::{
        App, Clock, JsonCodec, Vec2, Yarn, YarnCommands, YarnLines, YarnPatch, YarnStorage
    }
    use Util.Json.Json

    /// ゲームの Doc から渡す設定（画風・解像度定数は含めない）。
    pub type alias Config = {
        cps = Float64,
        autoDelay = Float64,
        skipInterval = Float64,
        skipUnread = Bool,
        backlogLimit = Int32,
        portraits = Plugin.Portraits.Config,
        backdrop = Plugin.Backdrop.Config,
        page = Plugin.MessagePage.Config,
        speakerName = String -> String
    }

    /// 既定の設定（テストや最小起動用）。
    pub def defaultConfig(): Config = {
        cps = 42.0,
        autoDelay = 1.6,
        skipInterval = 0.08,
        skipUnread = false,
        backlogLimit = 200,
        portraits = Plugin.Portraits.defaultConfig(),
        backdrop = Plugin.Backdrop.defaultConfig(),
        page = Plugin.MessagePage.defaultConfig(),
        speakerName = id -> id
    }

    /// 舞台の全状態（純粋値・不変）。ハイブリッドゲームでは World に Option[State[Clock.Sim]] で持つ。
    pub type alias State[c: Type] = {
        conversation = Plugin.Conversation.State[c],
        backlog = Plugin.Backlog.State,
        autoSkip = Plugin.AutoSkip.State,
        portraits = Plugin.Portraits.State[c],
        backdrop = Plugin.Backdrop.State[c],
        page = Plugin.MessagePage.Page,
        bgm = Option[String],
        ambience = Option[String],
        fx = String,
        flash = Float64,
        trauma = Float64,
        pendingSfx = List[String],
        customCommands = List[(String, List[String])]
    }

    /// ゲームの View.flix が受け取る純粋な描画モデル（画風・解像度フリー）。
    pub type alias ViewModel = {
        backdrop = { view = Plugin.Backdrop.View, frame = Plugin.Backdrop.Frame },
        portraits = List[Plugin.Portraits.Placed],
        pageVisible = Bool,
        pageAlpha = Float64,
        pageMode = Plugin.MessagePage.Mode,
        lines = List[Plugin.MessagePage.Line],
        visibleChars = Int32,
        currentText = String,
        currentSpeaker = Option[String],
        options = List[Plugin.Conversation.Option1],
        layout = Plugin.MessagePage.Layout,
        flash = Float64,
        trauma = Float64,
        fx = String,
        readMode = Plugin.AutoSkip.Mode
    }

    /// ライブエディタ自動接続（attachLive）のアクセス窓口。
    pub type alias LiveAccess[w, c] = {
        programOf = w -> Yarn.Program,
        setProgram = (Yarn.Program, w) -> w,
        configOf = w -> Config,
        fitsOf = w -> List[Plugin.MessagePage.Line] -> Bool,
        nowOf = w -> Clock.Time[c],
        getStage = w -> Option[State[c]],
        setStage = (State[c], w) -> w
    }

    /// 初期状態（会話未開始・ゲーム側 BGM を維持）。
    pub def empty(cfg: Config): State[c] = {
        conversation = Plugin.Conversation.empty(),
        backlog = Plugin.Backlog.empty(cfg#backlogLimit),
        autoSkip = Plugin.AutoSkip.empty(),
        portraits = Plugin.Portraits.empty(),
        backdrop = Plugin.Backdrop.empty(),
        page = Plugin.MessagePage.empty(),
        bgm = None,
        ambience = None,
        fx = "",
        flash = 0.0,
        trauma = 0.0,
        pendingSfx = Nil,
        customCommands = Nil
    }

    /// 会話が終了して閉じているか。
    pub def isClosed(st: State[c]): Bool = st#conversation#closed

    /// 現在のフレームに積まれた効果音を取り出して消費する（固定刻み 0 サブステップ時の二重再生を防ぐ）。
    pub def takeSfx(st: State[c]): (List[String], State[c]) =
        (List.reverse(st#pendingSfx), { pendingSfx = Nil | st })

    /// 未知コマンド（RPG のアイテム付与やバトル遷移など）を取り出して消費する。
    pub def takeCustomCommands(st: State[c]): (List[(String, List[String])], State[c]) =
        (List.reverse(st#customCommands), { customCommands = Nil | st })

    /// 標準コマンドの語彙仕様一覧（assets/talk/vocab.json 生成用）。
    pub def vocabSpecs(docPaths: { cast = String, backdrop = String, text = String }, extra: List[YarnCommands.Spec]): List[YarnCommands.Spec] =
        let base =
            Plugin.Backdrop.bgSpec(docPaths#backdrop, Nil)
            :: Plugin.Portraits.showSpec(docPaths#cast, Nil)
            :: Plugin.Portraits.hideSpec(docPaths#cast, Nil)
            :: Plugin.Portraits.moveSpec(docPaths#cast, Nil)
            :: YarnCommands.spec("text", "文字の大きさと位置", Plugin.MessagePage.textParams(docPaths#text))
            :: Plugin.MessagePage.windowSpec(Nil)
            :: Nil;
        List.append(base, extra)

    /// 6 プラグインを束ねる内部 Hooks。
    def hooksOf(now: Clock.Time[c], cfg: Config, fits: List[Plugin.MessagePage.Line] -> Bool): Plugin.Conversation.Hooks[State[c]] = {
        command = (replay, cmd, st) -> applyCommand(now, cfg, replay, cmd, st),
        line = (replay, line, st) -> {
            let st1 = Plugin.Backlog.recordLine(replay, line, st);
            let speakerId = line#speaker;
            let speakerLabel = if (String.isEmpty(speakerId)) "" else cfg#speakerName(speakerId);
            let pageLine = Plugin.MessagePage.lineOf(cfg#page, speakerLabel, line, st1#page)
                |> Plugin.MessagePage.withRead(Plugin.Backlog.lastWasRead(st1));
            let nextPage = Plugin.MessagePage.show(fits, pageLine, st1#page);
            let speakerOpt = if (String.isEmpty(speakerId)) None else Some(speakerId);
            let nextPortraits = Plugin.Portraits.withSpeaker(now, cfg#portraits, speakerOpt, st1#portraits);
            { page = nextPage, portraits = nextPortraits | st1 }
        },
        chose = (replay, line, st) -> Plugin.Backlog.recordChoice(replay, line, st),
        snapshot = st -> snapshotToJson(st),
        reset = (json, st) -> resetFromJson(json, st)
    }

    /// 指定ノードから会話を開始する。
    pub def open(program: Yarn.Program, node: String, now: Clock.Time[c], cfg: Config,
                 fits: List[Plugin.MessagePage.Line] -> Bool, st: State[c]): State[c] =
        Plugin.Conversation.open(program, node, now, hooksOf(now, cfg, fits), st)

    /// 指定した変数・ノード・行から開始する（ライブエディタの「ここから再生」用）。
    pub def openAt(storage: YarnStorage.Storage, program: Yarn.Program, node: String, line: Int32,
                   now: Clock.Time[c], cfg: Config, fits: List[Plugin.MessagePage.Line] -> Bool, st: State[c]): State[c] =
        let hooks = hooksOf(now, cfg, fits);
        let opened =
            if (line <= 0) Plugin.Conversation.openWith(storage, program, node, now, hooks, st)
            else match Yarn.nodeOf(node, program) |> Option.flatMap(n -> YarnLines.sayLineBefore(YarnLines.rowsOf(n), line)) {
                case Some(prev) if prev < line =>
                    let atPrev = Plugin.Conversation.openAtWith(storage, program, node, prev, now, hooks, st);
                    let revealed = Plugin.Conversation.revealAll(atPrev);
                    Plugin.Conversation.advance(program, now, hooks, revealed)
                case _ =>
                    Plugin.Conversation.openAtWith(storage, program, node, line, now, hooks, st)
            };
        { backdrop = Plugin.Backdrop.settle(opened#backdrop),
          portraits = Plugin.Portraits.settle(opened#portraits) | opened }

    /// 毎フレーム更新（字送り・オート/スキップ・ウィンドウフェード・演出減衰）。
    pub def tick(program: Yarn.Program, dt: Float64, now: Clock.Time[c], cfg: Config,
                 fits: List[Plugin.MessagePage.Line] -> Bool, st: State[c]): State[c] =
        let hooks = hooksOf(now, cfg, fits);
        let st1 = Plugin.Conversation.tick(program, cfg#cps, dt, now, hooks, st);
        let autoCfg = { autoDelay = cfg#autoDelay, skipInterval = cfg#skipInterval, skipUnread = cfg#skipUnread };
        let st2 = Plugin.AutoSkip.tick(program, autoCfg, dt, now, Plugin.Backlog.lastWasRead(st1), hooks, st1);
        let nextPage = Plugin.MessagePage.stepFade(dt, st2#page);
        let nextFlash = Float64.max(0.0, st2#flash - dt * 2.5);
        let nextTrauma = Float64.max(0.0, st2#trauma - dt * 2.0);
        { page = nextPage, flash = nextFlash, trauma = nextTrauma | st2 }

    /// 決定送り（字送り中なら全文表示、待ちなら次へ、選択肢なら確定）。
    pub def advance(program: Yarn.Program, now: Clock.Time[c], cfg: Config,
                    fits: List[Plugin.MessagePage.Line] -> Bool, st: State[c]): State[c] =
        let st0 = Plugin.AutoSkip.stop(st);
        let view = Plugin.Conversation.view(st0);
        if (not List.isEmpty(view#options))
            Plugin.Conversation.confirm(program, now, hooksOf(now, cfg, fits), st0)
        else
            Plugin.Conversation.advance(program, now, hooksOf(now, cfg, fits), st0)

    /// 選択肢カーソルを移動する。
    pub def moveCursor(delta: Int32, st: State[c]): State[c] =
        Plugin.Conversation.moveCursor(delta, st)

    /// 選択肢を番号で確定する。
    pub def pickOption(index: Int32, program: Yarn.Program, now: Clock.Time[c], cfg: Config,
                       fits: List[Plugin.MessagePage.Line] -> Bool, st: State[c]): State[c] =
        Plugin.Conversation.pick(program, index, now, hooksOf(now, cfg, fits), Plugin.AutoSkip.stop(st))

    /// 任意の viewport と本文高さから、画風・画面比非依存の ViewModel を組む。
    pub def viewModel(viewport: Vec2.Vec2, textHeight: Float64, now: Clock.Time[c], cfg: Config, st: State[c]): ViewModel =
        let conv = Plugin.Conversation.view(st);
        let bgView = Plugin.Backdrop.view(now, cfg#backdrop, st#backdrop);
        let bgFrame = Plugin.Backdrop.frameOf(bgView);
        let screen = { w = viewport#x, h = viewport#y };
        let layout = Plugin.MessagePage.layout(screen, st#page#mode, List.length(conv#options), textHeight);
        let curSpeaker = st#page#current |> Option.map(l -> l#speaker) |> Option.filter(s -> not String.isEmpty(s));
        let curText = st#page#current |> Option.map(l -> String.takeLeft(conv#visible, l#text)) |> Option.getWithDefault("");
        {
            backdrop = { view = bgView, frame = bgFrame },
            portraits = Plugin.Portraits.view(now, cfg#portraits, st#portraits),
            pageVisible = Plugin.MessagePage.isVisible(st#page),
            pageAlpha = Plugin.MessagePage.fadeAlpha(st#page),
            pageMode = st#page#mode,
            lines = st#page#lines,
            visibleChars = conv#visible,
            currentText = curText,
            currentSpeaker = curSpeaker,
            options = conv#options,
            layout = layout,
            flash = st#flash,
            trauma = st#trauma,
            fx = st#fx,
            readMode = Plugin.AutoSkip.modeOf(st)
        }

    /// 舞台の現在行と変数をライブエディタ標準の 1 行（`line=<file>:<N> vars=$a:1`）に整形する。
    pub def liveStatusLine(st: Option[State[c]]): String =
        let linePart = match st |> Option.flatMap(s -> s#page#current) |> Option.flatMap(l -> l#source) {
            case Some(src) => "line=${src#file}:${src#line}"
            case None      => ""
        };
        let varsPart = st |> Option.map(Plugin.Conversation.storageOf) |> YarnStorage.statusWordOf;
        if (String.isEmpty(linePart)) varsPart
        else if (String.isEmpty(varsPart)) linePart
        else "${linePart} ${varsPart}"

    /// Game.app へ 1 行パイプするだけでノベル用ライブエディタの全口を自動配線する（既存 Starts / statusLine は壊さない）。
    pub def attachLive(access: LiveAccess[w, c], app: App.App[w, ef]): App.App[w, ef] =
        let talkStart: App.Start[w] = {
            name = "talk",
            doc = "ノベル台本の指定ノード・指定行から再生（ライブエディタ連携）",
            args = Map.empty(),
            build = (w, args) -> applyTalkArgs(access, args, w)
        };
        let varsAccess: YarnStorage.VarsAccess[w] = {
            programOf = access#programOf,
            storageOf = w -> access#getStage(w) |> Option.map(Plugin.Conversation.storageOf),
            withStorage = (storage, w) -> match access#getStage(w) {
                case None     => w
                case Some(st) => access#setStage(Plugin.Conversation.withStorage(storage, st), w)
            }
        };
        app
            |> App.addStart(talkStart)
            |> App.appendStatusLine(w -> liveStatusLine(access#getStage(w)))
            |> App.onRequest("/dialogue", (args, w) -> applyDialogueRequest(access, args, w))
            |> App.onRequest("/vars", YarnStorage.varsHandler(varsAccess))

    /// セーブ・ロード用の単一 JSON 変換。
    pub def toJson(st: State[c]): Json =
        JsonCodec.encodeObject(
            ("portraits", Plugin.Portraits.markToJson(st#portraits))
            :: ("backdrop", Plugin.Backdrop.markToJson(st#backdrop))
            :: ("page", Plugin.MessagePage.toJson(st#page))
            :: ("bgm", optStrToJson(st#bgm))
            :: ("ambience", optStrToJson(st#ambience))
            :: ("fx", Json.JString(st#fx))
            :: Nil
        )

    /// toJson で保存した舞台の視覚状態・BGM を復元する。
    pub def fromJson(fallback: State[c], json: Json): State[c] =
        resetFromJson(json, fallback)

    // ── 内部実装 ──

    def optStrToJson(v: Option[String]): Json = match v {
        case None    => Json.JNull
        case Some(s) => Json.JString(s)
    }

    def optStrFromJson(fallback: Option[String], key: String, m: Map[String, Json]): Option[String] =
        match Map.get(key, m) {
            case Some(Json.JNull)      => None
            case Some(Json.JString(s)) => Some(s)
            case _                     => fallback
        }

    def snapshotToJson(st: State[c]): Json = toJson(st)

    def resetFromJson(json: Json, st: State[c]): State[c] =
        match json {
            case Json.JObject(m) =>
                let portraits = Map.get("portraits", m) |> Option.map(j -> Plugin.Portraits.markOr(st#portraits, j)) |> Option.getWithDefault(st#portraits);
                let backdrop = Map.get("backdrop", m) |> Option.map(j -> Plugin.Backdrop.markOr(st#backdrop, j)) |> Option.getWithDefault(st#backdrop);
                let page = Map.get("page", m) |> Option.flatMap(j -> Result.toOption(Plugin.MessagePage.fromJson(j))) |> Option.getWithDefault(st#page);
                let bgm = optStrFromJson(st#bgm, "bgm", m);
                let ambience = optStrFromJson(st#ambience, "ambience", m);
                let fx = match Map.get("fx", m) {
                    case Some(Json.JString(s)) => s
                    case _                     => st#fx
                };
                { portraits = portraits, backdrop = backdrop, page = page, bgm = bgm, ambience = ambience, fx = fx | st }
            case _ => st
        }

    def applyDialogueRequest(access: LiveAccess[w, c], args: Map[String, String], w: w): Result[String, w] =
        let wWithProg = match Map.get("json", args) {
            case None => Ok(w)
            case Some(rawJson) =>
                match Yarn.fromJson(rawJson) {
                    case Some(prog) => Ok(access#setProgram(prog, w))
                    case None       => Err("dialogue.json の読み込みに失敗")
                }
        };
        Result.flatMap(w1 -> applyTalkArgs(access, args, w1), wWithProg)

    def applyTalkArgs(access: LiveAccess[w, c], args: Map[String, String], w: w): Result[String, w] =
        let prog0 = access#programOf(w);
        let node = Map.getWithDefault("talk", Map.getWithDefault("node", "Start", args), args);
        let line = Map.get("line", args) |> Option.flatMap(Int32.fromString) |> Option.getWithDefault(0);
        let startFile = Yarn.nodeOf(node, prog0) |> Option.map(n -> n#source#file) |> Option.getWithDefault("");
        let patch = YarnPatch.fromArgs(startFile, prog0, args);
        let prog = if (YarnPatch.isEdited(patch)) YarnPatch.applyTo(patch, prog0) else prog0;
        let cfg = access#configOf(w);
        let baseStage = access#getStage(w) |> Option.getWithDefault(empty(cfg));
        let baseStorage = Plugin.Conversation.storageOf(baseStage);
        match YarnStorage.withArgs(args, prog, baseStorage) {
            case Err(why) => Err(why)
            case Ok(storage) =>
                let nextStage = openAt(storage, prog, node, line, access#nowOf(w), cfg, access#fitsOf(w), empty(cfg));
                Ok(access#setStage(nextStage, access#setProgram(prog, w)))
        }

    def applyCommand(now: Clock.Time[c], cfg: Config, replay: Plugin.Conversation.Replay,
                     cmd: Yarn.Command, st: State[c]): (State[c], Plugin.Conversation.Wants) =
        let isSilent = replay == Plugin.Conversation.Replay.Silent;
        match cmd#name {
            case "bg" =>
                match YarnCommands.parse(Plugin.Backdrop.bgSpec("", Nil), cmd) |> Result.flatMap(a -> Plugin.Backdrop.cueOfArgs(cfg#backdrop, a)) {
                    case Ok(cue) =>
                        let bg1 = Plugin.Backdrop.apply(now, cue, st#backdrop);
                        let bg2 = if (isSilent) Plugin.Backdrop.settle(bg1) else bg1;
                        ({ backdrop = bg2 | st }, Plugin.Conversation.Wants.Nothing)
                    case Err(_) => (st, Plugin.Conversation.Wants.Nothing)
                }
            case "show" =>
                match YarnCommands.parse(Plugin.Portraits.showSpec("", Nil), cmd) |> Result.flatMap(a -> Plugin.Portraits.showCueOfArgs(cfg#portraits, a)) {
                    case Ok(cue) =>
                        let p1 = Plugin.Portraits.apply(now, cue, st#portraits);
                        let p2 = if (isSilent) Plugin.Portraits.settle(p1) else p1;
                        ({ portraits = p2 | st }, Plugin.Conversation.Wants.Nothing)
                    case Err(_) => (st, Plugin.Conversation.Wants.Nothing)
                }
            case "hide" =>
                match YarnCommands.parse(Plugin.Portraits.hideSpec("", Nil), cmd) |> Result.flatMap(a -> Plugin.Portraits.hideCuesOfArgs(cfg#portraits, a, 0.0)) {
                    case Ok(cues) =>
                        let p1 = cues |> List.foldLeft((acc, cue) -> Plugin.Portraits.apply(now, cue, acc), st#portraits);
                        let p2 = if (isSilent) Plugin.Portraits.settle(p1) else p1;
                        ({ portraits = p2 | st }, Plugin.Conversation.Wants.Nothing)
                    case Err(_) => (st, Plugin.Conversation.Wants.Nothing)
                }
            case "move" =>
                match YarnCommands.parse(Plugin.Portraits.moveSpec("", Nil), cmd) |> Result.flatMap(a -> Plugin.Portraits.moveCueOfArgs(cfg#portraits, a)) {
                    case Ok(cue) =>
                        let p1 = Plugin.Portraits.apply(now, cue, st#portraits);
                        let p2 = if (isSilent) Plugin.Portraits.settle(p1) else p1;
                        ({ portraits = p2 | st }, Plugin.Conversation.Wants.Nothing)
                    case Err(_) => (st, Plugin.Conversation.Wants.Nothing)
                }
            case "text" =>
                let spec = YarnCommands.spec("text", "", Plugin.MessagePage.textParams(""));
                match YarnCommands.parse(spec, cmd) |> Result.flatMap(a -> Plugin.MessagePage.styleOfArgs(cfg#page, a, st#page)) {
                    case Ok(style) => ({ page = Plugin.MessagePage.withStyle(style, st#page) | st }, Plugin.Conversation.Wants.Nothing)
                    case Err(_)    => (st, Plugin.Conversation.Wants.Nothing)
                }
            case "window" =>
                match YarnCommands.parse(Plugin.MessagePage.windowSpec(Nil), cmd) {
                    case Ok(args) =>
                        let nextPage = Plugin.MessagePage.applyWindowArgs(0.2, Plugin.MessagePage.Mode.Adv, args, st#page);
                        ({ page = nextPage | st }, Plugin.Conversation.Wants.Nothing)
                    case Err(_) => (st, Plugin.Conversation.Wants.Nothing)
                }
            case "audio" =>
                (applyAudioArgs(isSilent, cmd#args, st), Plugin.Conversation.Wants.Nothing)
            case "fx" =>
                let name = List.head(cmd#args) |> Option.getWithDefault("");
                ({ fx = if (name == "off" or name == "none") "" else name | st }, Plugin.Conversation.Wants.Nothing)
            case "flash" =>
                if (isSilent) (st, Plugin.Conversation.Wants.Nothing)
                else ({ flash = 1.0 | st }, Plugin.Conversation.Wants.Nothing)
            case "shake" =>
                if (isSilent) (st, Plugin.Conversation.Wants.Nothing)
                else ({ trauma = 1.0 | st }, Plugin.Conversation.Wants.Nothing)
            case other =>
                ({ customCommands = (other, cmd#args) :: st#customCommands | st }, Plugin.Conversation.Wants.Nothing)
        }

    def applyAudioArgs(isSilent: Bool, args: List[String], st: State[c]): State[c] =
        match args {
            case "se" :: name :: _ =>
                if (isSilent) st else { pendingSfx = name :: st#pendingSfx | st }
            case "bgm" :: "stop" :: _ =>
                { bgm = Some("") | st }
            case "bgm" :: name :: _ =>
                { bgm = Some(name) | st }
            case "ambience" :: "stop" :: _ =>
                { ambience = Some("") | st }
            case "ambience" :: name :: _ =>
                { ambience = Some(name) | st }
            case _ => st
        }
}
