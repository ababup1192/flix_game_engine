// Plugin.NovelStage — 画風・デバイスサイズに依存しないノベル舞台の純粋合成プラグイン。
// 既存 6 プラグイン（Conversation / Backlog / AutoSkip / Portraits / Backdrop / MessagePage）を
// 非公開 ADT（Stage）で束ね、標準コマンド配線・プラグイン拡張フック（Driver）・
// ライブエディタ接続口（attachLive）を提供する。
// 描画物（Render.PlacedItem）や解像度定数は持たず、Active 時のみ Option[FrameView] を返す。
pub mod Plugin.NovelStage {

    use fge::{
        App, Clock, JsonCodec, Log, Vec2, Yarn, YarnCommands, YarnLines, YarnPatch, YarnStorage
    }
    use Util.Json.Json

    // ── Config（1-case enum で包み、大きな record の型展開を防ぐ） ──

    pub type alias ConfigRec = {
        cps = Float64,
        autoDelay = Float64,
        skipInterval = Float64,
        skipUnread = Bool,
        backlogLimit = Int32,
        windowFade = Float64,
        beatDefault = Float64,
        holdDefault = Float64,
        portraits = Plugin.Portraits.Config,
        backdrop = Plugin.Backdrop.Config,
        page = Plugin.MessagePage.Config,
        speakerName = String -> String,
        keepBackdropOnClose = Bool
    }

    enum ConfigData {
        case Config(ConfigRec)
    }

    pub type alias Config = ConfigData

    pub def configOf(rec: ConfigRec): Config = ConfigData.Config(rec)

    pub def configRec(cfg: Config): ConfigRec = match cfg {
        case ConfigData.Config(rec) => rec
    }

    /// 既定の設定（テストや最小起動用）。
    pub def defaultConfig(): Config = configOf({
        cps = 42.0,
        autoDelay = 1.6,
        skipInterval = 0.08,
        skipUnread = false,
        backlogLimit = 200,
        windowFade = 0.2,
        beatDefault = 0.5,
        holdDefault = 2.0,
        portraits = Plugin.Portraits.defaultConfig(),
        backdrop = Plugin.Backdrop.defaultConfig(),
        page = Plugin.MessagePage.defaultConfig(),
        speakerName = id -> id,
        keepBackdropOnClose = false
    })

    /// 会話終了（Closed）後も最後の背景を残すかを設定する（純粋ノベル向け・既定は false）。
    pub def withKeepBackdropOnClose(keep: Bool, cfg: Config): Config =
        configOf({ keepBackdropOnClose = keep | configRec(cfg) })

    // ── Presentation（Modal: 本格会話 / Overlay: 動きながらの掛け合い） ──

    pub enum Presentation with Eq, ToString {
        case Modal
        case Overlay
    }

    // ── Stage（非公開 ADT：将来のスロット追加で外側のコードが壊れない） ──

    type alias ActiveRec[c: Type] = {
        conversation = Plugin.Conversation.State[c],
        backlog = Plugin.Backlog.State,
        autoSkip = Plugin.AutoSkip.State,
        portraits = Plugin.Portraits.State[c],
        backdrop = Plugin.Backdrop.State[c],
        page = Plugin.MessagePage.Page,
        presentation = Presentation,
        overlayTimer = Float64
    }

    enum StageData[c: Type] {
        case Closed(YarnStorage.Storage, Plugin.Backlog.State, Option[Plugin.Backdrop.State[c]])
        case Active(ActiveRec[c])
    }

    /// 舞台の状態（不透明型）。操作はすべて本モジュールの関数を通す。
    pub type alias Stage[c: Type] = StageData[c]

    // ── FrameView（1-case enum で包み、描画モデルを画風非依存で渡す） ──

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

    pub type alias FrameViewRec = {
        backdrop = { view = Plugin.Backdrop.View, frame = Plugin.Backdrop.Frame },
        portraits = List[Plugin.Portraits.Placed],
        page = Option[PageView],
        readMode = Plugin.AutoSkip.Mode,
        presentation = Presentation
    }

    enum FrameViewData {
        case FrameView(FrameViewRec)
    }

    /// Active 時の 1 フレーム描画モデル（画風・解像度フリー）。
    pub type alias FrameView = FrameViewData

    pub def frameViewRec(v: FrameView): FrameViewRec = match v {
        case FrameViewData.FrameView(rec) => rec
    }

    // ── Driver（program / cfg / fits / 拡張コマンド表 / line・chose フックの束） ──

    /// 拡張コマンドハンドラ（標準コマンドの上書きやプラグイン追加に使う）。
    /// Replay.Silent の時は状態だけ合わせ、効果音再生などの単発演出は起こさない。
    pub type alias CommandHandler[ext] =
        (Plugin.Conversation.Replay, Yarn.Command, ext) -> (ext, Plugin.Conversation.Wants)

    /// 台詞表示時の拡張フック（ボイス再生・口パク・実績など）。
    /// 加算型の ext を使う場合は withExtSnapshot を併用すると rollback / fromJson でも整合する。
    pub type alias OnLine[ext] =
        (Plugin.Conversation.Replay, Yarn.Line, ext) -> ext

    /// 選択肢確定時の拡張フック。
    pub type alias OnChose[ext] =
        (Plugin.Conversation.Replay, Yarn.Line, ext) -> ext

    type alias DriverRec[ext: Type] = {
        program = Yarn.Program,
        cfg = Config,
        fits = List[Plugin.MessagePage.Line] -> Bool,
        commands = Map[String, CommandHandler[ext]],
        commandsAfter = Map[String, CommandHandler[ext]],
        fallback = CommandHandler[ext],
        onLine = OnLine[ext],
        onChose = OnChose[ext],
        extToJson = ext -> Json,
        extReset = (Json, ext) -> ext
    }

    enum DriverData[ext: Type] {
        case Driver(DriverRec[ext])
    }

    /// 台本・設定・拡張ハンドラを束ねる不透明ドライバ。
    /// World には保持せず、毎フレーム driver(program, cfg, fits) で組み立てて渡す（軽量で、台本差し替えに自動追従する）。
    pub type alias Driver[ext: Type] = DriverData[ext]

    def driverRec(drv: Driver[ext]): DriverRec[ext] = match drv {
        case DriverData.Driver(rec) => rec
    }

    def noopCommand(_replay: Plugin.Conversation.Replay, _cmd: Yarn.Command, ext: ext): (ext, Plugin.Conversation.Wants) =
        (ext, Plugin.Conversation.Wants.Nothing)

    /// 基本ドライバを作る（標準コマンドのみ有効・拡張ハンドラ空）。
    /// World に持たず、最新の program から毎回組み立てて使う。
    pub def driver(program: Yarn.Program, cfg: Config, fits: List[Plugin.MessagePage.Line] -> Bool): Driver[ext] =
        DriverData.Driver({
            program = program,
            cfg = cfg,
            fits = fits,
            commands = Map.empty(),
            commandsAfter = Map.empty(),
            fallback = noopCommand,
            onLine = (_r, _l, e) -> e,
            onChose = (_r, _l, e) -> e,
            extToJson = _ -> Json.JNull,
            extReset = (_j, e) -> e
        })

    /// 名前付きコマンドハンドラを登録する（同名の標準コマンドがある場合は標準処理を置き換える）。
    pub def withCommand(name: String, onCmd: CommandHandler[ext], drv: Driver[ext]): Driver[ext] =
        let r = driverRec(drv);
        DriverData.Driver({ commands = Map.insert(name, onCmd, r#commands) | r })

    /// 標準コマンドの実行後に追加で呼ばれるハンドラを登録する（標準の立ち絵と Live2D を併用する等）。
    /// 標準コマンドの引数解釈が失敗した場合でも呼ばれる。
    pub def withCommandAfter(name: String, onCmd: CommandHandler[ext], drv: Driver[ext]): Driver[ext] =
        let r = driverRec(drv);
        DriverData.Driver({ commandsAfter = Map.insert(name, onCmd, r#commandsAfter) | r })

    /// 未登録コマンドのフォールバックハンドラを設定する。
    pub def withFallback(onCmd: CommandHandler[ext], drv: Driver[ext]): Driver[ext] =
        let r = driverRec(drv);
        DriverData.Driver({ fallback = onCmd | r })

    /// 台詞表示時の拡張フックを追記する（既存のフックの後に続けて実行）。
    pub def withOnLine(f: OnLine[ext], drv: Driver[ext]): Driver[ext] =
        let r = driverRec(drv);
        let prev = r#onLine;
        DriverData.Driver({ onLine = (rep, ln, e) -> f(rep, ln, prev(rep, ln, e)) | r })

    /// 選択肢確定時の拡張フックを追記する（既存のフックの後に続けて実行）。
    pub def withOnChose(f: OnChose[ext], drv: Driver[ext]): Driver[ext] =
        let r = driverRec(drv);
        let prev = r#onChose;
        DriverData.Driver({ onChose = (rep, ln, e) -> f(rep, ln, prev(rep, ln, e)) | r })

    /// rollback・fromJson 時に ext をノード先頭の状態へ巻き戻すためのスナップショット関数を登録する。
    /// backlog の各行にも保持されるため、snapshot は巻き戻しに要る値だけに小さく保つ。
    pub def withExtSnapshot(toJsonFn: ext -> Json, resetFn: (Json, ext) -> ext, drv: Driver[ext]): Driver[ext] =
        let r = driverRec(drv);
        DriverData.Driver({ extToJson = toJsonFn, extReset = resetFn | r })

    /// ライブエディタ自動接続（attachLive）のアクセス窓口。
    /// driverOf・extOf・setExt を通すことで、途中行へのジャンプ時にもゲームの拡張コマンドが Silent で反映される。
    pub type alias LiveAccess[w, c, ext] = {
        programOf = w -> Yarn.Program,
        setProgram = (Yarn.Program, w) -> w,
        driverOf = (Yarn.Program, w) -> Driver[ext],
        nowOf = w -> Clock.Time[c],
        getStage = w -> Stage[c],
        setStage = (Stage[c], w) -> w,
        extOf = w -> ext,
        setExt = (ext, w) -> w
    }

    // ── 基本操作 ──

    /// 初期状態（会話未開始の Closed）。
    pub def empty(cfg: Config): Stage[c] =
        StageData.Closed(YarnStorage.empty(), Plugin.Backlog.empty(configRec(cfg)#backlogLimit), None)

    /// 会話が進行中か。
    pub def isActive(st: Stage[c]): Bool = match st {
        case StageData.Active(_)       => true
        case StageData.Closed(_, _, _) => false
    }

    /// 会話が閉じているか。
    pub def isClosed(st: Stage[c]): Bool = not isActive(st)

    /// 進行中のプレゼンテーション種別（Modal / Overlay）。Closed 時は None。
    pub def presentationOf(st: Stage[c]): Option[Presentation] = match st {
        case StageData.Closed(_, _, _) => None
        case StageData.Active(rec)     => Some(rec#presentation)
    }

    /// 現在の Yarn 変数ストレージを取り出す（Closed / Active どちらでも取得可能）。
    pub def storageOf(st: Stage[c]): YarnStorage.Storage = match st {
        case StageData.Closed(storage, _, _) => storage
        case StageData.Active(rec)           => Plugin.Conversation.storageOf({ conversation = rec#conversation })
    }

    /// Yarn 変数ストレージを差し替える（Closed / Active どちらでも適用可能）。
    pub def withStorage(storage: YarnStorage.Storage, st: Stage[c]): Stage[c] = match st {
        case StageData.Closed(_, backlog, kept) =>
            StageData.Closed(storage, backlog, kept)
        case StageData.Active(rec) =>
            let nextConv = Plugin.Conversation.withStorage(storage, { conversation = rec#conversation })#conversation;
            StageData.Active({ conversation = nextConv | rec })
    }

    /// 履歴の一覧（古い順）を取り出す。
    pub def backlogView(st: Stage[c]): List[Plugin.Backlog.Item] =
        let bl = match st {
            case StageData.Closed(_, b, _) => b
            case StageData.Active(rec)     => rec#backlog
        };
        Plugin.Backlog.view({ backlog = bl })

    /// Closed 状態で keepBackdropOnClose が有効な場合、会話終了直前の背景描画モデルを返す。
    pub def closedBackdropView(now: Clock.Time[c], cfg: Config, st: Stage[c]): Option[{ view = Plugin.Backdrop.View, frame = Plugin.Backdrop.Frame }] =
        let c = configRec(cfg);
        if (not c#keepBackdropOnClose) None
        else match st {
            case StageData.Closed(_, _, Some(bg)) =>
                let bgView = Plugin.Backdrop.view(now, c#backdrop, bg);
                Some({ view = bgView, frame = Plugin.Backdrop.frameOf(bgView) })
            case _ => None
        }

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

    // ── 内部実行ボックス（既存 6 プラグインとの橋渡し専用） ──

    type alias RunBox[c: Type, ext: Type] = {
        conversation = Plugin.Conversation.State[c],
        backlog = Plugin.Backlog.State,
        autoSkip = Plugin.AutoSkip.State,
        portraits = Plugin.Portraits.State[c],
        backdrop = Plugin.Backdrop.State[c],
        page = Plugin.MessagePage.Page,
        presentation = Presentation,
        overlayTimer = Float64,
        ext = ext
    }

    def toBox(st: Stage[c], ext: ext): RunBox[c, ext] = match st {
        case StageData.Closed(storage, backlog, _) =>
            let baseConv = Plugin.Conversation.withStorage(storage, { conversation = Plugin.Conversation.empty() })#conversation;
            {
                conversation = baseConv,
                backlog = backlog,
                autoSkip = Plugin.AutoSkip.empty(),
                portraits = Plugin.Portraits.empty(),
                backdrop = Plugin.Backdrop.empty(),
                page = Plugin.MessagePage.empty(),
                presentation = Presentation.Modal,
                overlayTimer = 0.0,
                ext = ext
            }
        case StageData.Active(rec) =>
            {
                conversation = rec#conversation,
                backlog = rec#backlog,
                autoSkip = rec#autoSkip,
                portraits = rec#portraits,
                backdrop = rec#backdrop,
                page = rec#page,
                presentation = rec#presentation,
                overlayTimer = rec#overlayTimer,
                ext = ext
            }
    }

    def fromBox(box: RunBox[c, ext]): (Stage[c], ext) =
        let st =
            if (box#conversation#closed)
                StageData.Closed(Plugin.Conversation.storageOf(box), box#backlog, Some(box#backdrop))
            else
                StageData.Active({
                    conversation = box#conversation,
                    backlog = box#backlog,
                    autoSkip = box#autoSkip,
                    portraits = box#portraits,
                    backdrop = box#backdrop,
                    page = box#page,
                    presentation = box#presentation,
                    overlayTimer = box#overlayTimer
                });
        (st, box#ext)

    def hooksOf(now: Clock.Time[c], d: DriverRec[ext]): Plugin.Conversation.Hooks[RunBox[c, ext]] =
        let c = configRec(d#cfg);
        {
            command = (replay, cmd, box) -> applyCommand(now, c, d, replay, cmd, box),
            line = (replay, line, box) -> {
                let b1 = Plugin.Backlog.recordLine(replay, line, box);
                let speakerLabel = if (String.isEmpty(line#speaker)) "" else c#speakerName(line#speaker);
                let msgLine = Plugin.MessagePage.lineOf(c#page, speakerLabel, line, b1#page)
                    |> Plugin.MessagePage.withRead(Plugin.Backlog.lastWasRead(b1));
                let nextPage = Plugin.MessagePage.show(d#fits, msgLine, b1#page);
                let speakerOpt = if (String.isEmpty(line#speaker)) None else Some(line#speaker);
                let nextPortraits = Plugin.Portraits.withSpeaker(now, c#portraits, speakerOpt, b1#portraits);
                let nextExt = d#onLine(replay, line, b1#ext);
                { page = nextPage, portraits = nextPortraits, ext = nextExt | b1 }
            },
            chose = (replay, line, box) -> {
                let b1 = Plugin.Backlog.recordChoice(replay, line, box);
                { ext = d#onChose(replay, line, b1#ext) | b1 }
            },
            snapshot = box -> stageSnapshot(d, box#portraits, box#backdrop, box#page, box#ext),
            reset = (json, box) -> applyStageSnapshot(d, json, box)
        }

    // ── 進行・操作 API（Driver 統一インターフェース） ──

    /// 指定ノードを指定プレゼンテーション（Modal / Overlay）で開始する。
    /// Modal 中の Overlay は警告して無視。Overlay 中の Modal は開始後に Backlog.restart で巻き戻し境界を切る。
    pub def openAs(drv: Driver[ext], presentation: Presentation, node: String, now: Clock.Time[c], st: Stage[c], ext: ext): (Stage[c], ext) =
        let d = driverRec(drv);
        match (presentationOf(st), presentation) {
            case (Some(Presentation.Modal), Presentation.Overlay) =>
                Log.warnThen("[novel-stage] Modal 会話中の Overlay 開始（${node}）を無視しました", (st, ext))
            case (Some(Presentation.Overlay), Presentation.Modal) =>
                let bl = match st {
                    case StageData.Closed(_, b, _) => b
                    case StageData.Active(rec)     => rec#backlog
                };
                let b0 = { presentation = Presentation.Modal, overlayTimer = 0.0 | toBox(StageData.Closed(storageOf(st), bl, None), ext) };
                let b1 = Plugin.Conversation.openWith(storageOf(st), d#program, node, now, hooksOf(now, d), b0);
                // Modal を開いた後に restart することで、Modal 1 行目を先頭とし Banter へ戻らない境界を作る。
                let b2 = Plugin.Backlog.restart(b1);
                fromBox(b2)
            case _ =>
                let b0 = { presentation = presentation, overlayTimer = 0.0 | toBox(st, ext) };
                let b1 = Plugin.Conversation.openWith(storageOf(st), d#program, node, now, hooksOf(now, d), b0);
                closeIfOverlayOptions(b1)
        }

    /// 指定ノードの先頭から Modal 会話を開始する。
    pub def open(drv: Driver[ext], node: String, now: Clock.Time[c], st: Stage[c], ext: ext): (Stage[c], ext) =
        openAs(drv, Presentation.Modal, node, now, st, ext)

    def closeIfOverlayOptions(box: RunBox[c, ext]): (Stage[c], ext) =
        if (box#presentation == Presentation.Overlay and not List.isEmpty(Plugin.Conversation.view(box)#options))
            Log.warnThen(
                "[novel-stage] Overlay 会話で選択肢に到達したため会話を閉じました",
                (StageData.Closed(Plugin.Conversation.storageOf(box), box#backlog, Some(box#backdrop)), box#ext)
            )
        else fromBox(box)

    /// 指定ノード・指定行まで Silent リプレイで直行する。
    pub def openAt(drv: Driver[ext], storage: YarnStorage.Storage, node: String, line: Int32,
                   now: Clock.Time[c], st: Stage[c], ext: ext): (Stage[c], ext) =
        let d = driverRec(drv);
        let bl = match st {
            case StageData.Closed(_, b, _) => b
            case StageData.Active(rec)     => rec#backlog
        };
        let b0 = toBox(StageData.Closed(storage, bl, None), ext);
        let hooks = hooksOf(now, d);
        let b1 = if (line <= 0)
            Plugin.Conversation.openWith(storage, d#program, node, now, hooks, b0)
        else match Yarn.nodeOf(node, d#program) |> Option.flatMap(n -> YarnLines.sayLineBefore(YarnLines.rowsOf(n), line)) {
            case Some(targetLine) => Plugin.Conversation.openAtWith(storage, d#program, node, targetLine, now, hooks, b0)
            case None             => Plugin.Conversation.openWith(storage, d#program, node, now, hooks, b0)
        };
        fromBox(b1)

    /// 毎フレーム更新。Closed 時は何もせず即返す。Overlay は独立タイマーで自動進行する。
    pub def tick(drv: Driver[ext], dt: Float64, now: Clock.Time[c], st: Stage[c], ext: ext): (Stage[c], ext) = match st {
        case StageData.Closed(_, _, _) => (st, ext)
        case StageData.Active(rec) =>
            let d = driverRec(drv);
            let c = configRec(d#cfg);
            let hooks = hooksOf(now, d);
            let b1 = Plugin.Conversation.tick(d#program, c#cps, dt, now, hooks, toBox(st, ext));
            let b2 =
                if (rec#presentation == Presentation.Overlay) {
                    let v = Plugin.Conversation.view(b1);
                    if (v#phase == Plugin.Conversation.Phase.Typed and List.isEmpty(v#options)) {
                        let nextT = b1#overlayTimer + dt;
                        if (nextT >= c#autoDelay)
                            Plugin.Conversation.advance(d#program, now, hooks, { overlayTimer = 0.0 | b1 })
                        else
                            { overlayTimer = nextT | b1 }
                    } else { overlayTimer = 0.0 | b1 }
                } else {
                    let autoCfg: Plugin.AutoSkip.Config = {
                        autoDelay = c#autoDelay,
                        skipInterval = c#skipInterval,
                        skipUnread = c#skipUnread
                    };
                    Plugin.AutoSkip.tick(d#program, autoCfg, dt, now, Plugin.Backlog.lastWasRead(b1), hooks, b1)
                };
            let nextPage = Plugin.MessagePage.stepFade(dt, b2#page);
            closeIfOverlayOptions({ page = nextPage | b2 })
    }

    /// 決定送り。Closed 時は何もせず即返す。
    pub def advance(drv: Driver[ext], now: Clock.Time[c], st: Stage[c], ext: ext): (Stage[c], ext) = match st {
        case StageData.Closed(_, _, _) => (st, ext)
        case StageData.Active(_) =>
            let d = driverRec(drv);
            let b0 = Plugin.AutoSkip.stop(toBox(st, ext));
            let hooks = hooksOf(now, d);
            let view = Plugin.Conversation.view(b0);
            let b1 = if (not List.isEmpty(view#options))
                Plugin.Conversation.confirm(d#program, now, hooks, b0)
            else
                Plugin.Conversation.advance(d#program, now, hooks, b0);
            fromBox(b1)
    }

    /// 選択肢を番号で確定する。Closed 時は無変化。
    pub def pickOption(drv: Driver[ext], index: Int32, now: Clock.Time[c], st: Stage[c], ext: ext): (Stage[c], ext) = match st {
        case StageData.Closed(_, _, _) => (st, ext)
        case StageData.Active(_) =>
            let d = driverRec(drv);
            let b0 = Plugin.AutoSkip.stop(toBox(st, ext));
            let b1 = Plugin.Conversation.pick(d#program, index, now, hooksOf(now, d), b0);
            fromBox(b1)
    }

    /// 1 つ前の台詞へ巻き戻す（ext も Silent で流し直して整合させる）。
    pub def rollback(drv: Driver[ext], now: Clock.Time[c], st: Stage[c], ext: ext): (Stage[c], ext) = match st {
        case StageData.Closed(_, _, _) => (st, ext)
        case StageData.Active(_) =>
            let d = driverRec(drv);
            let b1 = Plugin.Backlog.rollback(d#program, now, hooksOf(now, d), toBox(st, ext));
            fromBox(b1)
    }

    /// 選択肢カーソル移動。Closed 時は無変化。
    pub def moveCursor(delta: Int32, st: Stage[c]): Stage[c] = match st {
        case StageData.Closed(_, _, _) => st
        case StageData.Active(rec) =>
            let moved = Plugin.Conversation.moveCursor(delta, { conversation = rec#conversation });
            StageData.Active({ conversation = moved#conversation | rec })
    }

    /// オート送りを切り替える。
    pub def toggleAuto(st: Stage[c]): Stage[c] = match st {
        case StageData.Closed(_, _, _) => st
        case StageData.Active(rec) =>
            let next = Plugin.AutoSkip.toggleAuto({ autoSkip = rec#autoSkip });
            StageData.Active({ autoSkip = next#autoSkip | rec })
    }

    /// 既読スキップを切り替える。
    pub def toggleSkip(st: Stage[c]): Stage[c] = match st {
        case StageData.Closed(_, _, _) => st
        case StageData.Active(rec) =>
            let next = Plugin.AutoSkip.toggleSkip({ autoSkip = rec#autoSkip });
            StageData.Active({ autoSkip = next#autoSkip | rec })
    }

    /// オート・スキップを停止する。
    pub def stopAutoSkip(st: Stage[c]): Stage[c] = match st {
        case StageData.Closed(_, _, _) => st
        case StageData.Active(rec) =>
            let next = Plugin.AutoSkip.stop({ autoSkip = rec#autoSkip });
            StageData.Active({ autoSkip = next#autoSkip | rec })
    }

    // ── 描画モデル（画風・解像度フリー） ──

    /// 任意の viewport と本文高さから、Active 時のみ FrameView を組む（Closed 時は None）。
    pub def viewModel(viewport: Vec2.Vec2, textHeight: Float64, now: Clock.Time[c], cfg: Config, st: Stage[c]): Option[FrameView] = match st {
        case StageData.Closed(_, _, _) => None
        case StageData.Active(rec) =>
            let c = configRec(cfg);
            let convView = Plugin.Conversation.view({ conversation = rec#conversation });
            let bgView = Plugin.Backdrop.view(now, c#backdrop, rec#backdrop);
            let bgFrame = Plugin.Backdrop.frameOf(bgView);
            let pageView =
                if (not Plugin.MessagePage.isVisible(rec#page)) None
                else {
                    let screen = { w = viewport#x, h = viewport#y };
                    let layout = Plugin.MessagePage.layout(screen, rec#page#mode, List.length(convView#options), textHeight);
                    let curSpeaker = rec#page#current |> Option.map(l -> l#speaker) |> Option.filter(s -> not String.isEmpty(s));
                    let curText = rec#page#current |> Option.map(l -> String.takeLeft(convView#visible, l#text)) |> Option.getWithDefault("");
                    Some({
                        alpha = Plugin.MessagePage.fadeAlpha(rec#page),
                        mode = rec#page#mode,
                        lines = rec#page#lines,
                        visibleChars = convView#visible,
                        currentText = curText,
                        currentSpeaker = curSpeaker,
                        options = convView#options,
                        layout = layout
                    })
                };
            Some(FrameViewData.FrameView({
                backdrop = { view = bgView, frame = bgFrame },
                portraits = Plugin.Portraits.view(now, c#portraits, rec#portraits),
                page = pageView,
                readMode = Plugin.AutoSkip.modeOf({ autoSkip = rec#autoSkip }),
                presentation = rec#presentation
            }))
    }

    // ── ライブエディタ自動接続 ──

    def novelModeWord(st: Stage[c]): String = match st {
        case StageData.Closed(_, _, _) => "none"
        case StageData.Active(rec)     => match rec#presentation {
            case Presentation.Modal   => "modal"
            case Presentation.Overlay => "overlay"
        }
    }

    def currentLineSource(st: Stage[c]): Option[{ file = String, line = Int32, speaker = String, text = String }] = match st {
        case StageData.Closed(_, _, _) => None
        case StageData.Active(rec)  =>
            rec#page#current |> Option.flatMap(l -> l#source |> Option.map(src -> {
                file = src#file, line = src#line, speaker = l#speaker, text = l#text
            }))
    }

    def lineWordOf(st: Stage[c]): String = match currentLineSource(st) {
        case Some(s) => "${s#file}:${s#line}"
        case None    => ""
    }

    def varsWordOf(st: Stage[c]): String =
        let w = YarnStorage.statusWordOf(Some(storageOf(st)));
        if (String.startsWith({ prefix = "vars=" }, w)) String.dropLeft(5, w) else w

    /// 舞台の現在行と変数をライブエディタ標準の 1 行（`novel=modal line=<file>:<N> vars=$a:1`）に整形する。
    pub def liveStatusLine(st: Stage[c]): String =
        let modePart = "novel=${novelModeWord(st)}";
        let lineVal = lineWordOf(st);
        let linePart = if (String.isEmpty(lineVal)) "" else "line=${lineVal}";
        let varsPart = YarnStorage.statusWordOf(Some(storageOf(st)));
        (modePart :: linePart :: varsPart :: Nil)
            |> List.filter(s -> not String.isEmpty(s))
            |> String.intercalate(" ")

    /// 前後の World 差分から、タイムライン用の Dialogue ライブイベント（行変化・終了）を純粋生成する。
    pub def dialogueEventsOf(access: LiveAccess[w, c, ext]): { before = w, after = w } -> List[App.LiveEvent] =
        ws -> {
            let stBefore = access#getStage(ws#before);
            let stAfter = access#getStage(ws#after);
            let beforeSrc = currentLineSource(stBefore);
            let afterSrc = currentLineSource(stAfter);
            match (isActive(stBefore), isActive(stAfter)) {
                case (true, false) =>
                    { category = App.LiveEventCategory.Dialogue, id = "dialogue_closed", label = "closed" } :: Nil
                case (_, true) =>
                    let changed = match (beforeSrc, afterSrc) {
                        case (Some(b), Some(a)) => b#file != a#file or b#line != a#line
                        case (None, Some(_))    => true
                        case _                  => false
                    };
                    if (not changed) Nil
                    else match afterSrc {
                        case Some(a) =>
                            let sp = if (String.isEmpty(a#speaker)) "" else "${a#speaker}: ";
                            { category = App.LiveEventCategory.Dialogue, id = "dialogue_line",
                              label = "${a#file}:${a#line} ${sp}${a#text}" } :: Nil
                        case None => Nil
                    }
                case _ => Nil
            }
        }

    /// Game.app へ 1 行パイプするだけでノベル用ライブエディタの全口を自動配線する（既存 Starts / statusLine は壊さない）。
    pub def attachLive(access: LiveAccess[w, c, ext], app: App.App[w, ef]): App.App[w, ef] =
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
            |> App.addStatusField("novel", w -> checked_ecast(novelModeWord(access#getStage(w))))
            |> App.addStatusField("line", w -> checked_ecast(lineWordOf(access#getStage(w))))
            |> App.addStatusField("vars", w -> checked_ecast(varsWordOf(access#getStage(w))))
            |> App.addLiveEvents(ws -> checked_ecast(dialogueEventsOf(access)(ws)))
            |> App.onRequest("/dialogue", (args, w) -> applyDialogueRequest(access, args, w))
            |> App.onRequest("/vars", YarnStorage.varsHandler(varsAccess))

    // ── セーブ・ロード（JSON・Closed 変数保持・ext 復元対応） ──

    /// 舞台と拡張状態 ext を JSON へ変換する（Closed の Yarn 変数・既読・ext も保持）。
    pub def toJsonWith(drv: Driver[ext], st: Stage[c], ext: ext): Json =
        let d = driverRec(drv);
        match st {
            case StageData.Closed(storage, backlog, _) =>
                JsonCodec.encodeObject(
                    ("kind", Json.JString("closed"))
                    :: ("storage", YarnStorage.toJson(storage))
                    :: ("read", Json.JArray(Plugin.Backlog.readKeys({ backlog = backlog }) |> List.map(Json.JString) |> List.toVector))
                    :: ("ext", d#extToJson(ext))
                    :: Nil
                )
            case StageData.Active(rec) =>
                match Plugin.Conversation.markOf({ conversation = rec#conversation }) {
                    case Some(m) =>
                        JsonCodec.encodeObject(
                            ("kind", Json.JString("active"))
                            :: ("mark", Plugin.Conversation.markToJson(m))
                            :: ("read", Json.JArray(Plugin.Backlog.readKeys({ backlog = rec#backlog }) |> List.map(Json.JString) |> List.toVector))
                            :: ("stage", stageSnapshot(d, rec#portraits, rec#backdrop, rec#page, ext))
                            :: Nil
                        )
                    case None =>
                        JsonCodec.encodeObject(
                            ("kind", Json.JString("closed"))
                            :: ("storage", YarnStorage.toJson(Plugin.Conversation.storageOf({ conversation = rec#conversation })))
                            :: ("read", Json.JArray(Plugin.Backlog.readKeys({ backlog = rec#backlog }) |> List.map(Json.JString) |> List.toVector))
                            :: ("ext", d#extToJson(ext))
                            :: Nil
                        )
                }
        }

    /// 舞台のみを JSON へ変換する（ext を使わない簡易版）。
    pub def toJson(st: Stage[c]): Json =
        toJsonWith(driver(Yarn.empty(), defaultConfig(), _ -> true), st, ())

    /// JSON から舞台と拡張状態 ext を復元する（不正な形式・未知の kind は Err）。
    pub def fromJson(drv: Driver[ext], now: Clock.Time[c], json: Json, ext: ext): Result[String, (Stage[c], ext)] =
        let d = driverRec(drv);
        let c = configRec(d#cfg);
        match json {
            case Json.JObject(m) =>
                let readList = match Map.get("read", m) {
                    case Some(Json.JArray(xs)) => xs |> Vector.toList |> List.filterMap(j -> match j {
                        case Json.JString(s) => Some(s)
                        case _               => None
                    })
                    case _ => Nil
                };
                let baseBacklog = Plugin.Backlog.withRead(readList, { backlog = Plugin.Backlog.empty(c#backlogLimit) })#backlog;
                match Map.get("kind", m) {
                    case Some(Json.JString("closed")) =>
                        let restoredExt = match Map.get("ext", m) {
                            case Some(Json.JNull) => ext
                            case Some(ej)         => d#extReset(ej, ext)
                            case None             => ext
                        };
                        let storage = match Map.get("storage", m) {
                            case None     => Ok(YarnStorage.empty())
                            case Some(sj) => match YarnStorage.fromJson(sj) {
                                case Some(s) => Ok(s)
                                case None    => Err("novel-stage: closed の storage JSON が不正です")
                            }
                        };
                        Result.map(s -> (StageData.Closed(s, baseBacklog, None), restoredExt), storage)
                    case Some(Json.JString("active")) =>
                        let b0 = toBox(StageData.Closed(YarnStorage.empty(), baseBacklog, None), ext);
                        let b1 = match Map.get("stage", m) {
                            case Some(sj) => applyStageSnapshot(d, sj, b0)
                            case None     => b0
                        };
                        match Map.get("mark", m) |> Option.flatMap(Plugin.Conversation.markFromJson) {
                            case Some(mark) =>
                                let b2 = Plugin.Conversation.restoreTo(d#program, now, hooksOf(now, d), mark, b1);
                                Ok(fromBox(b2))
                            case None =>
                                Err("novel-stage: active の mark が欠けています")
                        }
                    case _ =>
                        Err("novel-stage: kind は \"closed\" または \"active\" が必要です")
                }
            case _ => Err("novel-stage: JSON オブジェクトではありません")
        }

    /// JSON から復元し、失敗時は警告を出して fallback を返す安全ラッパー。
    pub def fromJsonOr(fallback: (Stage[c], ext), drv: Driver[ext], now: Clock.Time[c], json: Json): (Stage[c], ext) =
        match fromJson(drv, now, json, snd(fallback)) {
            case Ok(v)    => v
            case Err(why) => Log.fellBackThen("novel-stage", "fromJson", "fallback", why, fallback)
        }

    // ── 内部ヘルパー ──

    def applyDialogueRequest(access: LiveAccess[w, c, ext], args: Map[String, String], w: w): Result[String, w] =
        let wWithProg = match Map.get("json", args) {
            case None => Ok(w)
            case Some(rawJson) =>
                match Yarn.fromJson(rawJson) {
                    case Some(prog) => Ok(access#setProgram(prog, w))
                    case None       => Err("dialogue.json の読み込みに失敗")
                }
        };
        Result.flatMap(w1 -> applyTalkArgs(access, args, w1), wWithProg)

    def applyTalkArgs(access: LiveAccess[w, c, ext], args: Map[String, String], w: w): Result[String, w] =
        let prog0 = access#programOf(w);
        let node = Map.getWithDefault("talk", Map.getWithDefault("node", "Start", args), args);
        let line = Map.get("line", args) |> Option.flatMap(Int32.fromString) |> Option.getWithDefault(0);
        let startFile = Yarn.nodeOf(node, prog0) |> Option.map(n -> n#source#file) |> Option.getWithDefault("");
        let patch = YarnPatch.fromArgs(startFile, prog0, args);
        let prog = if (YarnPatch.isEdited(patch)) YarnPatch.applyTo(patch, prog0) else prog0;
        let curStage = access#getStage(w);
        let baseStorage = storageOf(curStage);
        match YarnStorage.withArgs(args, prog, baseStorage) {
            case Err(why) => Err(why)
            case Ok(storage) =>
                let drv = access#driverOf(prog, w);
                let (nextStage, nextExt) = openAt(drv, storage, node, line, access#nowOf(w), curStage, access#extOf(w));
                Ok(w |> access#setProgram(prog) |> access#setStage(nextStage) |> access#setExt(nextExt))
        }

    def warnCmdErr(isSilent: Bool, cmd: Yarn.Command, why: String, v: a): a =
        if (isSilent) v
        else Log.warnThen("[novel-stage] <<${cmd#name}>> (${cmd#source#file}:${cmd#source#line}): ${why}", v)

    def runAfterCommand(d: DriverRec[ext], replay: Plugin.Conversation.Replay, cmd: Yarn.Command,
                        box: RunBox[c, ext], baseWants: Plugin.Conversation.Wants): (RunBox[c, ext], Plugin.Conversation.Wants) =
        match Map.get(cmd#name, d#commandsAfter) {
            case None => (box, baseWants)
            case Some(onCmd) =>
                let (nextExt, afterWants) = onCmd(replay, cmd, box#ext);
                let wants = match baseWants {
                    case Plugin.Conversation.Wants.Nothing => afterWants
                    case _                                 => baseWants
                };
                ({ ext = nextExt | box }, wants)
        }

    def applyCommand(now: Clock.Time[c], c: ConfigRec, d: DriverRec[ext], replay: Plugin.Conversation.Replay,
                     cmd: Yarn.Command, box: RunBox[c, ext]): (RunBox[c, ext], Plugin.Conversation.Wants) =
        // 1. 明示登録された拡張コマンドを最優先（標準コマンドの置き換えにも対応）
        match Map.get(cmd#name, d#commands) {
            case Some(onCmd) =>
                let (nextExt, wants) = onCmd(replay, cmd, box#ext);
                ({ ext = nextExt | box }, wants)
            case None =>
                // 2. 標準 6 プラグイン向けコマンド（必要に応じて commandsAfter を続けて実行）
                let isSilent = replay == Plugin.Conversation.Replay.Silent;
                let (b1, w1) = match cmd#name {
                    case "bg" =>
                        match YarnCommands.parse(Plugin.Backdrop.bgSpec("", Nil), cmd) |> Result.flatMap(a -> Plugin.Backdrop.cueOfArgs(c#backdrop, a)) {
                            case Ok(cue) =>
                                let bg1 = Plugin.Backdrop.apply(now, cue, box#backdrop);
                                let bg2 = if (isSilent) Plugin.Backdrop.settle(bg1) else bg1;
                                ({ backdrop = bg2 | box }, Plugin.Conversation.Wants.Nothing)
                            case Err(why) => warnCmdErr(isSilent, cmd, why, (box, Plugin.Conversation.Wants.Nothing))
                        }
                    case "show" =>
                        match YarnCommands.parse(Plugin.Portraits.showSpec("", Nil), cmd) |> Result.flatMap(a -> Plugin.Portraits.showCueOfArgs(c#portraits, a)) {
                            case Ok(cue) =>
                                let p1 = Plugin.Portraits.apply(now, cue, box#portraits);
                                let p2 = if (isSilent) Plugin.Portraits.settle(p1) else p1;
                                ({ portraits = p2 | box }, Plugin.Conversation.Wants.Nothing)
                            case Err(why) => warnCmdErr(isSilent, cmd, why, (box, Plugin.Conversation.Wants.Nothing))
                        }
                    case "hide" =>
                        match YarnCommands.parse(Plugin.Portraits.hideSpec("", Nil), cmd) |> Result.flatMap(a -> Plugin.Portraits.hideCuesOfArgs(c#portraits, a, 0.0)) {
                            case Ok(cues) =>
                                let p1 = cues |> List.foldLeft((acc, cue) -> Plugin.Portraits.apply(now, cue, acc), box#portraits);
                                let p2 = if (isSilent) Plugin.Portraits.settle(p1) else p1;
                                ({ portraits = p2 | box }, Plugin.Conversation.Wants.Nothing)
                            case Err(why) => warnCmdErr(isSilent, cmd, why, (box, Plugin.Conversation.Wants.Nothing))
                        }
                    case "move" =>
                        match YarnCommands.parse(Plugin.Portraits.moveSpec("", Nil), cmd) |> Result.flatMap(a -> Plugin.Portraits.moveCueOfArgs(c#portraits, a)) {
                            case Ok(cue) =>
                                let p1 = Plugin.Portraits.apply(now, cue, box#portraits);
                                let p2 = if (isSilent) Plugin.Portraits.settle(p1) else p1;
                                ({ portraits = p2 | box }, Plugin.Conversation.Wants.Nothing)
                            case Err(why) => warnCmdErr(isSilent, cmd, why, (box, Plugin.Conversation.Wants.Nothing))
                        }
                    case "text" =>
                        let spec = YarnCommands.spec("text", "", Plugin.MessagePage.textParams(""));
                        match YarnCommands.parse(spec, cmd) |> Result.flatMap(a -> Plugin.MessagePage.styleOfArgs(c#page, a, box#page)) {
                            case Ok(style) => ({ page = Plugin.MessagePage.withStyle(style, box#page) | box }, Plugin.Conversation.Wants.Nothing)
                            case Err(why)  => warnCmdErr(isSilent, cmd, why, (box, Plugin.Conversation.Wants.Nothing))
                        }
                    case "window" =>
                        match YarnCommands.parse(Plugin.MessagePage.windowSpec(Nil), cmd) {
                            case Ok(args) =>
                                let nextPage = Plugin.MessagePage.applyWindowArgs(c#windowFade, Plugin.MessagePage.Mode.Adv, args, box#page);
                                ({ page = nextPage | box }, Plugin.Conversation.Wants.Nothing)
                            case Err(why) => warnCmdErr(isSilent, cmd, why, (box, Plugin.Conversation.Wants.Nothing))
                        }
                    case "beat" =>
                        let sec = List.head(cmd#args) |> Option.flatMap(Float64.fromString) |> Option.getWithDefault(c#beatDefault);
                        (box, Plugin.Conversation.Wants.Wait(sec))
                    case "hold" =>
                        let sec = List.head(cmd#args) |> Option.flatMap(Float64.fromString) |> Option.getWithDefault(c#holdDefault);
                        let wants = if (box#presentation == Presentation.Overlay) Plugin.Conversation.Wants.Wait(sec) else Plugin.Conversation.Wants.WaitOrTap(sec);
                        (box, wants)
                    case _ =>
                        // 3. フォールバックハンドラ
                        let (nextExt, wants) = d#fallback(replay, cmd, box#ext);
                        ({ ext = nextExt | box }, wants)
                };
                runAfterCommand(d, replay, cmd, b1, w1)
        }

    def stageSnapshot(d: DriverRec[ext], portraits: Plugin.Portraits.State[c], backdrop: Plugin.Backdrop.State[c],
                      page: Plugin.MessagePage.Page, ext: ext): Json =
        JsonCodec.encodeObject(
            ("portraits", Plugin.Portraits.markToJson(portraits))
            :: ("backdrop", Plugin.Backdrop.markToJson(backdrop))
            :: ("page", Plugin.MessagePage.toJson(page))
            :: ("ext", d#extToJson(ext))
            :: Nil
        )

    def applyStageSnapshot(d: DriverRec[ext], json: Json, box: RunBox[c, ext]): RunBox[c, ext] =
        match json {
            case Json.JObject(m) =>
                let p = Map.get("portraits", m) |> Option.map(j -> Plugin.Portraits.markOr(box#portraits, j)) |> Option.getWithDefault(box#portraits);
                let bg = Map.get("backdrop", m) |> Option.map(j -> Plugin.Backdrop.markOr(box#backdrop, j)) |> Option.getWithDefault(box#backdrop);
                let pg = Map.get("page", m) |> Option.flatMap(j -> Result.toOption(Plugin.MessagePage.fromJson(j))) |> Option.getWithDefault(box#page);
                let nextExt = match Map.get("ext", m) {
                    case Some(Json.JNull) => box#ext
                    case Some(ej)         => d#extReset(ej, box#ext)
                    case None             => box#ext
                };
                { portraits = p, backdrop = bg, page = pg, ext = nextExt | box }
            case _ => box
        }
}
