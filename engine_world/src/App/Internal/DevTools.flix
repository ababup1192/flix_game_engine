// App.Internal.DevTools — 開発の道具（リモートデバッグの命令口・ゲームの名簿・flow の記録・ヒッチの見張り・Doc の保存検知・
// F8 の注釈の書き出し・環境変数の表）を、ループが呼ぶフックの組（Hooks）にまとめる。App.DevTools の中身。
// ループは道具のモジュールを直に呼ばず、Hooks の関数だけを呼ぶ。道具を持たない入口（none）は何もしない関数を渡す。
// WhyNot: ループから道具の関数を直に呼ばない — 道具を持たない入口（ブラウザ版）からも呼び出しが届き、
//   TeaVM が道具のコード（HTTP のサーバ・ファイル・プロセス）まで読んで落ちる。値の中の関数なら、作らない入口からは届かない。
// ゲームからは呼ばない（App の中身。ゲームの src・test で App.Internal. を書くと lint が止める）。
pub mod App.Internal.DevTools {
    import java.io.File
    import java.lang.System
    import java.lang.Throwable

    /// 道具がコマをまたいで持ち回す状態（ループの LoopState#tools の 1 つの欄）。中身は StateRec。
    // WhyNot: record の型エイリアスのまま渡さない — Hooks の欄ごとに中身が展開され、Hooks と LoopState を受ける Runner の def の Monomorph が重くなる。
    pub type alias State = ToolsOf

    enum ToolsOf(StateRec)

    def recOf(st: State): StateRec = match st { case ToolsOf.ToolsOf(r) => r }

    /// 入力の台本（FLIX_GE_INPUT_SCRIPT を読んだ時だけ Some）。
    pub def playbackOf(st: State): Option[App.Internal.InputScript.Playback] = recOf(st)#script

    /// 非表示の自動実行では、確認ダイアログに答える人がいない。通常の窓や手動の非表示起動では確認を残す。
    pub def managedHidden(env: Map[String, String]): Bool =
        Map.memberOf("FLIX_GE_HIDDEN", env) and Flow.Cli.getEnvOr(env, "FGE_WINDOW_CONTROL", "") != ""

    pub def skipClosePrompt(st: State): Bool = recOf(st)#skipClosePrompt

    /// 親のプロセスが stop のファイルで終了を求めているか（人が押した閉じるボタンと見分ける）。
    pub def isStopRequested(st: State): Bool \ IO = (recOf(st)#stopRequested)()

    /// 終了の信号（Ctrl-C・kill）を受けたか。書くのは LwjglLayer.Internal.WindowControl。
    pub def isSignaled(): Bool \ IO = System.getProperty("fge.window.signaled", "") != ""

    /// 監視のフォルダ dir（FGE_WINDOW_CONTROL）に stop が置かれたか、終了の信号を受けたかを見る関数（dir が絶対パスでなければ信号だけを見る）。
    // WhyNot: Runner からこの def を直に呼ばない — ブラウザ版から java.io.File まで届き、TeaVM が落ちる。
    pub def stopRequestedOf(dir: String): Unit -> Bool \ IO =
        () -> isSignaled() or ((new File(dir)).isAbsolute() and (new File(dir, "stop")).isFile())

    pub type alias StateRec = {
        skipClosePrompt = Bool,
        stopRequested = Unit -> Bool \ IO,                 // 親のプロセスが終了を求めているか
        bridge = Option[App.RemoteDebug.Bridge],          // リモートデバッグの命令口（DEBUG の起動で DEBUG_HTTP_PORT か空いたポートがある時だけ）
        remoteHold = Bool,                                 // 命令口が止める主導権を持っているか（真の間 F8 は効かない。/resume で戻す）
        ducked = Set[String],                              // POST /duck で 0 へ下げているバス（空 = 下げていない）。World に持たない
        recorder = Option[Flow.Record.Recorder],           // 遊んだ記録（DEBUG の起動・FLOW_RECORD=0 で止まる）。None = 書かない
        hitches = Option[App.Internal.Hitch.HitchWatch],   // ヒッチの記録（DEBUG の起動だけ）。None = 見張らない
        watch = WatchState,                                // watchFile の保存検知（前のポーリングからの秒と、前に見えた更新時刻）
        script = Option[App.Internal.InputScript.Playback], // 入力の台本（FLIX_GE_INPUT_SCRIPT）。None = 実機の入力のまま
        frames = Int64,                                     // telemetry の組が数えたコマ（ほかの組では 0 のまま）
        last = Option[LastFrame],                           // 最後に診断を受けたコマ（GET /diag の答え。診断を集めない間は None のまま）
        lastTouchPreset = Option[String]                    // 直前にブラウザへ送った VirtualPad プリセット名（変化時のみ通知）
    }

    /// GET /diag が返す、最後に診断を受けたコマ。frame = そのコマの番号。
    // WhyNot: record の型エイリアスのまま StateRec の欄に置かない — 診断は欄の多い record で、StateRec を開く def のどれもが中身を展開し直す。
    enum LastFrame(LastFrameRec)

    type alias LastFrameRec = { frame = Int64, timing = App.Internal.Hitch.FrameTiming, diag = FrameDiagnostics.Diagnostics }

    /// diag を受けたコマなら、それを最後のコマとして控える（診断を集めていないコマは前の値のまま）。
    def withLast(s: StateRec, frame: Int64, timing: App.Internal.Hitch.FrameTiming, diag: Option[FrameDiagnostics.Diagnostics]): StateRec =
        match diag {
            case Some(d) => { last = Some(LastFrame.LastFrame({ frame = frame, timing = timing, diag = d })) | s }
            case None    => s
        }

    /// GET /diag の答え（JSON 1 行）。frame = 控えたコマの番号・diag = FrameDiagnostics.toJson・timing = ms。
    /// 止めている間と POST /step で進めたコマは endFrame が呼ばれないので、答えは止める前のコマの値。
    def diagText(st: State): String = match recOf(st)#last {
        case None                          => FrameDiagnostics.jsonObject(("error", FrameDiagnostics.jsonString("no frame diagnosed yet")) :: Nil)
        case Some(LastFrame.LastFrame(r)) =>
            let t = r#timing;
            FrameDiagnostics.jsonObject(("frame", Int64.toString(r#frame)) :: ("diag", FrameDiagnostics.toJson(r#diag)) ::
                ("timing", FrameDiagnostics.jsonObject(("updateMs", "${nsToMs(t#updateNs)}") ::
                    ("buildMs", "${nsToMs(App.HitchDetector.buildNsOf(t#renderNs, r#diag))}") ::
                    ("submitMs", "${nsToMs(r#diag#submitNs)}") :: ("swapMs", "${nsToMs(r#diag#swapNs)}") ::
                    ("renderMs", "${nsToMs(t#renderNs)}") :: Nil)) :: Nil)
    }

    def isDiagRequest(raw: String): Bool =
        let request = App.RemoteDebug.parseRequest(raw);
        request#method == "GET" and request#path == "/diag"

    /// 頁が置いた要求 raw が GET /diag なら、答えを port の reply へ返して真（RemoteDebug の handleRemote には渡さない）。
    // WhyNot: handleRemote の中で捌かない — handleRemote は道具の State を受けず、最後のコマの診断を持たない。
    pub def answerDiag(port: TelemetryPort, st: State, raw: String): Bool \ IO =
        if (isDiagRequest(raw)) { (port#reply)(diagText(st)); true } else false

    /// 起動の World と、通った始まり（名前と書いた引数。登録簿が無ければ None）。
    pub type alias Booted[w] = Result[String, (w, Option[(String, Map[String, String])])]

    /// 起動で頼む始まり。Ok(None) は先頭の始まり、Ok(Some((名前, 引数))) はその始まり、Err は頼みを読めなかった訳。
    // WhyNot: START の行の文字列で渡さない — 行は空白で引数を切るので、空白や改行の入った値（ブラウザ版の URL の直しの文）が壊れる。
    pub type alias StartRequest = Result[String, Option[(String, Map[String, String])]]

    /// 命令口の 1 件を捌くのに要る、ループの今の状態。
    pub type alias RemoteInput[w] = {
        world = w, anno = Annotate.State, history = List[w], rewind = App.Internal.RewindHistory.Tape[w], stepState = App.StepState,
        design = Vec2.Vec2, warnOnce = WarnSink.WarnSink, painted = App.Internal.Paint.Painted
    }

    /// 命令口の 1 件を捌いた後の進み方。
    pub enum RemoteOutcome[w] {
        /// POST /perf: ウィンドウへ塗っただけ（World は変えない）
        case Painted(App.Internal.Paint.Painted)
        /// POST /perf?halt=1: 塗った後で、流した World の列を止めた画面へ渡す（塗った描き方の覚えも持ち越す）
        case PaintedThenJumped(App.Internal.Paint.Painted, { world = w, anno = Annotate.State, history = List[w], rewind = App.Internal.RewindHistory.Tape[w], stepState = App.StepState, tools = State })
        /// ほかの命令: World・止めた状態・履歴・時計の持ち越しと、道具の状態を差し替える（跳んだフレーム）
        case Jumped({ world = w, anno = Annotate.State, history = List[w], rewind = App.Internal.RewindHistory.Tape[w], stepState = App.StepState, tools = State })
    }

    /// ループが呼ぶフックの組。ef はアプリの系の effect、efTools は道具が加える effect（F8 の注釈の書き出し）。
    /// open の boot は、頼む始まりと「Doc を読み直すか」から起動の World を組む関数（Runner.bootFrom）。
    // WhyNot: record の型エイリアスのまま Runner へ渡さない — 欄の関数の型が Runner の def の式ごとに展開され、Monomorph が重くなる。呼ぶのは hook* の def から。
    pub type alias Hooks[w: Type, ef: Eff, efTools: Eff] = HooksOf[w, ef, efTools]

    pub enum HooksOf[w: Type, ef: Eff, efTools: Eff](HooksRec[w, ef, efTools])

    /// Hooks の中身を組む（none・browserWith・desktopOf の欄はこの形）。
    pub def hooksOf(h: HooksRec[w, ef, efTools]): Hooks[w, ef, efTools] = HooksOf.HooksOf(h)

    /// Hooks の中身。
    pub def hooksRec(h: Hooks[w, ef, efTools]): HooksRec[w, ef, efTools] = match h { case HooksOf.HooksOf(r) => r }

    pub def hookOpen(h: Hooks[w, ef, efTools], boot: (StartRequest, Bool) -> Booted[w] \ ef + Fs.FileRead): (Booted[w], State) \ ef + Fs.FileRead + IO = (hooksRec(h)#open)(boot)
    pub def hookStart(h: Hooks[w, ef, efTools], st: State): State \ Platform.Diagnostics + IO = (hooksRec(h)#start)(st)
    pub def hookClose(h: Hooks[w, ef, efTools], st: State, last: Option[w]): Unit \ IO = (hooksRec(h)#close)(st, last)
    pub def hookHoldsControl(h: Hooks[w, ef, efTools], st: State): Bool = (hooksRec(h)#holdsControl)(st)
    pub def hookDucked(h: Hooks[w, ef, efTools], st: State): Set[String] = (hooksRec(h)#ducked)(st)
    pub def hookWantsDiagnostics(h: Hooks[w, ef, efTools], st: State): Bool = (hooksRec(h)#wantsDiagnostics)(st)
    pub def hookPollRemote(h: Hooks[w, ef, efTools], input: RemoteInput[w], st: State): Option[RemoteOutcome[w]] \ Platform.Window + Platform.Rendering + RenderTarget.Target + Platform.Diagnostics + Fs.FileRead + IO = (hooksRec(h)#pollRemote)(input, st)
    pub def hookRecordJump(h: Hooks[w, ef, efTools], text: Option[String], world: w, st: State): Unit \ IO = (hooksRec(h)#recordJump)(text, world, st)
    pub def hookBeginFrame(h: Hooks[w, ef, efTools], dt: Float64, world: w, st: State): (w, State, Bool) \ Fs.FileRead + IO = (hooksRec(h)#beginFrame)(dt, world, st)
    pub def hookRunReload(h: Hooks[w, ef, efTools], st: State, target: String, f: Unit -> w \ Fs.FileRead): w \ Fs.FileRead + IO = (hooksRec(h)#runReload)(st, target, f)
    pub def hookRecordFrame(h: Hooks[w, ef, efTools], st: State, frame: App.Frame, world: w): Unit \ IO = (hooksRec(h)#recordFrame)(st, frame, world)
    pub def hookEndFrame(h: Hooks[w, ef, efTools], st: State, timing: App.Internal.Hitch.FrameTiming, diag: Option[FrameDiagnostics.Diagnostics], world: w): State \ IO = (hooksRec(h)#endFrame)(st, timing, diag, world)
    pub def hookSaveAnnotation(h: Hooks[w, ef, efTools]): GameEngine.AnnotationRequest -> Option[String] \ efTools = hooksRec(h)#saveAnnotation
    pub def hookCopyRecordInto(h: Hooks[w, ef, efTools], st: State, dir: String, back: Int32): Unit \ IO = (hooksRec(h)#copyRecordInto)(st, dir, back)

    pub type alias HooksRec[w: Type, ef: Eff, efTools: Eff] = {
        open =((StartRequest, Bool) -> Booted[w] \ ef + Fs.FileRead) -> (Booted[w], State) \ ef + Fs.FileRead + IO,  // 起動の World を組み、記録と命令口を開く
        start = State -> State \ Platform.Diagnostics + IO,                          // 最初のコマの前（窓の宣言を当てた後）: 保存検知とヒッチの見張りを始める
        close = (State, Option[w]) -> Unit \ IO,                                     // ループを抜けた後: 命令口を止め、最後の World（起動できなければ None）の確かめを書いて記録を閉じる
        ducked = State -> Set[String],                                               // 外の道具が音を出す間、0 へ下げるバス（POST /duck）
        holdsControl = State -> Bool,                                                // 命令口が止める主導権を持っているか（真の間 F8 は効かない）
        wantsDiagnostics = State -> Bool,                                            // 描く側の診断をコマごとに引き取るか（ヒッチの見張り）
        pollRemote = (RemoteInput[w], State) -> Option[RemoteOutcome[w]] \ Platform.Window + Platform.Rendering + RenderTarget.Target + Platform.Diagnostics + Fs.FileRead + IO,  // 命令口に届いた 1 件を捌く（無ければ None）
        recordJump = (Option[String], w, State) -> Unit \ IO,                        // 跳んだフレーム（巻き戻し・閉じる要求）を記録に書く
        beginFrame = (Float64, w, State) -> (w, State, Bool) \ Fs.FileRead + IO,     // 進める前: 記録の外の変化を見て、保存された Doc を読み直す（第 3 要素 = 読み直したか）
        runReload = (State, String, Unit -> w \ Fs.FileRead) -> w \ Fs.FileRead + IO,  // 読み直し 1 回を流し、記録しているなら読んだ中身つきで書く（第 2 引数は読み直しの元の名前）
        recordFrame = (State, App.Frame, w) -> Unit \ IO,                            // 進めたコマを記録に書く
        endFrame = (State, App.Internal.Hitch.FrameTiming, Option[FrameDiagnostics.Diagnostics], w) -> State \ IO,  // 描いた後: ヒッチの見張りへコマを渡す
        saveAnnotation = GameEngine.AnnotationRequest -> Option[String] \ efTools,  // F8 の矩形の注釈を書き出す（書いたフォルダ。持たない道具は None）
        copyRecordInto = (State, String, Int32) -> Unit \ IO                         // F8 のチケットのフォルダへ記録の写しを入れる（第 3 引数は表示中の瞬間までの戻りコマ数）
    }

    /// watchFile がフレームをまたいで持ち回す状態（前回ポーリングからの経過秒と、
    /// 前回見えた各パスの更新時刻）。監視しないゲームでは常に初期値のまま動かない。
    pub type alias WatchState = { sincePoll = Float64, mtimes = Map[String, Int64] }

    /// 何も開いていない道具の状態。
    def emptyState(): State =
        ToolsOf.ToolsOf({ skipClosePrompt = false, stopRequested = () -> false, bridge = None, remoteHold = false, ducked = Set#{}, recorder = None, hitches = None, watch = freshWatchState(), script = None, frames = 0i64, last = None, lastTouchPreset = None })

    // ── 道具なし ──

    /// 道具を持たないフックの組（bench・配る版）。起動の World は環境変数を読まずに組み、ほかは何もしない。
    pub def none(): Hooks[w, ef, {}] = hooksOf(noneRec())

    def noneRec(): HooksRec[w, ef, {}] = {
        open           = openNone,
        start          = st -> checked_ecast(st),
        close          = (_, _) -> checked_ecast(()),
        holdsControl   = _ -> false,
        ducked         = _ -> Set#{},
        wantsDiagnostics = _ -> false,
        pollRemote     = (_, _) -> checked_ecast(None),
        recordJump     = (_, _, _) -> checked_ecast(()),
        beginFrame     = (_, world, st) -> checked_ecast((world, st, false)),
        runReload      = (_, _, f) -> checked_ecast(f()),
        recordFrame    = (_, _, _) -> checked_ecast(()),
        endFrame       = (st, _, _, _) -> checked_ecast(st),
        saveAnnotation = _ -> None,
        copyRecordInto = (_, _, _) -> checked_ecast(())
    }

    def openNone(boot: (StartRequest, Bool) -> Booted[w] \ ef + Fs.FileRead): (Booted[w], State) \ ef + Fs.FileRead + IO =
        checked_ecast((boot(Ok(None), false), emptyState()))

    // ── ブラウザ版 ──

    /// ブラウザ版のフックの組。start は URL のクエリから組んだ始まり（None なら先頭の始まり）。ほかは道具なしと同じ。
    pub def browserOf(start: Option[(String, Map[String, String])]): Hooks[w, ef, {}] =
        browserWith(start, line -> System.err.println(line))

    /// browserOf の、始まりを組めなかった時の 1 行の出し先を渡す形（TeaVM では System.err が console.error に届く）。
    pub def browserWith(start: Option[(String, Map[String, String])], warn: String -> Unit \ IO): Hooks[w, ef, {}] =
        hooksOf({ open = boot -> openBrowser(start, warn, boot) | noneRec() })

    /// ブラウザ版のフックの組に、VirtualPad プリセット切替（変化時のみ JS 呼び出し）を足した物。
    pub def browserWithTouch(app: App[w, {}], start: Option[(String, Map[String, String])], setPreset: String -> Unit \ IO): Hooks[w, {}, {}] =
        let presetOf = App.Internal.RecFields.toolsOf(App.rec(app))#touchPresetOf;
        hooksOf({ endFrame = (st, _, _, world) -> ToolsOf.ToolsOf(syncTouchPreset(presetOf, setPreset, world, recOf(st)))
                  | hooksRec(browserOf(start)) })

    def syncTouchPreset(presetOf: Option[w -> String], setPreset: String -> Unit \ IO, world: w, s: StateRec): StateRec \ IO =
        match presetOf {
            case None => s
            case Some(f) =>
                let name = f(world);
                if (s#lastTouchPreset == Some(name)) s
                else { setPreset(name); { lastTouchPreset = Some(name) | s } }
        }

    // ── ブラウザ版 + telemetry ──

    /// telemetry の組が頁（fge-telemetry.js）と受け渡す口。due は前から 1 秒たったか（頁の時計）・send は 1 秒ごとの要約の JSON の字・
    /// take は頁が受けた RemoteDebug の要求の字を 1 件（無ければ None）・reply はその応答の字（頁が結果の行にして機械へ返す）。
    pub type alias TelemetryPort = {
        due = Unit -> Bool \ IO,
        send = String -> Unit \ IO,
        take = Unit -> Option[String] \ IO,
        reply = String -> Unit \ IO
    }

    /// measure の間だけ描き手の診断を切る・戻す合図（頁が要求の列へ置く。RemoteDebug の字ではない）。
    pub def diagnosticsOffRequest(): String = "FGE diagnostics off"
    pub def diagnosticsOnRequest(): String = "FGE diagnostics on"

    /// ブラウザ版のフックの組に、遊んでいる頁へ 1 秒ごとの要約と、頁が受けた RemoteDebug の要求の実行を足した物。
    /// 出す版の入口（WebLayer.devTools）からは届かない。作るのは bin/fge export-web --telemetry の書き出しだけ。
    // WhyNot: 診断を「sample のコマだけ」入れない — wantsDiagnostics はコマの頭で読む純粋な関数で、Platform.Diagnostics を持つのは start と pollRemote だけ。
    //   測る間だけ切る道（pollRemote）で足りる。
    pub def telemetryOf(app: App[w, {}], start: Option[(String, Map[String, String])], port: TelemetryPort): Hooks[w, {}, {}] =
        telemetryOfWithTouch(app, start, port, _ -> ())

    /// telemetryOf に VirtualPad プリセット切替を足した物。
    pub def telemetryOfWithTouch(app: App[w, {}], start: Option[(String, Map[String, String])], port: TelemetryPort, setPreset: String -> Unit \ IO): Hooks[w, {}, {}] =
        let tools = App.Internal.RecFields.toolsOf(App.rec(app));
        let line = tools#statusLine;
        let presetOf = tools#touchPresetOf;
        hooksOf({ start = st -> { Platform.Diagnostics.setDiagnosticsEnabled(true); st },
                  wantsDiagnostics = _ -> true,
                  holdsControl = st -> recOf(st)#remoteHold,
                  ducked = st -> recOf(st)#ducked,
                  pollRemote = (input, st) -> checked_ecast(pollPage(app, port, input, st)),
                  endFrame = (st, timing, diag, world) -> telemetryFrame(port, line, presetOf, setPreset, timing, diag, world, st)
                  | hooksRec(browserOf(start)) })

    /// 頁が置いた要求 1 件を捌く。RemoteDebug の字（"POST /flow\n…"・"GET /state"）はデスクトップの命令口と同じ
    /// App.RemoteDebug.handleRemote で捌いて応答を port の reply へ返し、診断の切り替えは World に触れずに済ます。
    def pollPage(app: App[w, {}], port: TelemetryPort, input: RemoteInput[w], st: State):
            Option[RemoteOutcome[w]] \ Platform.Window + Platform.GpuResources + Platform.Diagnostics + Fs.FileRead + IO =
        match (port#take)() {
            case None      => None
            case Some(raw) =>
                if (raw == diagnosticsOffRequest()) { Platform.Diagnostics.setDiagnosticsEnabled(false); None }
                else if (raw == diagnosticsOnRequest()) { Platform.Diagnostics.setDiagnosticsEnabled(true); None }
                else if (answerDiag(port, st, raw)) None
                else {
                    let next = App.RemoteDebug.handleRemote(app, port#reply, raw,
                        { world = input#world, anno = input#anno, history = input#history, rewind = input#rewind, hold = recOf(st)#remoteHold,
                          ducked = recOf(st)#ducked, stepState = input#stepState, record = Nil });
                    Some(RemoteOutcome.Jumped({ world = next#world, anno = next#anno, history = next#history, rewind = next#rewind, stepState = next#stepState,
                                               tools = ToolsOf.ToolsOf({ remoteHold = next#hold, ducked = next#ducked | recOf(st) }) }))
                }
        }

    /// 描いた後: コマを数え、1 秒に 1 回だけ F3 の数と World の 1 行（App.withStatusLine）を JSON の字で頁へ渡す。
    // WhyNot: 毎コマ字を組まない — F3 の字の組み立てが 1 コマの重さに乗る。頁の時計で 1 秒に 1 回だけ。
    def telemetryFrame(port: TelemetryPort, line: Option[w -> String], presetOf: Option[w -> String], setPreset: String -> Unit \ IO,
                       timing: App.Internal.Hitch.FrameTiming, diag: Option[FrameDiagnostics.Diagnostics], world: w, st: State): State \ IO =
        App.RemoteDebug.noteFrameCost((timing#updateNs + timing#renderNs) / 1000000i64);
        let s = syncTouchPreset(presetOf, setPreset, world, recOf(st));
        let n = s#frames + 1i64;
        if ((port#due)()) {
            let d = Option.getWithDefault(FrameDiagnostics.empty(), diag);
            let c = d#scene3dCounts;
            let status = match line { case Some(f) => f(world) case None => "" };
            let lines = FrameDiagnostics.summaryLines(d) |> List.map(l -> "\"${jsonText(l)}\"") |> String.intercalate(",");
            (port#send)("{\"frame\":${n},\"updateMs\":${nsToMs(timing#updateNs)},\"renderMs\":${nsToMs(timing#renderNs)},"
              + "\"buildMs\":${nsToMs(App.HitchDetector.buildNsOf(timing#renderNs, d))},\"diag\":${FrameDiagnostics.toJson(d)},"
              + "\"status\":\"${jsonText(status)}\",\"submitMs\":${nsToMs(d#submitNs)},\"swapMs\":${nsToMs(d#swapNs)},"
              + "\"draw2d\":${d#draw2dCounts#drawCalls},\"drawItems\":${d#drawItems},\"liveShaders\":${d#liveShaders},"
              + "\"inst3d\":${c#instances},\"drawn3d\":${c#drawn},\"calls3d\":${c#drawCalls},"
              + "\"droppedLights\":${c#droppedPointLights + c#droppedSpotLights},\"f3\":[${lines}]}")
        } else ();
        ToolsOf.ToolsOf({ frames = n | withLast(s, n, timing, diag) })

    def nsToMs(ns: Int64): Float64 = Float64.floor(Int64.toFloat64(ns) / 10000.0) / 100.0

    /// JSON の字の中へ入れられない文字（" と \ と改行）を逃がす。
    def jsonText(s: String): String =
        s |> String.replace(src = "\\", dst = "\\\\") |> String.replace(src = "\"", dst = "\\\"") |> String.replace(src = "\n", dst = " ")

    /// 頼まれた始まりで起動の World を組み、組めなければ warn に訳を出して先頭の始まりで組み直す。
    // WhyNot: 組めない時に止めない — 遊ぶ人が URL を書き換えただけで黒い画面になる。デスクトップの START と違い、直すのは作った人でない。
    def openBrowser(start: Option[(String, Map[String, String])], warn: String -> Unit \ IO,
                    boot: (StartRequest, Bool) -> Booted[w] \ ef + Fs.FileRead): (Booted[w], State) \ ef + Fs.FileRead + IO =
        let booted = match start {
            case None    => boot(Ok(None), false)
            case Some(_) => orFirstStart(boot(Ok(start), false), warn, boot)
        };
        (booted, emptyState())

    def orFirstStart(asked: Booted[w], warn: String -> Unit \ IO, boot: (StartRequest, Bool) -> Booted[w] \ ef + Fs.FileRead): Booted[w] \ ef + Fs.FileRead + IO =
        match asked {
            case Ok(booted) => Ok(booted)
            case Err(why)   =>
                warn("[App] " ++ Log.fellBackLine("start", "URL のクエリの始まり", "先頭の始まり", why));
                boot(Ok(None), false)
        }

    // ── デスクトップの道具 ──

    /// 環境変数の表の START（`名前 key=value…`）を読んだ始まり。空なら先頭の始まり。訳には START を付けない。
    pub def startOfEnv(env: Map[String, String]): StartRequest =
        let line = String.trim(Map.getWithDefault("START", "", env));
        if (String.isEmpty(line)) Ok(None) else App.parseStartLine(line) |> Result.map(Some)

    /// 環境変数の表の START で boot を呼ぶ関数（引数は Doc を読み直すか）。誤りの訳の頭に START: を付ける。
    pub def bootOfEnv(env: Map[String, String], boot: (StartRequest, Bool) -> Booted[w] \ ef, reread: Bool): Booted[w] \ ef =
        boot(startOfEnv(env), reread) |> Result.mapErr(why -> "START: ${why}")

    /// デスクトップの道具のフックの組を、App を受けて作る関数。env は入口の頭で読んだ環境変数の表、
    /// captured は App を組む間に読んだファイルの中身（控えていなければ None。flow の記録の start の行に載せる）。
    pub def desktopOf(env: Map[String, String], captured: Option[Map[String, Flow.File]], app: App[w, {}]): Hooks[w, {}, Platform.Annotation] = hooksOf({
        open           = boot -> openDesktop(env, captured, app, boot),
        start          = st -> startDesktop(app, st),
        close          = (st, last) -> closeDesktop(app, st, last),
        holdsControl   = st -> recOf(st)#remoteHold,
        ducked         = st -> recOf(st)#ducked,
        wantsDiagnostics = st -> Option.nonEmpty(recOf(st)#hitches),
        pollRemote     = (input, st) -> pollRemote(app, input, st),
        recordJump     = (text, world, st) -> recordJump(app, recOf(st)#recorder, text, world),
        beginFrame     = (dt, world, st) -> beginFrame(app, dt, world, st),
        runReload      = (st, target, f) -> recordedReload(recOf(st)#recorder, target, f),
        recordFrame    = (st, frame, world) -> recordFrame(app, st, frame, world),
        endFrame       = (st, timing, diag, world) -> endDesktop(app, st, timing, diag, world),
        saveAnnotation = req -> Platform.Annotation.saveAnnotation(req),
        copyRecordInto = copyRecordInto
    })

    /// 描いた後: ヒッチの見張りへコマを渡す。
    def endDesktop(app: App[w, {}], st: State, timing: App.Internal.Hitch.FrameTiming, diag: Option[FrameDiagnostics.Diagnostics], world: w): State \ IO =
        App.RemoteDebug.noteFrameCost((timing#updateNs + timing#renderNs) / 1000000i64);
        let s = recOf(st);
        ToolsOf.ToolsOf({ hitches = App.Internal.Hitch.watchHitches(app, s#hitches, s#recorder, timing, diag, world) | withLast(s, timing#frame, timing, diag) })

    type alias DesktopEnv = Map[String, String]

    /// 記録を開き（DEBUG で FLOW_RECORD が 0 でない時）、起動の World を組み、通ったら記録の頭を書いて命令口を開く。
    /// FLIX_GE_INPUT_SCRIPT があれば台本を読む（読めなければ起動の誤りにする — 台本のつもりで実機の入力のまま走ると、門が何も確かめずに通る）。
    def openDesktop(env: DesktopEnv, captured: Option[Map[String, Flow.File]], app: App[w, {}],
                    boot: (StartRequest, Bool) -> Booted[w] \ Fs.FileRead): (Booted[w], State) \ Fs.FileRead + IO =
        let bootStart = bootOfEnv(env, boot);
        match scriptOf(env) {
            case Err(why)   => (Err("FLIX_GE_INPUT_SCRIPT: ${why}"), emptyState())
            case Ok(script) =>
                let (booted, opened) = openRecorded(env, captured, app, bootStart);
                (booted, ToolsOf.ToolsOf({ script = script, skipClosePrompt = managedHidden(env), stopRequested = stopRequestedOf(Flow.Cli.getEnvOr(env, "FGE_WINDOW_CONTROL", "")) | recOf(opened) }))
        }

    /// 入力の台本（FLIX_GE_INPUT_SCRIPT が空なら None）。
    def scriptOf(env: DesktopEnv): Result[String, Option[App.Internal.InputScript.Playback]] \ Fs.FileRead + IO =
        match Flow.Cli.getEnvOr(env, "FLIX_GE_INPUT_SCRIPT", "") {
            case ""   => Ok(None)
            case path => App.Internal.InputScript.load(path) |> Result.map(Some)
        }

    def openRecorded(env: DesktopEnv, captured: Option[Map[String, Flow.File]], app: App[w, {}],
                     boot: Bool -> Booted[w] \ Fs.FileRead): (Booted[w], State) \ Fs.FileRead + IO =
        let r = App.rec(app);
        let recorder = if (r#debug) Flow.Record.pathOf(env) |> Option.flatMap(Flow.Record.open) else None;
        // 記録するなら、起動の World を組む間に読んだ中身も拾い、start の行に載せる（再生が同じ Doc で始まる）。
        let (booted, files) = match recorder {
            case Some(_) => buildBootRecord(app, captured, boot)
            case None    => (boot(false), Map.empty())
        };
        let opened = ToolsOf.ToolsOf({ recorder = recorder | recOf(emptyState()) });
        match booted {
            case Err(_) => (booted, opened)
            case Ok((world0, started)) =>
                Option.forEach(recording -> writeStart(app, recording, started, files, world0), recorder);
                let bridge = if (App.canDebug(r)) Option.map(port -> App.RemoteDebug.start(port, App.Internal.RecFields.toolsOf(r)#remoteRender),
                                                              App.RemoteDebug.portToOpenOf(env))
                             else None;
                (booted, ToolsOf.ToolsOf({ bridge = bridge | recOf(opened) }))
        }

    /// 保存検知の起動時点の更新時刻と、ヒッチの見張りを用意する。
    def startDesktop(app: App[w, {}], st: State): State \ Platform.Diagnostics + IO =
        let r = App.rec(app);
        // 起動時点の更新時刻を「発火なしで」用意しておく — 用意しないと最初のポーリングが
        // 全パスを新規出現と見なし、init 直後にもう一度リロードが走ってしまう。
        let watch0 = if (r#debug and not List.isEmpty(App.Internal.RecFields.simOf(r)#watch))
                         { sincePoll = 0.0, mtimes = statMtimes(List.map(fst, App.Internal.RecFields.simOf(r)#watch)) }
                     else freshWatchState();
        let hitches = if (App.canDebug(r)) Some(App.Internal.Hitch.startHitchWatch()) else None;
        ToolsOf.ToolsOf({ watch = watch0, hitches = hitches | recOf(st) })

    /// 記録の頭に、通った始まりと起動の World の指紋を書く。
    def writeStart(app: App[w, {}], recording: Flow.Record.Recorder, started: Option[(String, Map[String, String])],
                   files: Map[String, Flow.File], world0: w): Unit \ IO =
        let fingerprint = fingerprintText(App.rec(app), world0);
        match started {
            case Some((name, args)) =>
                Flow.Record.started(recording, Flow.Record.startLine(name, args, files));
                Option.forEach(Flow.Record.expectStart(recording), fingerprint)
            case None => Flow.Record.line(recording, "# App.withStarts が無いので、再生は flow の既定の World（init）から")
        };
        Flow.Record.resetFingerprint(recording, fingerprint)

    /// 命令口を止め、最後の World の確かめ（指紋と World 全体の要約）を書いて記録を閉じる。
    def closeDesktop(app: App[w, {}], st: State, last: Option[w]): Unit \ IO =
        Option.forEach(App.RemoteDebug.shutdown, recOf(st)#bridge);
        Option.forEach(recorder -> {
            Option.forEach(world -> {
                let started = System.nanoTime();
                // WhyNot: 要約で落ちても記録を閉じずに抜けない — 書きためた記録の最後（最後のフレームの行）まで消える。
                try {
                    Flow.Record.finish(recorder, fingerprintText(App.rec(app), world), App.summaryWorldOf(app, world));
                    System.err.println("[App] 記録の最後に World 全体の要約を書いた（${Int64.toString((System.nanoTime() - started) / 1000000i64)} ms）")
                } catch {
                    case e: Throwable => Flow.Record.line(recorder, "# world 全体の要約を取れなかった: ${e.getClass().getName()}")
                }
            }, last);
            Flow.Record.close(recorder)
        }, recOf(st)#recorder)

    /// 記録する起動の World と、start の行に載せるファイルの中身。
    /// captured（App を組む間に読んだ物）があり、読み直しが読むパスも分かる時は Doc を読み直さず、
    /// captured と起動の World を組む間に読んだ物に、読み直しのパスのうち未だ無い物を読んで足す（同じパスは captured を使う）。
    /// それ以外は Doc を読み直して（boot(true)）拾う。
    pub def buildBootRecord(app: App[w, {}], captured: Option[Map[String, Flow.File]], boot: Bool -> Booted[w] \ Fs.FileRead):
            (Booted[w], Map[String, Flow.File]) \ Fs.FileRead =
        match (captured, App.Internal.RecFields.simOf(App.rec(app))#reloadPaths) {
            case (Some(loaded), Some(paths)) =>
                let (booted, bootRead) = Flow.Record.captureReads(() -> boot(false));
                let known = Map.unionWith((first, _) -> first, loaded, bootRead);
                let missing = paths |> List.filter(path -> not Map.memberOf(path, known));
                let (_, extra) = Flow.Record.captureReads(() -> List.forEach(path -> discard Fs.FileRead.read(path), missing));
                (booted, Map.unionWith((first, _) -> first, known, extra))
            case _ => Flow.Record.captureReads(() -> boot(true))
        }

    /// 命令口に届いた 1 件を捌く。POST /perf はウィンドウへ塗る（World は変えない）。ほかは RemoteDebug が捌き、
    /// World を差し替えた分を記録に書く。
    def pollRemote(app: App[w, {}], input: RemoteInput[w], st: State): Option[RemoteOutcome[w]] \ Platform.Window + Platform.Rendering + RenderTarget.Target + Platform.Diagnostics + Fs.FileRead + IO =
        match recOf(st)#bridge {
            case None    => None
            case Some(b) => App.RemoteDebug.pollRequest(b) |> Option.map(raw -> answerRemote(app, b, raw, input, st))
        }

    def answerRemote(app: App[w, {}], b: App.RemoteDebug.Bridge, raw: String, input: RemoteInput[w], st: State): RemoteOutcome[w] \ Platform.Window + Platform.Rendering + RenderTarget.Target + Platform.Diagnostics + Fs.FileRead + IO =
        if (String.startsWith(prefix = "POST /perf", raw))
            perfOutcome(App.Internal.Hitch.perfRun(app, input#warnOnce, input#design, b, App.RemoteDebug.parseRequest(raw), recOf(st)#hitches, input#painted), input, st)
        else if (isDiagRequest(raw)) {
            App.RemoteDebug.respond(diagText(st), b);
            RemoteOutcome.Painted(input#painted)
        } else handled(app, b, raw, input, st)

    /// RemoteDebug が捌く命令 1 件（World を差し替えた分を記録に書く）。
    // WhyNot: answerRemote へ畳み込まない — 命令のルートが増えるたびに答える関数が JVM のメソッドの上限（64KB）を超える。
    def handled(app: App[w, {}], b: App.RemoteDebug.Bridge, raw: String, input: RemoteInput[w], st: State): RemoteOutcome[w] \ Platform.Window + Platform.GpuResources + Fs.FileRead + IO =
        let next = App.RemoteDebug.handleRemoteOnBridge(app, b, raw,
            { world = input#world, anno = input#anno, history = input#history, rewind = input#rewind, hold = recOf(st)#remoteHold,
              ducked = recOf(st)#ducked, stepState = input#stepState, record = Nil });
        recordItems(app, recOf(st)#recorder, next#record, next#world);
        RemoteOutcome.Jumped({ world = next#world, anno = next#anno, history = next#history, rewind = next#rewind, stepState = next#stepState,
                              tools = ToolsOf.ToolsOf({ remoteHold = next#hold, ducked = next#ducked | recOf(st) }) })

    /// /perf の答えから進み方を決める。halt=1 の時だけ、流した World で止めた画面へ入る（重いコマを anno へ持たせ、HTTP 側が止める主導権を持つ）。
    def perfOutcome(perf: (App.Internal.Paint.Painted, Option[{ world = w, stepState = App.StepState, history = List[w], heavy = List[Int32] }]),
                    input: RemoteInput[w], st: State): RemoteOutcome[w] \ Platform.Window =
        let (painted, halt) = perf;
        match halt {
            case None => RemoteOutcome.Painted(painted)
            case Some(h) =>
                if (not input#anno#paused) App.Internal.Output.applyHaltLook(App.CursorLook.haltEnterLook()) else ();
                RemoteOutcome.PaintedThenJumped(painted,
                    { world = h#world, anno = { paused = true, scrub = 0, heavy = h#heavy | input#anno }, history = h#history, rewind = App.Internal.RewindHistory.empty(),
                      stepState = h#stepState, tools = ToolsOf.ToolsOf({ remoteHold = true | recOf(st) }) })
        }

    /// 指紋の元の文字（withFingerprint を繋いだゲームだけ）。
    def fingerprintText(r: App.Rec[w, ef], world: w): Option[String] =
        App.Internal.RecFields.toolsOf(r)#fingerprint |> Option.map(f -> f(world))

    /// 記録に跳んだフレームの行（rewind・close）を書き、その後の World の指紋を覚え直す。
    def recordJump(app: App[w, {}], recorder: Option[Flow.Record.Recorder], text: Option[String], world: w): Unit \ IO =
        match recorder {
            case None => ()
            case Some(recording) =>
                Option.forEach(t -> Flow.Record.line(recording, t), text);
                Flow.Record.resetFingerprint(recording, fingerprintText(App.rec(app), world))
        }

    /// 命令口の答えが返した記録の材料（行と流したフレーム）を書き、その後の World の指紋を覚え直す。
    def recordItems(app: App[w, {}], recorder: Option[Flow.Record.Recorder], items: List[Flow.Record.Item], world: w): Unit \ IO =
        match recorder {
            case None => ()
            case Some(recording) =>
                items |> List.forEach(writeItem(recording));
                Flow.Record.resetFingerprint(recording, fingerprintText(App.rec(app), world))
        }

    /// 命令口が返した記録の材料 1 つを書く。
    def writeItem(recording: Flow.Record.Recorder, item: Flow.Record.Item): Unit \ IO = match item {
        case Flow.Record.Item.Line(text)          => Flow.Record.line(recording, text)
        case Flow.Record.Item.Started(text)       => Flow.Record.started(recording, text)
        case Flow.Record.Item.Played(frame, text) => Flow.Record.frame(recording, frame, text)
    }

    /// 進めたコマを記録に書く。
    def recordFrame(app: App[w, {}], st: State, frame: App.Frame, world: w): Unit \ IO =
        Option.forEach(recorder -> Flow.Record.frame(recorder, frame, fingerprintText(App.rec(app), world)), recOf(st)#recorder)

    /// F8 のチケットへ、記録の写しを入れる（記録していなければ何もしない）。
    def copyRecordInto(st: State, dir: String, back: Int32): Unit \ IO =
        Option.forEach(recorder -> discard Flow.Record.copyInto(recorder, dir, back), recOf(st)#recorder)

    /// 読み直し 1 回を流し、記録しているならその読んだファイルの中身つきで reload の行を書く。
    def recordedReload(recorder: Option[Flow.Record.Recorder], target: String, f: Unit -> w \ Fs.FileRead): w \ {Fs.FileRead, IO} =
        match recorder {
            case None => f()
            case Some(recording) =>
                let (reloaded, files) = Flow.Record.captureReads(f);
                Flow.Record.line(recording, Flow.Record.reloadLine(target, files));
                reloaded
        }

    /// 進める前: 記録の外で World が変わったか（指紋）を見てから、保存された Doc を読み直す。
    def beginFrame(app: App[w, {}], dt: Float64, world: w, st: State): (w, State, Bool) \ {Fs.FileRead, IO} =
        let r = App.rec(app);
        let s = recOf(st);
        Option.forEach(recorder -> Flow.Record.checkExternalChange(recorder, fingerprintText(r, world)), s#recorder);
        let (watched, nextWatch, fired) = applyWatch(r, dt, s#watch, world, s#recorder);
        (watched, ToolsOf.ToolsOf({ watch = nextWatch | s }), fired)

    // ── Doc の保存検知（watchFile） ──

    /// 監視中パスのうち「World を作り直すべき物」を watch の登録順で返す: current で見えて
    /// prev と更新時刻が違うパスと、prev に無く current に現れたパス（新規出現）。
    /// current に無いパス（消えた・読めない）は発火しない — 保存の途中で一瞬読めなくなる
    /// エディタがあるので、見えなくなった事実では作り直さない。
    pub def changedPaths(watch: List[String], prev: Map[String, Int64], current: Map[String, Int64]): List[String] =
        watch |> List.filter(p -> match Map.get(p, current) {
            case None    => false
            case Some(t) => Map.get(p, prev) |> Option.forAll(prevT -> prevT != t)
        })

    /// 監視を持たない・まだ何も見ていない WatchState。
    def freshWatchState(): WatchState =
        { sincePoll = 0.0, mtimes = Map.empty() }

    /// 保存検知のポーリング間隔（秒）。体感の即時性と毎フレーム stat のコストの折り合い。
    def watchPollInterval(): Float64 = 0.5

    /// 監視中パスの更新時刻（epoch ミリ秒）をまとめて読む。読めないパスは黙って除く。
    // Fs.FileTime を launch の効果行に出さないのは、デバッグ専用の内部ポーリングのために
    // 全ゲームの Main へ with 追記を強いないため（ここで IO のハンドラで閉じる）。
    def statMtimes(paths: List[String]): Map[String, Int64] \ IO =
        run {
            run {
                List.foldLeft((acc, p) -> match Fs.ModificationTime.modificationTime(p) {
                    case Ok(t)  => Map.insert(p, t, acc)
                    case Err(_) => acc
                }, Map.empty(), paths)
            } with Fs.ModificationTime.runWithFileTime
        } with Fs.FileTime.runWithIO

    /// 保存検知の 1 フレームぶん: 間隔に達したら更新時刻を読み、変化したパスの関数を
    /// 登録順に適用して World を作り直す（発火は標準エラーへ 1 行知らせる）。
    /// debug 無効・watch 空・間隔未達なら stat を一切しない（フレーム予算ゼロ）。
    /// 第 3 要素は「このフレームでどれかの Doc が読み直されたか」（タイル層の世代を進める合図）。
    def applyWatch(r: App.Rec[w, ef], dt: Float64, state: WatchState, world: w,
                   recorder: Option[Flow.Record.Recorder]): (w, WatchState, Bool) \ {Fs.FileRead, IO} =
        if (not r#debug or List.isEmpty(App.Internal.RecFields.simOf(r)#watch))
            (world, state, false)
        else {
            let waited = state#sincePoll + dt;
            if (waited < watchPollInterval())
                (world, { sincePoll = waited | state }, false)
            else {
                let current = statMtimes(List.map(fst, App.Internal.RecFields.simOf(r)#watch));
                let changed = changedPaths(List.map(fst, App.Internal.RecFields.simOf(r)#watch), state#mtimes, current);
                let next = App.Internal.RecFields.simOf(r)#watch |> List.foldLeft((acc, entry) -> {
                    let (path, f) = entry;
                    if (List.memberOf(path, changed)) {
                        System.err.println("watch reload: ${path}");
                        recordedReload(recorder, path, () -> f(acc))
                    } else acc
                }, world);
                (next, { sincePoll = 0.0, mtimes = current }, not List.isEmpty(changed))
            }
        }
}
