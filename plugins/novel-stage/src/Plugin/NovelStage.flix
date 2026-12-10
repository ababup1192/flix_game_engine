// Plugin.NovelStage — 画風・デバイスサイズに依存しないノベル舞台の純粋合成プラグイン。
// 既存 6 プラグイン（Conversation / Backlog / AutoSkip / Portraits / Backdrop / MessagePage）を
// Nominal な ADT（enum Stage[c] = Closed | Active）で束ね、Row Polymorphism の拡散と
// プラグイン内の副作用キューを排除している。
// 標準コマンド（bg / show / hide / move / text / window / beat / hold）を 6 プラグインへ配線し、
// ゲーム固有コマンド（audio / fx / shake / RPG 固有等）は純粋な OnCommand コールバックへ委ねる。
// 描画物（Render.PlacedItem）や解像度定数は持たず、Active 時のみ Option[FrameView] を返す。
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

    /// 標準外コマンド（audio / fx / shake / RPG 固有など）をゲームの拡張状態 ext へ純粋適用するコールバック。
    pub type alias OnCommand[ext] =
        (Plugin.Conversation.Replay, Yarn.Command, ext) -> (ext, Plugin.Conversation.Wants)

    /// 舞台の状態（Nominal ADT・固定スロット・不変）。
    /// Closed は変数と既読履歴のみ保持し、立ち絵・背景・ページは型レベルで存在しない。
    pub enum Stage[c: Type] {
        case Closed(YarnStorage.Storage, Plugin.Backlog.State)
        case Active(
            Plugin.Conversation.State[c],
            Plugin.Backlog.State,
            Plugin.AutoSkip.State,
            Plugin.Portraits.State[c],
            Plugin.Backdrop.State[c],
            Plugin.MessagePage.Page
        )
    }

    /// メッセージ欄の描画モデル（表示中のみ Some）。
    pub type alias PageView = {
        alpha = Float64,
        mode = Plugin.MessagePage.Mode,
        lines = List[Plugin.MessagePage.Line],
        visibleChars = Int32,
        currentText = String,
        currentSpeaker = Option[String],
        options = List[Plugin.Conversation.Option1],
        layout = Plugin.MessagePage.Layout
    }

    /// Active 時の 1 フレーム描画モデル（画風・解像度フリー、Bool 欄なし）。
    pub type alias FrameView = {
        backdrop = { view = Plugin.Backdrop.View, frame = Plugin.Backdrop.Frame },
        portraits = List[Plugin.Portraits.Placed],
        page = Option[PageView],
        readMode = Plugin.AutoSkip.Mode
    }

    /// ライブエディタ自動接続（attachLive）のアクセス窓口。
    pub type alias LiveAccess[w, c] = {
        programOf = w -> Yarn.Program,
        setProgram = (Yarn.Program, w) -> w,
        configOf = w -> Config,
        fitsOf = w -> List[Plugin.MessagePage.Line] -> Bool,
        nowOf = w -> Clock.Time[c],
        getStage = w -> Stage[c],
        setStage = (Stage[c], w) -> w
    }

    /// 初期状態（会話未開始の Closed）。
    pub def empty(cfg: Config): Stage[c] =
        Stage.Closed(YarnStorage.empty(), Plugin.Backlog.empty(cfg#backlogLimit))

    /// 会話が進行中か。
    pub def isActive(st: Stage[c]): Bool = match st {
        case Stage.Active(_, _, _, _, _, _) => true
        case Stage.Closed(_, _)             => false
    }

    /// 会話が閉じているか。
    pub def isClosed(st: Stage[c]): Bool = not isActive(st)

    /// 現在の Yarn 変数ストレージを取り出す（Closed / Active どちらでも取得可能）。
    pub def storageOf(st: Stage[c]): YarnStorage.Storage = match st {
        case Stage.Closed(storage, _)          => storage
        case Stage.Active(conv, _, _, _, _, _) => Plugin.Conversation.storageOf({ conversation = conv })
    }

    /// Yarn 変数ストレージを差し替える（Closed / Active どちらでも適用可能）。
    pub def withStorage(storage: YarnStorage.Storage, st: Stage[c]): Stage[c] = match st {
        case Stage.Closed(_, backlog) =>
            Stage.Closed(storage, backlog)
        case Stage.Active(conv, backlog, autoSkip, portraits, backdrop, page) =>
            let nextConv = Plugin.Conversation.withStorage(storage, { conversation = conv })#conversation;
            Stage.Active(nextConv, backlog, autoSkip, portraits, backdrop, page)
    }

    /// 履歴の一覧（古い順）を取り出す。
    pub def backlogView(st: Stage[c]): List[Plugin.Backlog.Item] =
        let bl = match st {
            case Stage.Closed(_, b)          => b
            case Stage.Active(_, b, _, _, _, _) => b
        };
        Plugin.Backlog.view({ backlog = bl })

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

    // ── 内部実行ボックス（既存 6 プラグインとの橋渡し専用・外部へ漏らさない） ──

    type alias RunBox[c: Type, ext: Type] = {
        conversation = Plugin.Conversation.State[c],
        backlog = Plugin.Backlog.State,
        autoSkip = Plugin.AutoSkip.State,
        portraits = Plugin.Portraits.State[c],
        backdrop = Plugin.Backdrop.State[c],
        page = Plugin.MessagePage.Page,
        ext = ext
    }

    def ignoreCommand(_replay: Plugin.Conversation.Replay, _cmd: Yarn.Command, ext: Unit): (Unit, Plugin.Conversation.Wants) =
        (ext, Plugin.Conversation.Wants.Nothing)

    def toBox(st: Stage[c], ext: ext): RunBox[c, ext] = match st {
        case Stage.Closed(storage, backlog) =>
            let baseConv = Plugin.Conversation.withStorage(storage, { conversation = Plugin.Conversation.empty() })#conversation;
            {
                conversation = baseConv,
                backlog = backlog,
                autoSkip = Plugin.AutoSkip.empty(),
                portraits = Plugin.Portraits.empty(),
                backdrop = Plugin.Backdrop.empty(),
                page = Plugin.MessagePage.empty(),
                ext = ext
            }
        case Stage.Active(conv, backlog, autoSkip, portraits, backdrop, page) =>
            {
                conversation = conv,
                backlog = backlog,
                autoSkip = autoSkip,
                portraits = portraits,
                backdrop = backdrop,
                page = page,
                ext = ext
            }
    }

    def fromBox(box: RunBox[c, ext]): (Stage[c], ext) =
        let st =
            if (box#conversation#closed)
                Stage.Closed(Plugin.Conversation.storageOf(box), box#backlog)
            else
                Stage.Active(box#conversation, box#backlog, box#autoSkip, box#portraits, box#backdrop, box#page);
        (st, box#ext)

    def hooksOf(now: Clock.Time[c], cfg: Config, fits: List[Plugin.MessagePage.Line] -> Bool,
                onCmd: OnCommand[ext]): Plugin.Conversation.Hooks[RunBox[c, ext]] = {
        command = (replay, cmd, box) -> applyCommand(now, cfg, replay, cmd, onCmd, box),
        line = (replay, line, box) -> {
            let b1 = Plugin.Backlog.recordLine(replay, line, box);
            let speakerLabel = if (String.isEmpty(line#speaker)) "" else cfg#speakerName(line#speaker);
            let msgLine = Plugin.MessagePage.lineOf(cfg#page, speakerLabel, line, b1#page)
                |> Plugin.MessagePage.withRead(Plugin.Backlog.lastWasRead(b1));
            let nextPage = Plugin.MessagePage.show(fits, msgLine, b1#page);
            let speakerOpt = if (String.isEmpty(line#speaker)) None else Some(line#speaker);
            let nextPortraits = Plugin.Portraits.withSpeaker(now, cfg#portraits, speakerOpt, b1#portraits);
            { page = nextPage, portraits = nextPortraits | b1 }
        },
        chose = (line, box) -> Plugin.Backlog.recordChoice(line, box),
        snapshot = box -> stageSnapshot(box#portraits, box#backdrop, box#page),
        reset = (json, box) -> applyStageSnapshot(json, box)
    }

    // ── 進行・操作 API（純粋） ──

    /// 指定ノードの先頭から会話を開始する（拡張状態つき）。
    pub def openWith(program: Yarn.Program, node: String, now: Clock.Time[c], cfg: Config,
                     fits: List[Plugin.MessagePage.Line] -> Bool, onCmd: OnCommand[ext],
                     st: Stage[c], ext: ext): (Stage[c], ext) =
        let b0 = toBox(st, ext);
        let b1 = Plugin.Conversation.open(program, node, now, hooksOf(now, cfg, fits, onCmd), b0);
        fromBox(b1)

    /// 指定ノードの先頭から会話を開始する（標準コマンドのみ）。
    pub def open(program: Yarn.Program, node: String, now: Clock.Time[c], cfg: Config,
                 fits: List[Plugin.MessagePage.Line] -> Bool, st: Stage[c]): Stage[c] =
        fst(openWith(program, node, now, cfg, fits, ignoreCommand, st, ()))

    /// 指定ノード・指定行まで Silent リプレイで直行する（拡張状態つき）。
    pub def openAtWith(storage: YarnStorage.Storage, program: Yarn.Program, node: String, line: Int32,
                       now: Clock.Time[c], cfg: Config, fits: List[Plugin.MessagePage.Line] -> Bool,
                       onCmd: OnCommand[ext], st: Stage[c], ext: ext): (Stage[c], ext) =
        let b0 = toBox(Stage.Closed(storage, match st {
            case Stage.Closed(_, bl)          => bl
            case Stage.Active(_, bl, _, _, _, _) => bl
        }), ext);
        let hooks = hooksOf(now, cfg, fits, onCmd);
        let b1 = if (line <= 0)
            Plugin.Conversation.openWith(storage, program, node, now, hooks, b0)
        else match Yarn.nodeOf(node, program) |> Option.flatMap(n -> YarnLines.sayLineBefore(YarnLines.rowsOf(n), line)) {
            case Some(targetLine) => Plugin.Conversation.openAtWith(storage, program, node, targetLine, now, hooks, b0)
            case None             => Plugin.Conversation.openWith(storage, program, node, now, hooks, b0)
        };
        fromBox(b1)

    /// 指定ノード・指定行まで Silent リプレイで直行する（標準コマンドのみ）。
    pub def openAt(storage: YarnStorage.Storage, program: Yarn.Program, node: String, line: Int32,
                   now: Clock.Time[c], cfg: Config, fits: List[Plugin.MessagePage.Line] -> Bool,
                   st: Stage[c]): Stage[c] =
        fst(openAtWith(storage, program, node, line, now, cfg, fits, ignoreCommand, st, ()))

    /// 毎フレーム更新（拡張状態つき）。Closed 時は何もせず即返す。
    pub def tickWith(program: Yarn.Program, dt: Float64, now: Clock.Time[c], cfg: Config,
                     fits: List[Plugin.MessagePage.Line] -> Bool, onCmd: OnCommand[ext],
                     st: Stage[c], ext: ext): (Stage[c], ext) = match st {
        case Stage.Closed(_, _) => (st, ext)
        case Stage.Active(_, _, _, _, _, _) =>
            let hooks = hooksOf(now, cfg, fits, onCmd);
            let autoCfg: Plugin.AutoSkip.Config = {
                autoDelay = cfg#autoDelay,
                skipInterval = cfg#skipInterval,
                skipUnread = cfg#skipUnread
            };
            let b1 = Plugin.Conversation.tick(program, cfg#cps, dt, now, hooks, toBox(st, ext));
            let b2 = Plugin.AutoSkip.tick(program, autoCfg, dt, now, Plugin.Backlog.lastWasRead(b1), hooks, b1);
            let nextPage = Plugin.MessagePage.stepFade(dt, b2#page);
            fromBox({ page = nextPage | b2 })
    }

    /// 毎フレーム更新（標準コマンドのみ）。
    pub def tick(program: Yarn.Program, dt: Float64, now: Clock.Time[c], cfg: Config,
                 fits: List[Plugin.MessagePage.Line] -> Bool, st: Stage[c]): Stage[c] =
        fst(tickWith(program, dt, now, cfg, fits, ignoreCommand, st, ()))

    /// 決定送り（拡張状態つき）。Closed 時は何もせず即返す。
    pub def advanceWith(program: Yarn.Program, now: Clock.Time[c], cfg: Config,
                        fits: List[Plugin.MessagePage.Line] -> Bool, onCmd: OnCommand[ext],
                        st: Stage[c], ext: ext): (Stage[c], ext) = match st {
        case Stage.Closed(_, _) => (st, ext)
        case Stage.Active(_, _, _, _, _, _) =>
            let b0 = Plugin.AutoSkip.stop(toBox(st, ext));
            let hooks = hooksOf(now, cfg, fits, onCmd);
            let view = Plugin.Conversation.view(b0);
            let b1 = if (not List.isEmpty(view#options))
                Plugin.Conversation.confirm(program, now, hooks, b0)
            else
                Plugin.Conversation.advance(program, now, hooks, b0);
            fromBox(b1)
    }

    /// 決定送り（標準コマンドのみ）。
    pub def advance(program: Yarn.Program, now: Clock.Time[c], cfg: Config,
                    fits: List[Plugin.MessagePage.Line] -> Bool, st: Stage[c]): Stage[c] =
        fst(advanceWith(program, now, cfg, fits, ignoreCommand, st, ()))

    /// 選択肢カーソル移動。Closed 時は無変化。
    pub def moveCursor(delta: Int32, st: Stage[c]): Stage[c] = match st {
        case Stage.Closed(_, _) => st
        case Stage.Active(conv, bl, auto, port, bg, page) =>
            let moved = Plugin.Conversation.moveCursor(delta, { conversation = conv });
            Stage.Active(moved#conversation, bl, auto, port, bg, page)
    }

    /// 選択肢を番号で確定（拡張状態つき）。Closed 時は無変化。
    pub def pickOptionWith(index: Int32, program: Yarn.Program, now: Clock.Time[c], cfg: Config,
                           fits: List[Plugin.MessagePage.Line] -> Bool, onCmd: OnCommand[ext],
                           st: Stage[c], ext: ext): (Stage[c], ext) = match st {
        case Stage.Closed(_, _) => (st, ext)
        case Stage.Active(_, _, _, _, _, _) =>
            let b0 = Plugin.AutoSkip.stop(toBox(st, ext));
            let b1 = Plugin.Conversation.pick(program, index, now, hooksOf(now, cfg, fits, onCmd), b0);
            fromBox(b1)
    }

    /// 選択肢を番号で確定（標準コマンドのみ）。
    pub def pickOption(index: Int32, program: Yarn.Program, now: Clock.Time[c], cfg: Config,
                       fits: List[Plugin.MessagePage.Line] -> Bool, st: Stage[c]): Stage[c] =
        fst(pickOptionWith(index, program, now, cfg, fits, ignoreCommand, st, ()))

    /// 1 つ前の台詞へ巻き戻す。
    pub def rollback(program: Yarn.Program, now: Clock.Time[c], cfg: Config,
                     fits: List[Plugin.MessagePage.Line] -> Bool, st: Stage[c]): Stage[c] = match st {
        case Stage.Closed(_, _) => st
        case Stage.Active(_, _, _, _, _, _) =>
            let b1 = Plugin.Backlog.rollback(program, now, hooksOf(now, cfg, fits, ignoreCommand), toBox(st, ()));
            fst(fromBox(b1))
    }

    /// オート送りを切り替える。
    pub def toggleAuto(st: Stage[c]): Stage[c] = match st {
        case Stage.Closed(_, _) => st
        case Stage.Active(conv, bl, auto, port, bg, page) =>
            let next = Plugin.AutoSkip.toggleAuto({ autoSkip = auto });
            Stage.Active(conv, bl, next#autoSkip, port, bg, page)
    }

    /// 既読スキップを切り替える。
    pub def toggleSkip(st: Stage[c]): Stage[c] = match st {
        case Stage.Closed(_, _) => st
        case Stage.Active(conv, bl, auto, port, bg, page) =>
            let next = Plugin.AutoSkip.toggleSkip({ autoSkip = auto });
            Stage.Active(conv, bl, next#autoSkip, port, bg, page)
    }

    /// オート・スキップを停止する。
    pub def stopAutoSkip(st: Stage[c]): Stage[c] = match st {
        case Stage.Closed(_, _) => st
        case Stage.Active(conv, bl, auto, port, bg, page) =>
            let next = Plugin.AutoSkip.stop({ autoSkip = auto });
            Stage.Active(conv, bl, next#autoSkip, port, bg, page)
    }

    // ── 描画モデル（画風・解像度フリー） ──

    /// 任意の viewport と本文高さから、Active 時のみ FrameView を組む（Closed 時は None）。
    pub def viewModel(viewport: Vec2.Vec2, textHeight: Float64, now: Clock.Time[c], cfg: Config, st: Stage[c]): Option[FrameView] = match st {
        case Stage.Closed(_, _) => None
        case Stage.Active(conv, _, autoSkip, portraits, backdrop, page) =>
            let convView = Plugin.Conversation.view({ conversation = conv });
            let bgView = Plugin.Backdrop.view(now, cfg#backdrop, backdrop);
            let bgFrame = Plugin.Backdrop.frameOf(bgView);
            let pageView =
                if (not Plugin.MessagePage.isVisible(page)) None
                else {
                    let screen = { w = viewport#x, h = viewport#y };
                    let layout = Plugin.MessagePage.layout(screen, page#mode, List.length(convView#options), textHeight);
                    let curSpeaker = page#current |> Option.map(l -> l#speaker) |> Option.filter(s -> not String.isEmpty(s));
                    let curText = page#current |> Option.map(l -> String.takeLeft(convView#visible, l#text)) |> Option.getWithDefault("");
                    Some({
                        alpha = Plugin.MessagePage.fadeAlpha(page),
                        mode = page#mode,
                        lines = page#lines,
                        visibleChars = convView#visible,
                        currentText = curText,
                        currentSpeaker = curSpeaker,
                        options = convView#options,
                        layout = layout
                    })
                };
            Some({
                backdrop = { view = bgView, frame = bgFrame },
                portraits = Plugin.Portraits.view(now, cfg#portraits, portraits),
                page = pageView,
                readMode = Plugin.AutoSkip.modeOf({ autoSkip = autoSkip })
            })
    }

    // ── ライブエディタ自動接続 ──

    /// 舞台の現在行と変数をライブエディタ標準の 1 行（`line=<file>:<N> vars=$a:1`）に整形する。
    pub def liveStatusLine(st: Stage[c]): String =
        let linePart = match st {
            case Stage.Closed(_, _) => ""
            case Stage.Active(_, _, _, _, _, page) =>
                match page#current |> Option.flatMap(l -> l#source) {
                    case Some(src) => "line=${src#file}:${src#line}"
                    case None      => ""
                }
        };
        let varsPart = YarnStorage.statusWordOf(Some(storageOf(st)));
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
            storageOf = w -> Some(storageOf(access#getStage(w))),
            withStorage = (storage, w) -> access#setStage(withStorage(storage, access#getStage(w)), w)
        };
        app
            |> App.addStart(talkStart)
            |> App.appendStatusLine(w -> liveStatusLine(access#getStage(w)))
            |> App.onRequest("/dialogue", (args, w) -> applyDialogueRequest(access, args, w))
            |> App.onRequest("/vars", YarnStorage.varsHandler(varsAccess))

    // ── セーブ・ロード（JSON） ──

    /// 舞台を JSON へ変換する（Closed / Active 両対応）。
    pub def toJson(st: Stage[c]): Json = match st {
        case Stage.Closed(_, backlog) =>
            JsonCodec.encodeObject(
                ("kind", Json.JString("closed"))
                :: ("read", Json.JArray(Plugin.Backlog.readKeys({ backlog = backlog }) |> List.map(Json.JString) |> List.toVector))
                :: Nil
            )
        case Stage.Active(conv, backlog, _, portraits, backdrop, page) =>
            let markJson = match Plugin.Conversation.markOf({ conversation = conv }) {
                case Some(m) => Plugin.Conversation.markToJson(m)
                case None    => Json.JNull
            };
            JsonCodec.encodeObject(
                ("kind", Json.JString("active"))
                :: ("mark", markJson)
                :: ("read", Json.JArray(Plugin.Backlog.readKeys({ backlog = backlog }) |> List.map(Json.JString) |> List.toVector))
                :: ("stage", stageSnapshot(portraits, backdrop, page))
                :: Nil
            )
    }

    /// JSON から舞台を復元する。
    pub def fromJson(program: Yarn.Program, now: Clock.Time[c], cfg: Config,
                     fits: List[Plugin.MessagePage.Line] -> Bool, json: Json): Option[Stage[c]] =
        match json {
            case Json.JObject(m) =>
                let readList = match Map.get("read", m) {
                    case Some(Json.JArray(xs)) => xs |> Vector.toList |> List.filterMap(j -> match j {
                        case Json.JString(s) => Some(s)
                        case _               => None
                    })
                    case _ => Nil
                };
                let baseBacklog = Plugin.Backlog.withRead(readList, { backlog = Plugin.Backlog.empty(cfg#backlogLimit) })#backlog;
                let kind = match Map.get("kind", m) {
                    case Some(Json.JString(s)) => s
                    case _                     => "active"
                };
                if (kind == "closed")
                    Some(Stage.Closed(YarnStorage.empty(), baseBacklog))
                else {
                    let b0 = toBox(Stage.Closed(YarnStorage.empty(), baseBacklog), ());
                    let b1 = match Map.get("stage", m) {
                        case Some(sj) => applyStageSnapshot(sj, b0)
                        case None     => b0
                    };
                    let b2 = match Map.get("mark", m) |> Option.flatMap(Plugin.Conversation.markFromJson) {
                        case Some(mark) => Plugin.Conversation.restoreTo(program, now, hooksOf(now, cfg, fits, ignoreCommand), mark, b1)
                        case None       => b1
                    };
                    Some(fst(fromBox(b2)))
                }
            case _ => None
        }

    // ── 内部ヘルパー ──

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
        let curStage = access#getStage(w);
        let baseStorage = storageOf(curStage);
        match YarnStorage.withArgs(args, prog, baseStorage) {
            case Err(why) => Err(why)
            case Ok(storage) =>
                let nextStage = openAt(storage, prog, node, line, access#nowOf(w), cfg, access#fitsOf(w), curStage);
                Ok(access#setStage(nextStage, access#setProgram(prog, w)))
        }

    def applyCommand(now: Clock.Time[c], cfg: Config, replay: Plugin.Conversation.Replay,
                     cmd: Yarn.Command, onCmd: OnCommand[ext], box: RunBox[c, ext]): (RunBox[c, ext], Plugin.Conversation.Wants) =
        let isSilent = replay == Plugin.Conversation.Replay.Silent;
        match cmd#name {
            case "bg" =>
                match YarnCommands.parse(Plugin.Backdrop.bgSpec("", Nil), cmd) |> Result.flatMap(a -> Plugin.Backdrop.cueOfArgs(cfg#backdrop, a)) {
                    case Ok(cue) =>
                        let bg1 = Plugin.Backdrop.apply(now, cue, box#backdrop);
                        let bg2 = if (isSilent) Plugin.Backdrop.settle(bg1) else bg1;
                        ({ backdrop = bg2 | box }, Plugin.Conversation.Wants.Nothing)
                    case Err(_) => (box, Plugin.Conversation.Wants.Nothing)
                }
            case "show" =>
                match YarnCommands.parse(Plugin.Portraits.showSpec("", Nil), cmd) |> Result.flatMap(a -> Plugin.Portraits.showCueOfArgs(cfg#portraits, a)) {
                    case Ok(cue) =>
                        let p1 = Plugin.Portraits.apply(now, cue, box#portraits);
                        let p2 = if (isSilent) Plugin.Portraits.settle(p1) else p1;
                        ({ portraits = p2 | box }, Plugin.Conversation.Wants.Nothing)
                    case Err(_) => (box, Plugin.Conversation.Wants.Nothing)
                }
            case "hide" =>
                match YarnCommands.parse(Plugin.Portraits.hideSpec("", Nil), cmd) |> Result.flatMap(a -> Plugin.Portraits.hideCuesOfArgs(cfg#portraits, a, 0.0)) {
                    case Ok(cues) =>
                        let p1 = cues |> List.foldLeft((acc, cue) -> Plugin.Portraits.apply(now, cue, acc), box#portraits);
                        let p2 = if (isSilent) Plugin.Portraits.settle(p1) else p1;
                        ({ portraits = p2 | box }, Plugin.Conversation.Wants.Nothing)
                    case Err(_) => (box, Plugin.Conversation.Wants.Nothing)
                }
            case "move" =>
                match YarnCommands.parse(Plugin.Portraits.moveSpec("", Nil), cmd) |> Result.flatMap(a -> Plugin.Portraits.moveCueOfArgs(cfg#portraits, a)) {
                    case Ok(cue) =>
                        let p1 = Plugin.Portraits.apply(now, cue, box#portraits);
                        let p2 = if (isSilent) Plugin.Portraits.settle(p1) else p1;
                        ({ portraits = p2 | box }, Plugin.Conversation.Wants.Nothing)
                    case Err(_) => (box, Plugin.Conversation.Wants.Nothing)
                }
            case "text" =>
                let spec = YarnCommands.spec("text", "", Plugin.MessagePage.textParams(""));
                match YarnCommands.parse(spec, cmd) |> Result.flatMap(a -> Plugin.MessagePage.styleOfArgs(cfg#page, a, box#page)) {
                    case Ok(style) => ({ page = Plugin.MessagePage.withStyle(style, box#page) | box }, Plugin.Conversation.Wants.Nothing)
                    case Err(_)    => (box, Plugin.Conversation.Wants.Nothing)
                }
            case "window" =>
                match YarnCommands.parse(Plugin.MessagePage.windowSpec(Nil), cmd) {
                    case Ok(args) =>
                        let nextPage = Plugin.MessagePage.applyWindowArgs(0.2, Plugin.MessagePage.Mode.Adv, args, box#page);
                        ({ page = nextPage | box }, Plugin.Conversation.Wants.Nothing)
                    case Err(_) => (box, Plugin.Conversation.Wants.Nothing)
                }
            case "beat" =>
                let sec = List.head(cmd#args) |> Option.flatMap(Float64.fromString) |> Option.getWithDefault(0.5);
                (box, Plugin.Conversation.Wants.Wait(sec))
            case "hold" =>
                let sec = List.head(cmd#args) |> Option.flatMap(Float64.fromString) |> Option.getWithDefault(2.0);
                (box, Plugin.Conversation.Wants.WaitOrTap(sec))
            case _ =>
                let (nextExt, wants) = onCmd(replay, cmd, box#ext);
                ({ ext = nextExt | box }, wants)
        }

    def stageSnapshot(portraits: Plugin.Portraits.State[c], backdrop: Plugin.Backdrop.State[c], page: Plugin.MessagePage.Page): Json =
        JsonCodec.encodeObject(
            ("portraits", Plugin.Portraits.markToJson(portraits))
            :: ("backdrop", Plugin.Backdrop.markToJson(backdrop))
            :: ("page", Plugin.MessagePage.toJson(page))
            :: Nil
        )

    def applyStageSnapshot(json: Json, box: RunBox[c, ext]): RunBox[c, ext] =
        match json {
            case Json.JObject(m) =>
                let p = Map.get("portraits", m) |> Option.map(j -> Plugin.Portraits.markOr(box#portraits, j)) |> Option.getWithDefault(box#portraits);
                let bg = Map.get("backdrop", m) |> Option.map(j -> Plugin.Backdrop.markOr(box#backdrop, j)) |> Option.getWithDefault(box#backdrop);
                let pg = Map.get("page", m) |> Option.flatMap(j -> Result.toOption(Plugin.MessagePage.fromJson(j))) |> Option.getWithDefault(box#page);
                { portraits = p, backdrop = bg, page = pg | box }
            case _ => box
        }
}
