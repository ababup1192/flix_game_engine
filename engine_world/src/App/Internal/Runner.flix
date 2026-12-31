// App.Internal.Runner — 実機のループ: 起動の World を決め、閉じるまで 1 コマずつ回す（入力の取り込み・閉じる要求・リモートデバッグ・F8・Doc の読み直し・進める・鳴らす・描く）。
// ループの状態（LoopState）はここだけが持つ。ゲームからは呼ばない（App の中身。ゲームの src・test で App.Internal. を書くと lint が止める）。
pub mod App.Internal.Runner {
    import java.lang.System
    import java.lang.{Object => JObject}

    /// 起動の World: 登録簿が無ければ init + 起動時の系、あれば頼まれた始まり（Ok(None) なら先頭の始まり）。
    /// 始まりの下地は、reread なら freshWorld（Doc を全部読み直す）、そうでなければ init + 起動時の系。
    /// 返すのは起動の World と、通った始まり（名前と書いた引数。登録簿が無ければ None）。誤りの訳には出どころ（START など）を付けない。
    // WhyNot: 記録しない起動で Doc を読み直さない — main が読んだばかりの物をもう一度読むだけで、重い Doc（3D の形）では起動が秒単位で延びる。
    /// 始まりが描き出しの場面（shot:）なら、DEBUG の起動の時だけ通す。
    def bootFrom(app: App[w, ef], design: Vec2.Vec2, request: App.Internal.DevTools.StartRequest, reread: Bool): App.Internal.DevTools.Booted[w] \ ef + Fs.FileRead =
        let r = App.rec(app);
        let base = () -> if (reread) App.freshWorld(app, design) else App.initialWorld(app, design);
        let first = List.head(App.Internal.RecFields.scenesOf(r)#starts) |> Option.map(start -> (start#name, Map.empty()));
        let wanted = if (List.isEmpty(App.Internal.RecFields.scenesOf(r)#starts) and List.isEmpty(App.Internal.RecFields.scenesOf(r)#shots)) Ok(None)
                     else request |> Result.map(asked -> match asked {
                         case None => first
                         // 登録簿の無いゲームが始まりを頼んでも、今までどおり init から始める（描き出しの場面だけは引く）。
                         case Some((name, args)) => if (List.isEmpty(App.Internal.RecFields.scenesOf(r)#starts) and not App.isShotName(name)) None else Some((name, args))
                     });
        match wanted {
            case Err(why)    => Err(why)
            case Ok(None)    => Ok((App.initialWorld(app, design), None))
            case Ok(Some((name, args))) =>
                if (App.isShotName(name) and not r#debug) Err("描き出しの場面 ${name} は DEBUG の起動だけで開ける（make debug・SHOT=<名前> make run）")
                else App.buildStartOn(app, base(), name, args) |> Result.map(world -> (world, Some((name, args))))
        }

    /// project.json の clearColor を画面の地の色として App に持たせる（後がけの場面の Pass を消す色の既定）。読めなければ黒のまま 1 行言う。
    // WhyNot: backend が読んだ config から取らない — Platform に口が要る（機種ごとの handler を全部触る）。根は "." で、withProject(".") と同じ所を読む。
    def withProjectClear(app: App[w, ef]): App[w, ef] \ Fs.FileRead = match ProjectLoader.loadProject(".") {
        case Ok(loaded) => App.withScreenClear(loaded#config#clearColor, app)
        case Err(why)   => Log.fellBackThen("app", "project.json の clearColor", "黒", why, app)
    }

    /// 開発の道具（hooks）を開いて起動の World を組み、閉じるまでループを回し、道具を閉じる。
    /// downloads = 届いていない後回しの物を待つ時の機種の API（None は待たない: bench）。
    /// report = 最初のコマの前に先に作る間、進み具合（済んだ数, 全部の数）を知らせる関数（起動画面のゲージを動かす。bench は何もしない）。
    pub def runLoop(app0: App[w, ef], hooks: App.Internal.DevTools.Hooks[w, ef, efTools], downloads: Option[LoadProgress.AssetDownloads],
                    report: (Int32, Int32) -> Unit \ efR): Unit \ (ef + efTools + efR + Platform.Services + Fs.FileRead + Fs.FileWrite + IO) =
        // 下ごしらえの間、画面にはバックエンドが最後に出した起動画面（「preparing game...」）が出たまま残る。
        // 長い下ごしらえは、ゲームが LoadProgress.report で区切りを知らせ、バックエンドの handler が起動画面を進める。
        // WhyNot: ここで起動画面を出し直さない — 間引きも中止スイッチも持たない 2 つ目の経路が生まれる。
        let design = Platform.Window.getViewportRect()#size;
        let app = withProjectClear(app0);
        let (booted, opened) = App.Internal.DevTools.hookOpen(hooks, (request, reread) -> bootFrom(app, design, request, reread));
        let (closing, last) = match booted {
            // 知らない始まりの名前で黙って先頭の場面から始めると、別の場面を見て直していることに気づけない。
            case Err(why)  => System.err.println("[App] ${why}"); (opened, None)
            case Ok((world0, started)) =>
                let play = () -> launchFrom(app, hooks, design, world0, isShotStart(started), downloads, report, opened);
                let (tools, world) = match App.Internal.DevTools.playbackOf(opened) {
                    case None         => play()
                    case Some(script) => App.Internal.InputScript.drive(script, play)
                };
                (tools, Some(world))
        };
        App.Internal.DevTools.hookClose(hooks, closing, last)

    /// 描き出しの場面の始まり（App.withShots・START=shot:<名前>）から起動したか。F8 で止めた状態で窓を開ける。
    def isShotStart(started: Option[(String, Map[String, String])]): Bool =
        started |> Option.exists(match (name, _) -> App.isShotName(name))

    /// 起動の World が決まった後の launch（ウィンドウの宣言・診断・ループ）。返すのはループを抜けた時の道具の状態と最後の World。
    /// halted なら F8 で止めた状態から始める（止められる構成の時だけ。canDebug が偽ならふつうに動く）。
    // WhyNot: withPipelinedRendering の App で待たない — 照らす前に次のコマの traceFrame を預けてしまう順で、捨てる道が無い。
    def launchFrom(app: App[w, ef], hooks: App.Internal.DevTools.Hooks[w, ef, efTools], design: Vec2.Vec2, world0: w, halted: Bool,
                   downloads: Option[LoadProgress.AssetDownloads], report: (Int32, Int32) -> Unit \ efR,
                   tools: App.Internal.DevTools.State): (App.Internal.DevTools.State, w) \ (ef + efTools + efR + Platform.Services + Fs.FileRead + Fs.FileWrite + IO) =
        let flags = flagsOf(app, App.Internal.DevTools.skipClosePrompt(tools));
        App.Internal.Paint.prepareUi(app);
        let preloaded = App.Internal.Paint.preloadBoot(App.Internal.Paint.bootPlanOf(app, design, Platform.Window.getDisplay(), world0), report);
        let assets = if (flags#pipelined) None else Option.map(assetWatchOf, downloads);
        // 窓の宣言（withFullscreen）は最初のコマを描く前に当てる（起動した拍からその窓で見せる）。
        applyFullscreenOf(app, world0);
        if (flags#diagnostics) Platform.Diagnostics.setDiagnosticsEnabled(true) else ();
        let started = App.Internal.DevTools.hookStart(hooks, tools);
        let haltedNow = halted and flags#canDebug;
        // F8 を押した時と同じ見た目（タイトルの印と十字のカーソル）を、止めた状態で始める時にも最初のコマの前に当てる。
        if (haltedNow) App.Internal.Output.applyHaltLook(App.CursorLook.haltEnterLook()) else ();
        loop(app, hooks, initialState(app, flags, design, world0, haltedNow, started, assets, preloaded))

    /// ループの最初の状態。キーと同じく、起動時にすでに押されているボタンは一度離すまでエッジにならない。
    /// カーソルの「前の位置」はまだ無い（None）ので、最初のフレームの mouseMoved は false。
    /// 固定ステップの状態（持ち越し秒と未消費エッジ）は空から始める。
    def initialState(app: App[w, ef], flags: Flags, design: Vec2.Vec2, world0: w, haltedNow: Bool, started: App.Internal.DevTools.State,
                     assets: Option[AssetWatch], preloaded: App.Internal.Paint.TileCache): LoopState[w] \ (Platform.Input + IO) =
        { design = design, world = world0, flags = flags, prevKeys = InputEvent.currentKeys(),
          prevMouseButtons = mouseButtonsHeld(),
          prevCursor = None, anno = { paused = haltedNow | Annotate.initial() }, history = Nil,
          rewind = App.Internal.RewindHistory.empty(),
          stepState = App.freshStepState(),
          audio = AudioState.AudioState(Nil, AudioMixer.initial(), { oneShot = Set.empty(), looped = Set.empty() }),
          tileCache = preloaded,
          glyphSeen = None, budgetWarned = false,
          warnOnce = WarnSink.deduplicating(WarnSink.printing()),
          cursorShown = App.CursorLook.State.Stale, captureShown = None,
          thumbKey = App.Internal.Output.initialThumbKey(App.rec(app), world0),
          lastDiagnostics = LastDiagnostics.LastDiagnostics(None),
          outputKeys = App.Internal.Output.keysAfterJump(app, world0, Nil), tools = started,
          assets = assets, loadWait = WaitOf.WaitOf(App.Internal.LoadWait.initial()),
          waitSettings = App.Internal.LoadWait.settingsOf(App.Internal.RecFields.loadingOf(App.rec(app))#loadWaitCancelKeys), publishedWait = None }

    /// ループが読む App の宣言のうち、World の型に依らない物（起動の時に 1 回だけ読む）。
    // WhyNot: コマごとに App.rec(app) の欄を引かない — Rec の型が Runner の def の式ごとに展開され、Monomorph が重くなる。
    type alias Flags = { pipelined = Bool, debug = Bool, diagnostics = Bool, canDebug = Bool, hasCloseRequest = Bool }

    def flagsOf(app: App[w, ef], skipClosePrompt: Bool): Flags =
        let r = App.rec(app);
        { pipelined = r#pipelinedRendering, debug = r#debug, diagnostics = r#diagnostics, canDebug = App.canDebug(r),
          hasCloseRequest = not skipClosePrompt and Option.nonEmpty(App.Internal.RecFields.simOf(r)#closeRequest) }

    /// 鳴らした音の持ち回し（鳴り続けている音の名前・ミキサー・使った音の名前）。
    // WhyNot: LoopState に 3 つの欄で平らに並べない — 中身の型が LoopState を通す def の式ごとに展開され、Monomorph が重くなる。
    enum AudioState(List[String], AudioMixer.State, App.Internal.Output.SoundUses)

    /// 前の Running のフレームで引き取った診断。包む理由は AudioState と同じ。
    enum LastDiagnostics(Option[FrameDiagnostics.Diagnostics])

    def diagnosticsOf(d: LastDiagnostics): Option[FrameDiagnostics.Diagnostics] = match d { case LastDiagnostics.LastDiagnostics(x) => x }

    /// 待ちの状態。包む理由は AudioState と同じ。
    enum WaitOf[w](App.Internal.LoadWait.State[w])

    def waitStateOf(s: WaitOf[w]): App.Internal.LoadWait.State[w] = match s { case WaitOf.WaitOf(x) => x }

    /// loop が次のフレームへ渡し続ける物。app（不変）は入れない — 状態に混ぜると
    /// 「フレームごとに変わりうる物」に見える。
    // 平らな 1 枚にしている。種類ごとに入れ子へ畳むと、更新が
    // { debug = { hold = x | st#debug } | st } になって呼ぶ側が短くならない。
    type alias LoopState[w] = {
        world = w,
        // design px の描き場の寸。起動の時に 1 回だけ読む（Frame#viewport・描く所・止めた画面・/perf が同じ値を使う）。
        // WhyNot: コマごとに Window.getViewportRect を読み直さない — 窓の大きさが変わっても design は変わらず、
        //   読む所ごとに読み方が分かれると、止めた画面だけ違う寸で描く余地が生まれる。
        design = Vec2.Vec2,
        flags = Flags,
        prevKeys = Set[GameEngine.Key], prevMouseButtons = Set[GameEngine.MouseButton], prevCursor = Option[Vec2.Vec2],
        anno = Annotate.State, history = List[w], rewind = App.Internal.RewindHistory.Tape[w],
        stepState = App.StepState, audio = AudioState,
        tileCache = App.Internal.Paint.TileCache, glyphSeen = Option[Int64],
        // 「絵の値段が予算を超えていると 1 回だけ知らせた」印。毎フレーム出すと
        // 遅い画面がさらに遅くなり、ログも読めなくなる。
        budgetWarned = Bool,
        // View の組み立てが既定値で続けたことを 1 回だけ知らせる口（ViewCtx#warnOnce。見た文面はゲームの間ずっと覚える）。
        warnOnce = WarnSink.WarnSink,
        // withCursor の宣言を最後にどう当てたか（止めている拍は Stale にして、動き出した拍に当て直させる）。
        cursorShown = App.CursorLook.State,
        // withMouseCapture の宣言を最後に当てた値（None = まだ当てていない・止めた画面が放した）。
        captureShown = Option[Bool],
        // 直前に saveThumbnail を呼んだ key（同じ鍵では二度撮らない）。
        thumbKey = String,
        // 前の Running のフレームで引き取った診断（withDiagnostics の間だけ Some。次のフレームの Frame#diagnostics）。
        lastDiagnostics = LastDiagnostics,
        // 出力（addOutput）ごとの最後に書いた鍵（outputs と同じ順）。
        outputKeys = List[String],
        // 開発の道具（命令口・遊んだ記録・ヒッチの見張り・保存検知）の状態。道具なしの起動では何も開いていない。
        tools = App.Internal.DevTools.State,
        // 届いていない後回しの物を待つ機種の APIと、届いていない名前の控え（None = 待たない App）。
        assets = Option[AssetWatch],
        // 待ちの状態と押した所の控え（App.Internal.LoadWait）・待ちの決まりの数・最後に機種と World へ知らせた待ち。
        loadWait = WaitOf[w], waitSettings = App.Internal.LoadWait.Settings,
        publishedWait = Option[LoadProgress.LoadWait]
    }

    /// 届いていない名前の控え。gen = 最後に読んだ時の missingGen（変わるまで missing と policies を読み直さない）・
    /// policies = 届いていない名前ごとの扱い。包む理由は AudioState と同じ。
    enum AssetWatch({ downloads = LoadProgress.AssetDownloads, gen = Int32, missing = Set[String],
                      policies = Map[String, LoadProgress.MissingPolicy] })

    def downloadsOf(a: AssetWatch): LoadProgress.AssetDownloads = match a { case AssetWatch.AssetWatch(x) => x#downloads }

    def missingOf(a: AssetWatch): Set[String] = match a { case AssetWatch.AssetWatch(x) => x#missing }

    def policiesOf(a: AssetWatch): Map[String, LoadProgress.MissingPolicy] = match a { case AssetWatch.AssetWatch(x) => x#policies }

    /// 機種の APIから、今の届いていない名前と扱いを読む。
    def assetWatchOf(downloads: LoadProgress.AssetDownloads): AssetWatch \ IO =
        let missing = downloads#missing();
        AssetWatch.AssetWatch({ downloads = downloads, gen = downloads#missingGen(), missing = missing,
          policies = missing |> Set.toList |> List.map(name -> (name, downloads#policyOf(name))) |> List.toMap })

    /// missingGen が変わった時だけ読み直す。
    def refreshAssetWatch(watch: AssetWatch): AssetWatch \ IO = match watch {
        case AssetWatch.AssetWatch(x) => if (x#downloads#missingGen() == x#gen) watch else assetWatchOf(x#downloads)
    }

    /// リモートコマンドを捌いた後に残る 3 つの進み方。
    pub enum Branch with Eq, ToString {
        /// 時間が止まっている。World には触れず、凍結した絵の上で注釈とスクラブだけが動く
        case Paused
        /// 停止を抜けるフレーム。スクラブ位置の World から再開するので、まだ World を進めない
        case Resuming
        /// ふつうのフレーム。World を進めて描く
        case Running
    }

    /// ウィンドウの閉じるボタンへの答え方。
    pub enum CloseAnswer with Eq, ToString {
        /// 閉じるボタンは押されていない
        case Ignore
        /// ゲームの withCloseRequest へ渡す（確認を出すかはゲームが決める）
        case AskGame
        /// その場で閉じる
        case Close
    }

    /// 閉じるボタンが押されたか・親のプロセスの終了要求か・withCloseRequest があるか・F8 で止めているかから、閉じるボタンへの答え方を決める。
    ///
    /// WhyNot: 親のプロセスの終了要求をゲームへ渡さない — 確認に答える人がおらず、閉じないまま親が時間切れになる。
    /// WhyNot: F8 で止めている間はゲームへ渡さない — 止めている間の World は再開の時に履歴から取り直すので、
    /// 渡すと知らせが消える。持ち越すと、F8 を解いた最初のフレームで思い出したように確認が出る。
    pub def decideClose(input: { closing = Bool, stopRequested = Bool, hasCloseRequest = Bool, paused = Bool }): CloseAnswer =
        if (not input#closing) CloseAnswer.Ignore
        else if (input#stopRequested or input#paused or not input#hasCloseRequest) CloseAnswer.Close
        else CloseAnswer.AskGame

    /// F8 と停止状態から、このフレームの進み方と「F8 が今トグルされたか」を決める。
    ///
    /// - `remoteHold`（HTTP 側が停止の主導権を持っている間）は F8 を殺す。/resume で戻す
    /// - デバッグ機能が使えない構成（canDebug が偽）でも F8 は効かない
    /// - 停止を抜けるフレームは Running でなく Resuming。ここで World を進めると、
    ///   スクラブで巻き戻した瞬間が 1 フレーム分だけ飛ぶ
    /// - Shift+F8 で止めた（走っている間から）フレームだけ `cameraEntry` が真（止めてそのまま自由カメラへ入る）。再開は Shift でも F8 と同じ
    pub def decideBranch(input: { f8Pressed = Bool, canDebug = Bool,
                                  remoteHold = Bool, wasPaused = Bool, cameraPressed = Bool }):
                        { branch = Branch, toggled = Bool, cameraEntry = Bool } =
        let toggled = input#f8Pressed and input#canDebug and not input#remoteHold;
        let pausedNow = if (toggled) not input#wasPaused else input#wasPaused;
        let branch = if (pausedNow) Branch.Paused
                     else if (input#wasPaused) Branch.Resuming
                     else Branch.Running;
        { branch = branch, toggled = toggled, cameraEntry = toggled and input#cameraPressed and not input#wasPaused }

    /// 毎フレーム: キーを読み Frame に埋め込む → 終了判定 → リモートコマンド → リロード →
    /// 1 フレームの中身（traceFrame。時計と系で World を進め、音の名前を導く。trace・台本・/step と同じ 1 本）→ 音を鳴らす →
    /// 描画（renderFrame。進んだ World を絵に写す）→ 末尾再帰。前フレームのキー集合・
    /// アノテーション状態・直近の World 履歴は引数で次のフレームへ渡し続ける。
    /// 「進める（advanceFrame）」と「描く（renderFrame）」がこの順で必ず分かれているのが芯 —
    /// 描画は進んだ後の World を読むだけで、World を書き換えない（App のモジュール冒頭の 2 役割を参照）。
    ///
    /// F8 で時間停止をトグルできる（view を繋いだゲームのみ）。停止中は World に触れず、
    /// 凍結した絵の上でズーム・パン・矩形ドラッグ（注釈の書き出し）と、← → での時間スクラブ
    /// （直近 historyLimit コマ・約 30 秒を 1 フレーム単位で戻る / 進む）だけが動く。解除するとスクラブ位置の
    /// World から再開するので、狙った瞬間へ巻き戻してやり直せる。
    /// 停止中もキーと dt は毎フレーム読み続けるので、解除時に押しっぱなしキーの
    /// 誤エッジや巨大な dt は発生しない。
    ///
    /// 命令口（リモートデバッグ）と記録などの開発の道具は hooks を通してだけ呼ぶ。どの分岐に入るかの規則は
    /// decideBranch（テストで pin してある）。
    ///
    /// stepState は withFixedStep の持ち回し（持ち越し秒 + 未消費エッジ。未使用なら初期値のまま）。
    /// 一時停止中・リモート処理中・一時停止からの再開フレームはどの分岐でも world を進めないので
    /// stepState も動かさず素通しする（物理の貯めだけは跳んだコマで 0 に戻す。巻き戻すのは World の見た目であって、貯まっていた
    /// 実時間の端数や取り置いたエッジではない）。保存検知（watchFile）も同じ扱い —
    /// World に触れない分岐では監視も動かさず素通しする。
    def loop(app: App[w, ef], hooks: App.Internal.DevTools.Hooks[w, ef, efTools], st0: LoopState[w]): (App.Internal.DevTools.State, w) \ (ef + efTools + Platform.Services + Fs.FileRead + Fs.FileWrite + IO) =
        // ヒッチの記録が測る 1 周の始まり（入力の取り込みから。nanoTime は軽いので見張らない時も取る）。
        let iterStart = System.nanoTime();
        let frame = readFrame(st0);
        // WhyNot: poll を readFrame の前に動かさない — 押したキーが効くコマが 1 つ前へずれ、実機の手触りと F8 で止まるコマが変わる。
        Platform.Window.pollEvents();
        // 台本を流し終えた周は、閉じるボタンと同じにその場で抜ける（withCloseRequest の確認を出さない）。
        let scriptDone = App.Internal.DevTools.playbackOf(st0#tools) |> Option.exists(App.Internal.InputScript.isFinished);
        let closing = Platform.Window.shouldClose();
        let answer = if (scriptDone) CloseAnswer.Close
                     else decideClose({ closing = closing, stopRequested = closing and App.Internal.DevTools.isStopRequested(st0#tools),
                                        hasCloseRequest = st0#flags#hasCloseRequest,
                                        paused = st0#anno#paused });
        let st = if (answer == CloseAnswer.AskGame) noticeCloseRequest(app, hooks, st0) else st0;
        // WhyNot: 止めている間は UI の分を抜かない — UI が動いていないので、modal を開いたまま止めると Esc で抜けられなくなる。
        if (answer == CloseAnswer.Close or
            wantsQuit(app, if (st#anno#paused) frame else App.Internal.Frame.uiFiltered(app, frame, st#stepState, st#world), st#world))
            (st#tools, st#world)
        else {
            // リモートコマンドを処理して localStep を休むフレームでは prevKeys / prevMouseButtons を
            // 進めない（進めると、そのコマに押された justPressed / mouseClicked のエッジが永久に消える）。
            match pollRemoteOf(hooks, st) {
                case Some(App.Internal.DevTools.RemoteOutcome.Painted(painted)) =>
                    loop(app, hooks, { tileCache = painted#tileCache, glyphSeen = painted#glyphSeen,
                                       budgetWarned = painted#budgetWarned | st })
                // リモートコマンドを処理した実フレームは通常の進行を休む
                // （停止中は元々進まないし、実行中でも 1 フレームの息継ぎに過ぎない）。
                // 命令口が World を差し替えたフレームは跳んだフレーム（セーブを作り物で上書きしない）。
                // /halt・/resume が矢印とキャプチャを上書きするので、宣言は次に動くフレームで当て直す。
                case Some(App.Internal.DevTools.RemoteOutcome.PaintedThenJumped(painted, next)) =>
                    loop(app, hooks, { world = next#world, anno = next#anno, history = next#history, rewind = next#rewind,
                                       stepState = App.Internal.Physics.cutAfter(st#stepState, next#stepState), tools = next#tools,
                                       tileCache = painted#tileCache, glyphSeen = painted#glyphSeen, budgetWarned = painted#budgetWarned,
                                       cursorShown = App.CursorLook.State.Stale, captureShown = None,
                                       outputKeys = App.Internal.Output.keysAfterJump(app, next#world, st#outputKeys) | st })
                case Some(App.Internal.DevTools.RemoteOutcome.Jumped(next)) =>
                    loop(app, hooks, { world = next#world, anno = next#anno, history = next#history, rewind = next#rewind,
                                       stepState = App.Internal.Physics.cutAfter(st#stepState, next#stepState), tools = next#tools,
                                       cursorShown = App.CursorLook.State.Stale, captureShown = None,
                                       outputKeys = App.Internal.Output.keysAfterJump(app, next#world, st#outputKeys) | st })
                case None =>
                    let carried = { prevKeys = frame#down, prevMouseButtons = frame#mouseButtons,
                                    prevCursor = Some(frame#cursor) | st };
                    localStep(app, hooks, frame, iterStart, carried)
            }
        }

    /// withQuit の宣言がこのフレームで抜けると言うか。
    def wantsQuit(app: App[w, ef], frame: App.Frame, world: w): Bool \ ef = (App.Internal.RecFields.quitOf(App.rec(app)))(frame, world)

    /// 命令口に届いた 1 件を捌く（無ければ None）。
    def pollRemoteOf(hooks: App.Internal.DevTools.Hooks[w, ef, efTools], st: LoopState[w]): Option[App.Internal.DevTools.RemoteOutcome[w]] \ Platform.Window + Platform.Rendering + RenderTarget.Target + Platform.Diagnostics + Fs.FileRead + IO =
        App.Internal.DevTools.hookPollRemote(hooks,
            { world = st#world, anno = st#anno, history = st#history, rewind = st#rewind, stepState = st#stepState,
              design = st#design, warnOnce = st#warnOnce,
              painted = { tileCache = st#tileCache, glyphSeen = st#glyphSeen, budgetWarned = st#budgetWarned } },
            st#tools)

    /// 命令口が何も捌かなかったフレーム: F8 と停止状態から進み方を決め、止めた画面・再開・ふつうのフレームのどれかを流す。
    def localStep(app: App[w, ef], hooks: App.Internal.DevTools.Hooks[w, ef, efTools], frame: App.Frame, iterStart: Int64,
                  st: LoopState[w]): (App.Internal.DevTools.State, w) \ (ef + efTools + Platform.Services + Fs.FileRead + Fs.FileWrite + IO) =
        let decided = decideBranch({ f8Pressed = App.justPressed(GameEngine.Key.F8, frame),
                                     canDebug = st#flags#canDebug, remoteHold = App.Internal.DevTools.hookHoldsControl(hooks, st#tools),
                                     wasPaused = st#anno#paused,
                                     cameraPressed = App.isDown(GameEngine.Key.LeftShift, frame) or App.isDown(GameEngine.Key.RightShift, frame) });
        // デバッグモードの出入りをウィンドウタイトルとカーソル形状で示す
        // （停止中は正確に囲うための十字カーソル）
        if (decided#toggled) applyToggleLook(decided#branch) else ();
        match decided#branch {
            case Branch.Paused   => loop(app, hooks, pausedStep(app, hooks, frame, decided#cameraEntry, st))
            case Branch.Resuming =>
                let resumed = resumingStep(app, hooks, Platform.Window.getDisplay(), st);
                Platform.Window.presentFrame();
                let declared = applyDeclared(app, resumed#world, resumed#cursorShown, resumed#captureShown);
                loop(app, hooks, { cursorShown = declared#cursorShown, captureShown = declared#captureShown | resumed })
            case Branch.Running  => loop(app, hooks, runningStep(app, hooks, frame, iterStart, st))
        }

    /// F8 で止めた・抜けた拍のタイトルとカーソルの見た目。
    def applyToggleLook(branch: Branch): Unit \ Platform.Window = match branch {
        case Branch.Paused   => App.Internal.Output.applyHaltLook(App.CursorLook.haltEnterLook())
        case Branch.Resuming => App.Internal.Output.applyHaltLook(App.CursorLook.haltLeaveLook())
        case Branch.Running  => ()
    }

    /// 一時停止（Paused）に入った間、鳴り続けているループ音（BGM・環境音）を止める。
    /// 再開時は prev が空なので sustainOps が自動で鳴らし直す。
    def silenceAudio(audio: AudioState): AudioState \ GameEngine.Audio =
        let AudioState.AudioState(prev, mixState, uses) = audio;
        if (List.isEmpty(prev)) audio
        else {
            prev |> List.forEach(GameEngine.Audio.stopAudio);
            AudioState.AudioState(Nil, mixState, uses)
        }

    /// 止めた画面のフレーム: 注釈とスクラブを動かして凍結した絵を出し、チケットに記録の写しを入れた次の状態。
    def pausedStep(app: App[w, ef], hooks: App.Internal.DevTools.Hooks[w, ef, efTools], frame: App.Frame, cameraEntry: Bool, st: LoopState[w]): LoopState[w] \ (ef + efTools + Platform.Window + Platform.Input + Platform.Rendering + RenderTarget.Target + GameEngine.Audio + IO) =
        let quietAudio = silenceAudio(st#audio);
        let (nextAnno, ticket, painted, nextRewind) = App.Internal.Halt.pausedStep(app, App.Internal.DevTools.hookSaveAnnotation(hooks), st#warnOnce, st#design, Platform.Window.getDisplay(), st#world, st#history, st#stepState, st#rewind, frame, cameraEntry,
            { paused = true | st#anno },
            { tileCache = st#tileCache, glyphSeen = st#glyphSeen, budgetWarned = st#budgetWarned });
        Platform.Window.presentFrame();
        // チケットに、ここまでの遊んだ記録の写し（再生すると表示中の瞬間で止まる）を入れる。
        Option.forEach(dir -> App.Internal.DevTools.hookCopyRecordInto(hooks, st#tools, dir, nextAnno#scrub), ticket);
        { anno = nextAnno, rewind = nextRewind, audio = quietAudio, cursorShown = App.CursorLook.State.Stale, captureShown = None,
          tileCache = painted#tileCache, glyphSeen = painted#glyphSeen,
          budgetWarned = painted#budgetWarned | st }

    /// このフレームの入力を読んで Frame を組む（キー・マウス・ホイール・動いた量・パッド・フォーカスと、前のフレームの診断）。
    /// dt は入力より先に 1 回だけ読む — 1 周に 1 回・入力の前、が Platform.FrameClock を数えてコマを区切る handler（入力の台本）の約束。
    /// キャプチャしている間の GLFW の仮の位置は窓の外へ流れるので、cursor はキャプチャした時の位置で止める（UI のホバーと mouseMoved を狂わせない）。
    /// realNow は前のフレームまでの実時間（quit・リロード・F8 の停止が読む）。系へ渡す前に advanceFrame が進めて置き直す。
    /// マウスの動いた量は止めている拍も読み切る（溜めると、動き出した拍に一度に入る）。
    def readFrame(st0: LoopState[w]): App.Frame \ (Platform.Input + Platform.Window + Platform.FrameClock) =
        readFrameWith({ prevKeys = st0#prevKeys, prevMouseButtons = st0#prevMouseButtons, prevCursor = st0#prevCursor,
                        captureShown = st0#captureShown, real = st0#stepState#real, design = st0#design,
                        diagnostics = diagnosticsOf(st0#lastDiagnostics) })

    // WhyNot: LoopState[w] を受けたまま組まない — 本体が World の型に依らないのに、World の型ごとに作り直される。
    def readFrameWith(prev: { prevKeys = Set[GameEngine.Key], prevMouseButtons = Set[GameEngine.MouseButton], prevCursor = Option[Vec2.Vec2],
                              captureShown = Option[Bool], real = Clock.Clock[Clock.Real], design = Vec2.Vec2,
                              diagnostics = Option[FrameDiagnostics.Diagnostics] }): App.Frame \ (Platform.Input + Platform.Window + Platform.FrameClock) =
        let dt = readDt();
        let cursorNow = App.Internal.Frame.heldCursor(prev#captureShown, prev#prevCursor, Platform.Input.getMousePosition());
        let held = mouseButtonsHeld();
        let sticks = Platform.Input.gamepadSticks();
        App.withMouseButtons(prev#prevMouseButtons, held, { realNow = Clock.nowOf(prev#real), padTouched = Platform.Input.isGamepadTouched(),
          padKind = Platform.Input.gamepadKind(), leftStick = sticks#left, rightStick = sticks#right, mouseDelta = Platform.Input.consumeMouseDelta(),
          windowFocused = Platform.Input.isWindowFocused(), sizeClass = Platform.Window.getDisplay()#sizeClass,
          wallTimeMillis = Platform.FrameClock.wallTimeMillis(),
          diagnostics = prev#diagnostics
          | App.frameOf(prev = prev#prevKeys, current = InputEvent.currentKeys(), dt,
                    prev#design,
                    { prevCursor = prev#prevCursor, cursor = cursorNow },
                    { prevDown = Set.memberOf(GameEngine.MouseButton.Left, prev#prevMouseButtons),
                      down = Set.memberOf(GameEngine.MouseButton.Left, held),
                      wheel = Platform.Input.consumeScrollDelta() }) })

    /// いま押しているマウスのボタン（左・右・中）。
    def mouseButtonsHeld(): Set[GameEngine.MouseButton] \ Platform.Input =
        GameEngine.allMouseButtons() |> List.filter(b -> Platform.Input.isMouseButtonPressed(b)) |> List.toSet

    /// 止めた画面を抜けるフレーム: スクラブ位置の World から再開する。巻き戻したぶんの履歴と
    /// フレーム番号も、そこを現在として数え直す。World はまだ進めない。塗ったコマを画面へ出す・窓の宣言を当て直すのは呼ぶ側。
    def resumingStep(app: App[w, ef], hooks: App.Internal.DevTools.Hooks[w, ef, efTools], display: Display.Display, st: LoopState[w]): LoopState[w] \ (ef + Platform.Rendering + RenderTarget.Target + IO) =
        let (targetW, targetStep, _) = App.Internal.RewindHistory.resolveAt(app, st#anno#scrub, st#world, st#stepState, st#history, st#rewind);
        let nextAnno = { frame = st#anno#frame - Int32.toInt64(st#anno#scrub) | Annotate.resetView(st#anno) };
        let nextHistory = List.drop(st#anno#scrub, st#history);
        let nextRewind = App.Internal.RewindHistory.truncateAt(st#anno#scrub, st#rewind);
        App.Internal.DevTools.hookRecordJump(hooks, if (st#anno#scrub > 0) Some("rewind ${Int32.toString(st#anno#scrub)}") else None,
                         targetW, st#tools);
        let (cache1, seen1, warned1) = App.Internal.Paint.renderFrame(app, st#warnOnce, diagnosticsOf(st#lastDiagnostics), st#design, display, targetW, { ui = targetStep#ui | App.Internal.Paint.plainLook(fpsOf(app, st#design, nextAnno)) }, st#tileCache, st#glyphSeen, st#budgetWarned);
        { world = targetW, anno = nextAnno, history = nextHistory, rewind = nextRewind,
          // 記録に rewind の行が残る跳び（scrub が 1 以上）だけ物理の貯めを 0 に戻す。再生（Flow の rewind）も同じ所で戻す。
          stepState = if (st#anno#scrub > 0) App.Internal.Physics.cutAfter(st#stepState, App.Internal.Physics.afterJump(targetStep)) else targetStep,
          tileCache = cache1, glyphSeen = seen1, budgetWarned = warned1,
          outputKeys = App.Internal.Output.keysAfterJump(app, targetW, st#outputKeys) | st }

    /// debug の時の fps の重ね書き。
    def fpsOf(app: App[w, ef], design: Vec2.Vec2, anno: Annotate.State): List[Render.PlacedItem] \ Platform.GpuResources =
        App.Internal.Paint.fpsOverlayOf(App.rec(app), design, anno)

    /// ふつうのフレーム: World を進めて（traceFrame）、音を鳴らし、描き、見張り・履歴・出力・窓の宣言を済ませた次の状態。
    def runningStep(app: App[w, ef], hooks: App.Internal.DevTools.Hooks[w, ef, efTools], frame: App.Frame, frameStart: Int64, st: LoopState[w]): LoopState[w] \ (ef + Platform.Window + Platform.Rendering + RenderTarget.Target + GameEngine.Audio + Platform.Diagnostics + Platform.Tasks + Fs.FileRead + Fs.FileWrite + IO) =
        // 止めていた間・リモートのコマで塗った分は、このコマの診断に混ぜない。
        let collecting = st#flags#diagnostics or App.Internal.DevTools.hookWantsDiagnostics(hooks, st#tools);
        if (collecting) discard Platform.Diagnostics.consumeDiagnostics() else ();
        let (watched, watchedTools, watchFired) = App.Internal.DevTools.hookBeginFrame(hooks, frame#dt, st#world, st#tools);
        let (reloaded, reloadFired) = applyReload(app, frame, watched, f -> App.Internal.DevTools.hookRunReload(hooks, watchedTools, "key", f));
        let assets = Option.map(refreshAssetWatch, st#assets);
        let opened = { reloaded = reloaded, tools = watchedTools, fired = watchFired or reloadFired, collecting = collecting };
        // World を作り直したコマは、UI の動きを終わった形にする。
        let st1 = if (reloadFired) { stepState = App.Internal.Physics.cutAfter(st#stepState, st#stepState) | st } else st;
        match assets |> Option.flatMap(a -> slowWatchOf(a, waitStateOf(st#loadWait)) |> Option.map(watch -> (a, watch))) {
            case None              => fastStep(app, hooks, frame, frameStart, { assets = assets | st1 }, opened)
            case Some((a, watch)) => slowStep(app, hooks, frame, frameStart, { assets = Some(a) | st1 }, opened, a, watch)
        }

    /// 進める前に済ませた物（読み直した World・道具の状態・読み直しが起きたか・診断を集めるか）。
    type alias Opened[w] = { reloaded = w, tools = App.Internal.DevTools.State, fired = Bool, collecting = Bool }

    /// 待ちを見るコマなら、そのための機種の様子（届いていない物も待ちも控えも無く、コードがそろい、ロゴも出ていなければ None）。
    def slowWatchOf(a: AssetWatch, state: App.Internal.LoadWait.State[w]): Option[App.Internal.LoadWait.Watch] \ IO =
        let downloads = downloadsOf(a);
        let codeReady = downloads#getCodeLoadState() == LoadProgress.LoadState.Loaded;
        let splash = downloads#isSplashShowing();
        if (App.Internal.LoadWait.isFastFrame(missingOf(a), codeReady, splash, state)) None
        else {
            let failed = App.Internal.LoadWait.waitingNames(state) |> Set.filter(name -> isFailed(downloads#stateOf(name)));
            Some({ missing = missingOf(a), failed = failed, codeReady = codeReady, splash = splash, nowSec = nowSec() })
        }

    def isFailed(state: LoadProgress.LoadState): Bool = match state {
        case LoadProgress.LoadState.Failed(_) => true
        case _                                => false
    }

    /// 待ちの秒を数える時刻（秒・差だけを使う）。
    def nowSec(): Float64 \ IO = Int64.toFloat64(System.nanoTime()) / 1000000000.0

    /// 待ちを見ないふつうのコマ: World を進めて（traceFrame）、音を鳴らし、描き、見張り・履歴・出力・窓の宣言を済ませた次の状態。
    def fastStep(app: App[w, ef], hooks: App.Internal.DevTools.Hooks[w, ef, efTools], frame: App.Frame, frameStart: Int64, st: LoopState[w], opened: Opened[w]): LoopState[w] \ (ef + Platform.Window + Platform.Rendering + RenderTarget.Target + GameEngine.Audio + Platform.Diagnostics + Platform.Tasks + Fs.FileRead + Fs.FileWrite + IO) =
        let flags = st#flags;
        let watchedTools = opened#tools;
        let fired = opened#fired;
        // WhyNot: 後回しの素材を traceFrame の中で読まない — 系を純粋のまま保ち、trace・台本・/step が同じ World を出すため。
        let loaded = App.stepBackgroundLoad(app, opened#reloaded);
        // WhyNot: 重ねる App で進めた後の World（advanced）を描かない — 進め終わるのを待ってからでないと描けず、重ねる分が無くなる。
        let ((traced, nextStepState), paintedEarly, waitStart) = if (flags#pipelined) {
            // WhyNot: ワーカーには handler がない。withPipelinedRendering が純粋な App だけを許す。
            let step = unchecked_cast((() -> App.traceFrame(app, frame, st#stepState, loaded)) as Unit -> (App.TraceStep[w], App.StepState) \ IO);
            let (result, painted, wait) = overlapFrame(step, () -> paintAndPresent(app, st, frame, loaded, fired));
            (result, Some(painted), wait)
        } else (App.traceFrame(app, frame, st#stepState, loaded), None, frameStart);
        let updatedAt = System.nanoTime();
        let advanced = traced#after;
        App.Internal.DevTools.hookRecordFrame(hooks, watchedTools, frame, advanced);
        let nextAudio = playAudio(app, frame#dt, traced, st#audio, App.Internal.DevTools.hookDucked(hooks, watchedTools), st#warnOnce);
        // fps と効果音イベントは debug または telemetry 有効時だけ計測する（本番ビルドは履歴を積まず無負荷）。
        let baseAnno = if (flags#debug) Annotate.recordDt(frame#dt, st#anno) else st#anno;
        let measuredAnno =
            if (flags#canDebug or opened#collecting) {
                let producers = App.Internal.RecFields.liveEventsList(App.Internal.RecFields.toolsOf(App.rec(app))#liveEvents);
                let customEvs = producers |> List.flatMap(f -> f({ before = loaded, after = advanced }));
                let shortTokens = List.append(traced#sounds, customEvs |> List.map(e -> "${App.Internal.LiveDebug.categoryName(e#category)}:${e#id}"));
                let (nextLive, nextTrunc) = App.Internal.LiveDebug.appendLiveEvents(st#anno#frame, traced#sounds, customEvs, st#anno#liveEvents, st#anno#liveEventsTruncated);
                { events = App.Internal.LiveDebug.appendEvents(st#anno#frame, shortTokens, st#anno#events),
                  liveEvents = nextLive, liveEventsTruncated = nextTrunc | baseAnno }
            }
            else baseAnno;
        let (painted, renderNs) = match paintedEarly {
            case Some(done) => done
            case None       => paintAndPresent(app, { anno = measuredAnno, stepState = nextStepState | st }, frame, advanced, fired)
        };
        // 診断はここで 1 回だけ引き取り、ヒッチの記録と次のフレームの Frame#diagnostics・ViewCtx#diagnostics へ配る。
        let diag = if (opened#collecting) Some(Platform.Diagnostics.consumeDiagnostics()) else None;
        let nextTools = App.Internal.DevTools.hookEndFrame(hooks, watchedTools,
            { frame = measuredAnno#frame, start = frameStart, updateNs = if (flags#pipelined) updatedAt - waitStart else updatedAt - frameStart,
              renderNs = renderNs,
              pressed = frame#justPressed, reloaded = fired }, diag, advanced);
        // 外への出力とマウスの矢印・キャプチャ・窓は、実機のフレームの後の World からだけ当てる。
        let written = App.Internal.Output.writeOutputs(app, advanced, st#outputKeys);
        let nextThumb = App.Internal.Output.applyThumbnail(App.rec(app), advanced, st#thumbKey);
        let declared = applyDeclared(app, advanced, st#cursorShown, st#captureShown);
        let nextRewind =
            if (flags#canDebug or Option.nonEmpty(diag)) App.Internal.RewindHistory.record(st#anno#frame, frame, loaded, st#stepState, st#rewind)
            else st#rewind;
        { thumbKey = nextThumb, rewind = nextRewind | nextOf(st, { world = advanced, written = written, declared = declared, diag = diag, anno = measuredAnno,
                     stepState = nextStepState, tools = nextTools, audio = nextAudio, painted = painted }) }

    /// 進めたコマ（ふつうのコマと待ちを見るコマ）の後の状態。時間スクラブ用の履歴は debug が無効なら一切持たない（本番ビルドは無負荷）。
    def nextOf(st: LoopState[w], done: { world = w, written = List[String], declared = { cursorShown = App.CursorLook.State, captureShown = Option[Bool] },
                                         diag = Option[FrameDiagnostics.Diagnostics], anno = Annotate.State, stepState = App.StepState,
                                         tools = App.Internal.DevTools.State, audio = AudioState,
                                         painted = (App.Internal.Paint.TileCache, Option[Int64], Bool) }): LoopState[w] =
        let flags = st#flags;
        let (cache1, seen1, warned1) = done#painted;
        { world = done#world, history = if (flags#canDebug or Option.nonEmpty(done#diag)) List.take(App.historyLimit(), done#world :: st#history) else Nil,
          outputKeys = done#written, cursorShown = done#declared#cursorShown, captureShown = done#declared#captureShown,
          lastDiagnostics = LastDiagnostics.LastDiagnostics(if (flags#diagnostics) done#diag else None),
          anno = { frame = done#anno#frame + 1i64 | done#anno },
          stepState = done#stepState, tools = done#tools, audio = done#audio, tileCache = cache1,
          glyphSeen = seen1, budgetWarned = warned1 | st }

    /// traceFrame の 1 コマの音を鳴らす。
    def playAudio(app: App[w, ef], dt: Float64, traced: App.TraceStep[w], audio: AudioState, ducked: Set[String], warn: WarnSink.WarnSink): AudioState \ (ef + GameEngine.Audio) =
        let AudioState.AudioState(prev, mixState, uses) = audio;
        let (nextSustaining, nextMix, nextUses) = App.Internal.Output.applyAudio(App.rec(app), dt, traced, prev, mixState, uses, ducked, warn);
        AudioState.AudioState(nextSustaining, nextMix, nextUses)

    /// 待ちを見るコマで出す物。world = 出す World・stepState = 次のコマへ渡す StepState・trace = 当てる音（None は音を当てない）・
    /// recorded = 遊んだ記録に書く入力（World へ入力を渡したコマだけ）・loadWait = 次の待ちの状態。
    type alias Shown[w] = { world = w, stepState = App.StepState, trace = Option[App.TraceStep[w]], recorded = Option[App.Frame],
                            loadWait = App.Internal.LoadWait.State[w] }

    /// 待ちを見るコマ（ブラウザ版で届いていない物があるか、待ちか控えの最中）: 進める前の手を決め（LoadWait.plan）、進めた候補を
    /// 照らし（LoadWait.decide）、答えの World を描いて出す。届いていない名前の集まりは withLoadWait で World へ写した後に進める。
    def slowStep(app: App[w, ef], hooks: App.Internal.DevTools.Hooks[w, ef, efTools], frame: App.Frame, frameStart: Int64, st: LoopState[w],
                 opened: Opened[w], a: AssetWatch, watch: App.Internal.LoadWait.Watch): LoopState[w] \ (ef + Platform.Window + Platform.Rendering + RenderTarget.Target + GameEngine.Audio + Platform.Diagnostics + Platform.Tasks + Fs.FileRead + Fs.FileWrite + IO) =
        let before = waitStateOf(st#loadWait);
        let (step, planned) = App.Internal.LoadWait.plan(st#waitSettings, frame, watch, opened#reloaded, st#stepState, before);
        noteGaveUp(before, planned, watch#nowSec);
        let published = App.Internal.LoadWait.published(planned, watch#missing, watch#nowSec);
        noticeLoadWait(a, st#publishedWait, published);
        let (stepped, stores) = App.Internal.BackgroundLoad.stepAll(App.rec(app), opened#reloaded);
        let loaded = viewLoadWait(app, st#publishedWait, published, stepped);
        let held = { real = Clock.advance(Clock.paceOf(Clock.Run.Running), frame#dt, st#stepState#real) | st#stepState };
        let measuredAnno = if (st#flags#debug) Annotate.recordDt(frame#dt, st#anno) else st#anno;
        let base = { anno = measuredAnno, publishedWait = published | st };
        let still = { world = loaded, stepState = held, trace = None, recorded = None, loadWait = planned };
        match step {
            case App.Internal.LoadWait.Step.Splash         => showSlow(app, hooks, frame, frameStart, base, opened, still)
            case App.Internal.LoadWait.Step.Hold           => showSlow(app, hooks, frame, frameStart, base, opened, { trace = Some(stillTrace(app, frame, loaded, Nil)) | still })
            case App.Internal.LoadWait.Step.Advance(input) =>
                let ctx = { missing = watch#missing, policies = policiesOf(a), nowSec = watch#nowSec, frame = givenFrameOf(frame, input),
                            loaded = loaded, stepState = st#stepState, real = held#real, stored = List.map(s -> s#replay, stores) };
                advanceSlow(app, hooks, frame, frameStart, base, opened, ctx, planned)
        }

    /// 進める時に World へ渡す入力。
    def givenFrameOf(frame: App.Frame, input: App.Internal.LoadWait.Input): App.Frame = match input {
        case App.Internal.LoadWait.Input.Live         => frame
        case App.Internal.LoadWait.Input.Idle         => App.Internal.LoadWait.idleFrameOf(frame)
        case App.Internal.LoadWait.Input.Replay(held) => App.Internal.LoadWait.replayFrameOf(frame, held)
    }

    /// 1 コマ進めて組み、その候補を照らして、出すか捨てるかの答えのとおりに描いて出す。
    /// 作る途中で後から取るコードがそろっていなかった候補は捨てる（系と View は純粋なので、途中で捨てても外へ出た物は無い）。
    def advanceSlow(app: App[w, ef], hooks: App.Internal.DevTools.Hooks[w, ef, efTools], frame: App.Frame, frameStart: Int64, st: LoopState[w],
                    opened: Opened[w], ctx: App.Internal.LoadWait.Context[w], planned: App.Internal.LoadWait.State[w]): LoopState[w] \ (ef + Platform.Window + Platform.Rendering + RenderTarget.Target + GameEngine.Audio + Platform.Diagnostics + Platform.Tasks + Fs.FileRead + Fs.FileWrite + IO) =
        let pressed = App.Internal.LoadWait.isPressFrame(ctx#frame, st#stepState);
        // WhyNot: withLoadGate と出力の鍵をこの外で引かない — どちらもゲームのコードで、後から取るコードに触れうる。
        let attempt = App.Internal.LoadWait.catchCodeNotReady(() -> {
            let (traced, next) = App.traceFrame(app, ctx#frame, st#stepState, ctx#loaded);
            let built = buildFor(app, st, frame, traced#after, planned);
            (traced, next, built, candidateOf(app, st#outputKeys, pressed, traced, built))
        });
        let candidate = attempt |> Option.map(match (_, _, _, c) -> c)
            |> Option.getWithDefault({ names = Set.empty(), sounds = Nil, loops = Nil, failed = true, pressed = pressed, outputsChanged = false });
        let (show, decided) = App.Internal.LoadWait.decide(candidate, ctx, planned);
        match (show, attempt) {
            case (App.Internal.LoadWait.Show.Candidate(sounds), Some((traced, next, built, _))) =>
                let out = { world = traced#after, stepState = next, trace = Some({ sounds = sounds | traced }), recorded = Some(ctx#frame), loadWait = decided };
                emitSlow(app, hooks, frame, frameStart, st, opened, ctx, planned, candidate, out, built)
            case _ => showSlow(app, hooks, frame, frameStart, st, opened, shownOf(app, frame, ctx, show, decided))
        }

    /// 照らす候補（描く物の名前と withLoadGate の名前・音・作れたか・押した入力か・外への出力の鍵が変わるか）。
    def candidateOf(app: App[w, ef], outputKeys: List[String], pressed: Bool, traced: App.TraceStep[w],
                    built: Option[App.Internal.Paint.Built]): App.Internal.LoadWait.Candidate \ ef =
        let drawn = built |> Option.map(App.Internal.Paint.assetNamesOf) |> Option.getWithDefault(Set.empty());
        let gated = App.Internal.RecFields.loadingOf(App.rec(app))#loadGate |> Option.map(f -> f(traced#after)) |> Option.getWithDefault(Nil);
        { names = List.foldLeft((acc, name) -> Set.insert(name, acc), drawn, gated), sounds = traced#sounds,
          loops = List.map(s -> s#name, traced#sustained), failed = false, pressed = pressed,
          outputsChanged = not List.isEmpty(App.Internal.Output.dueOutputs(app, traced#after, outputKeys)) }

    /// 候補を出す: 描いて出し、描く途中で後から取るコードがそろっていなかったら、そのコマは画面へ出さず、候補を捨てた時と同じ答えにする
    /// （描き手の今のコマの命令に半分積んだ物が残るので、同じコマで前の World を描き足さない。次のコマで描く）。
    def emitSlow(app: App[w, ef], hooks: App.Internal.DevTools.Hooks[w, ef, efTools], frame: App.Frame, frameStart: Int64, st: LoopState[w],
                 opened: Opened[w], ctx: App.Internal.LoadWait.Context[w], planned: App.Internal.LoadWait.State[w],
                 candidate: App.Internal.LoadWait.Candidate, out: Shown[w], built: Option[App.Internal.Paint.Built]): LoopState[w] \ (ef + Platform.Window + Platform.Rendering + RenderTarget.Target + GameEngine.Audio + Platform.Diagnostics + Platform.Tasks + Fs.FileRead + Fs.FileWrite + IO) =
        let noticed = noticeShown(st, out);
        match paintGuarded(app, noticed, built, out#world, opened#fired) {
            case Some(painted) => finishSlow(app, hooks, frame, frameStart, noticed, opened, out, Some(painted))
            case None          =>
                let failedOut = failedShownOf(app, frame, ctx, planned, candidate);
                finishSlow(app, hooks, frame, frameStart, noticeShown(noticed, failedOut), opened, failedOut, None)
        }

    /// 描けなかった候補を捨てた時の答え。
    def failedShownOf(app: App[w, ef], frame: App.Frame, ctx: App.Internal.LoadWait.Context[w], planned: App.Internal.LoadWait.State[w],
                      candidate: App.Internal.LoadWait.Candidate): Shown[w] \ ef =
        let (show, decided) = App.Internal.LoadWait.decide({ failed = true, names = Set.empty(), sounds = Nil, loops = Nil | candidate }, ctx, planned);
        shownOf(app, frame, ctx, show, decided)

    /// 候補を捨てた答えの出す物（進める前の World か、押した所の控えへ戻した World。どちらも系を進めない）。
    def shownOf(app: App[w, ef], frame: App.Frame, ctx: App.Internal.LoadWait.Context[w], show: App.Internal.LoadWait.Show[w],
                decided: App.Internal.LoadWait.State[w]): Shown[w] \ ef =
        let held = { real = ctx#real | ctx#stepState };
        let (world, stepState, chime) = match show {
            case App.Internal.LoadWait.Show.Restored(w, s, sounds) => (w, s, sounds)
            case App.Internal.LoadWait.Show.Loaded(sounds)         => (ctx#loaded, held, sounds)
            case App.Internal.LoadWait.Show.Candidate(_)           => (ctx#loaded, held, Nil)
        };
        { world = world, stepState = stepState, trace = Some(stillTrace(app, frame, world, chime)), recorded = None, loadWait = decided }

    /// 進めずに出す World の音: 一発の音は chime だけ、鳴り続ける音はその World の宣言（ミキサーのフェードは dt で進む）。
    def stillTrace(app: App[w, ef], frame: App.Frame, world: w, chime: List[String]): App.TraceStep[w] \ ef =
        { frame = frame, before = world, after = world, sounds = chime, sustained = (App.Internal.RecFields.soundOf(App.rec(app))#sustained)(world) }

    /// world を組む（fps の重ねは st#anno から・待ちの表示は st#publishedWait と waitState の波紋の所から）。
    def buildFor(app: App[w, ef], st: LoopState[w], frame: App.Frame, world: w, waitState: App.Internal.LoadWait.State[w]): Option[App.Internal.Paint.Built] \ (ef + Platform.GpuResources + Platform.Window) =
        let display = Platform.Window.getDisplay();
        let waiting = App.Internal.Paint.loadingOverlayOf(app, st#warnOnce, st#design, display, st#publishedWait, App.Internal.LoadWait.rippleOriginOf(waitState, st#design));
        let fps = fpsOf(app, st#design, st#anno);
        let look = { fixedAlpha = App.Internal.Physics.fixedAlphaOf(app, st#stepState), physicsAlpha = App.Internal.Physics.physicsAlphaOf(app, st#stepState) | App.Internal.Paint.plainLook(if (List.isEmpty(waiting)) fps else List.append(waiting, fps)) };
        let shown = { ui = st#stepState#ui | look };
        App.Internal.Paint.buildPainted(app, st#warnOnce, frame#diagnostics, st#design, display, world, shown, st#tileCache)

    /// 組んだ World を描いて画面へ出す。後から取るコードがそろう前の例外で描けなかったら None（画面へは出さない）。
    def paintGuarded(app: App[w, ef], st: LoopState[w], built: Option[App.Internal.Paint.Built], world: w, bump: Bool):
            Option[((App.Internal.Paint.TileCache, Option[Int64], Bool), Int64)] \ (ef + Platform.Window + Platform.Rendering + RenderTarget.Target + IO) =
        let start = System.nanoTime();
        App.Internal.LoadWait.catchCodeNotReady(() ->
            App.Internal.Paint.submitPainted(app, st#warnOnce, st#design, world, built, App.Internal.Paint.bumpTileGen(bump, st#tileCache), st#glyphSeen, st#budgetWarned))
            |> Option.map(painted -> { Platform.Window.presentFrame(); (painted, System.nanoTime() - start) })

    /// 進めずに出す World（ロゴの間・描き直す待ち・捨てた候補の代わり）を組んで描いて出す。
    def showSlow(app: App[w, ef], hooks: App.Internal.DevTools.Hooks[w, ef, efTools], frame: App.Frame, frameStart: Int64, st: LoopState[w],
                 opened: Opened[w], out: Shown[w]): LoopState[w] \ (ef + Platform.Window + Platform.Rendering + RenderTarget.Target + GameEngine.Audio + Platform.Diagnostics + Platform.Tasks + Fs.FileRead + Fs.FileWrite + IO) =
        let noticed = noticeShown(st, out);
        let built = buildFor(app, { stepState = out#stepState | noticed }, frame, out#world, out#loadWait);
        finishSlow(app, hooks, frame, frameStart, noticed, opened, out, paintGuarded(app, noticed, built, out#world, opened#fired))

    /// 待ちを見るコマの後半: 音・見張り・記録・履歴・出力・窓の宣言（ふつうのコマと同じ順）。painted が None（描けなかった）なら音を当てない。
    /// 音・出力・窓の宣言で後から取るコードがそろう前の例外が出たら、そのコマは当てずに前の状態のまま（次のコマで当て直す）。
    def finishSlow(app: App[w, ef], hooks: App.Internal.DevTools.Hooks[w, ef, efTools], frame: App.Frame, frameStart: Int64, st: LoopState[w],
                   opened: Opened[w], out: Shown[w], painted: Option[((App.Internal.Paint.TileCache, Option[Int64], Bool), Int64)]): LoopState[w] \ (ef + Platform.Window + Platform.Rendering + RenderTarget.Target + GameEngine.Audio + Platform.Diagnostics + Platform.Tasks + Fs.FileRead + Fs.FileWrite + IO) =
        let trace = if (Option.isEmpty(painted)) None else out#trace;
        let nextAudio = guardedAudio(app, frame#dt, trace, st#audio, App.Internal.DevTools.hookDucked(hooks, opened#tools), st#warnOnce);
        Option.forEach(given -> App.Internal.DevTools.hookRecordFrame(hooks, opened#tools, given, out#world), out#recorded);
        let (done, renderNs) = Option.getWithDefault(((st#tileCache, st#glyphSeen, st#budgetWarned), 0i64), painted);
        let diag = if (opened#collecting) Some(Platform.Diagnostics.consumeDiagnostics()) else None;
        let nextTools = App.Internal.DevTools.hookEndFrame(hooks, opened#tools,
            { frame = st#anno#frame, start = frameStart, updateNs = System.nanoTime() - frameStart - renderNs, renderNs = renderNs,
              pressed = frame#justPressed, reloaded = opened#fired }, diag, out#world);
        let written = guardedOutputs(app, out#world, st#outputKeys);
        let nextThumb = App.Internal.LoadWait.catchCodeNotReady(() -> App.Internal.Output.applyThumbnail(App.rec(app), out#world, st#thumbKey))
            |> Option.getWithDefault(st#thumbKey);
        let declared = guardedDeclared(app, out#world, st#cursorShown, st#captureShown);
        let next = nextOf(st, { world = out#world, written = written, declared = declared, diag = diag, anno = st#anno,
                                stepState = out#stepState, tools = nextTools, audio = nextAudio, painted = done });
        { loadWait = WaitOf.WaitOf(out#loadWait), thumbKey = nextThumb | next }

    /// 音を当てる（trace が None なら当てない・後から取るコードがそろう前の例外なら前のまま）。
    def guardedAudio(app: App[w, ef], dt: Float64, trace: Option[App.TraceStep[w]], audio: AudioState, ducked: Set[String], warn: WarnSink.WarnSink): AudioState \ (ef + GameEngine.Audio + IO) =
        trace
            |> Option.flatMap(t -> App.Internal.LoadWait.catchCodeNotReady(() -> playAudio(app, dt, t, audio, ducked, warn)))
            |> Option.getWithDefault(audio)

    /// 外への出力を書く（後から取るコードがそろう前の例外なら前の鍵のまま）。
    def guardedOutputs(app: App[w, ef], world: w, outputKeys: List[String]): List[String] \ (ef + Fs.FileWrite + IO) =
        App.Internal.LoadWait.catchCodeNotReady(() -> App.Internal.Output.writeOutputs(app, world, outputKeys))
            |> Option.getWithDefault(outputKeys)

    /// 窓の宣言を当てる（後から取るコードがそろう前の例外なら、次のコマで当て直す印にする）。
    def guardedDeclared(app: App[w, ef], world: w, cursorShown: App.CursorLook.State, captureShown: Option[Bool]): { cursorShown = App.CursorLook.State, captureShown = Option[Bool] } \ (Platform.Window + IO) =
        App.Internal.LoadWait.catchCodeNotReady(() -> applyDeclared(app, world, cursorShown, captureShown))
            |> Option.getWithDefault({ cursorShown = App.CursorLook.State.Stale, captureShown = None })

    /// 待ちを諦めた名前が増えたコマに、名前と待った秒を 1 行言う（その名前は以後、描かず・鳴らさずに進む）。
    def noteGaveUp(before: App.Internal.LoadWait.State[w], after: App.Internal.LoadWait.State[w], nowSec: Float64): Unit \ IO =
        let given = Set.difference(after#gaveUp, before#gaveUp);
        if (Set.isEmpty(given)) ()
        else {
            let waited = App.Internal.LoadWait.published(before, given, nowSec) |> Option.map(lw -> lw#waited) |> Option.getWithDefault(0.0);
            Log.fellBack("load-wait", String.intercalate(", ", Set.toList(given)), "描かず・鳴らさずに進む", "${Float64.toString(waited)} 秒待っても届かない")
        }

    /// 出すコマの待ち（照らした後の状態）を、描いて出す前に機種へ知らせる（頁は待ちのあるコマで起動の画面を外さない）。
    // WhyNot: 進める前の状態の待ちだけを知らせない — 待ちに入ったコマが待ちの無いコマとして出て、頁が起動の画面を外す。
    def noticeShown(st: LoopState[w], out: Shown[w]): LoopState[w] \ IO = match st#assets {
        case None    => st
        case Some(a) =>
            let now = App.Internal.LoadWait.published(out#loadWait, missingOf(a), nowSec());
            noticeLoadWait(a, st#publishedWait, now);
            { publishedWait = now | st }
    }

    /// 今の待ちが前に知らせた物から変わった時だけ機種へ知らせる（待った秒だけの変化は知らせない）。
    def noticeLoadWait(a: AssetWatch, before: Option[LoadProgress.LoadWait], now: Option[LoadProgress.LoadWait]): Unit \ IO =
        let shape = Option.map(lw -> (lw#reason, lw#names, lw#progress, lw#pressed));
        if (shape(before) == shape(now)) () else downloadsOf(a)#setLoadWait(now)

    /// withLoadWait があれば、今の待ちを World へ写す（待っている間は毎コマ・明けたコマに 1 回 None）。
    def viewLoadWait(app: App[w, ef], before: Option[LoadProgress.LoadWait], now: Option[LoadProgress.LoadWait], world: w): w =
        match App.Internal.RecFields.loadingOf(App.rec(app))#loadWaitView {
            case Some(f) if Option.nonEmpty(now) or Option.nonEmpty(before) => f(now, world)
            case _                                                          => world
        }

    /// world を描いて画面へ出し、塗りの持ち回しと、描いて出すまでの時間（ns）を返す。fps の重ね書きは st#anno から。
    /// bump = Doc の読み直しが起きたコマ（タイル層の世代を進め、同じ key でも作り直す）。
    // WhyNot: 画面へ出すのをループ（止めた画面・再開のコマと同じ所）へ回さない — ヒッチの記録の描く時間は swap まで含めて測ってきた。
    def paintAndPresent(app: App[w, ef], st: LoopState[w], frame: App.Frame, world: w, bump: Bool):
            ((App.Internal.Paint.TileCache, Option[Int64], Bool), Int64) \ (ef + Platform.Window + Platform.Rendering + RenderTarget.Target + IO) =
        let start = System.nanoTime();
        let painted = App.Internal.Paint.renderFrame(app, st#warnOnce, frame#diagnostics, st#design, Platform.Window.getDisplay(), world,
                          { fixedAlpha = App.Internal.Physics.fixedAlphaOf(app, st#stepState), physicsAlpha = App.Internal.Physics.physicsAlphaOf(app, st#stepState), ui = st#stepState#ui | App.Internal.Paint.plainLook(fpsOf(app, st#design, st#anno)) },
                          App.Internal.Paint.bumpTileGen(bump, st#tileCache), st#glyphSeen, st#budgetWarned);
        Platform.Window.presentFrame();
        (painted, System.nanoTime() - start)

    /// 現在の入力を使う更新を 1 回だけ預け、手元の World を描いてから合流する。
    /// 返す時刻は描画が終わった直後。入力の先読みはしない。実機と比較用ベンチで共有する。
    pub def overlapFrame(update: Unit -> a \ IO, draw: Unit -> b \ ef): (a, b, Int64) \ ef + Platform.Tasks + IO =
        Platform.Tasks.startTask(() -> unchecked_cast((update(), ()) as JObject));
        let painted = draw();
        let wait = System.nanoTime();
        let (result, _) = unchecked_cast(Platform.Tasks.finishTask() as (a, Unit));
        (result, painted, wait)

    /// World から宣言された窓の見た目（withCursor の矢印・withMouseCapture のキャプチャ・withFullscreen の窓）をまとめて当てる。
    /// 返すのは当てた後の矢印とキャプチャの状態（次のフレームの比べる元）。
    def applyDeclared(app: App[w, ef], world: w, cursorShown: App.CursorLook.State, captureShown: Option[Bool]): { cursorShown = App.CursorLook.State, captureShown = Option[Bool] } \ Platform.Window =
        let r = App.rec(app);
        let shown = App.Internal.Output.applyCursor(r, world, cursorShown);
        let captureNow = App.Internal.Output.applyCapture(r, world, captureShown);
        App.Internal.Output.applyFullscreen(r, world);
        { cursorShown = shown, captureShown = captureNow }

    /// withFullscreen の窓を当てる。
    def applyFullscreenOf(app: App[w, ef], world: w): Unit \ Platform.Window = App.Internal.Output.applyFullscreen(App.rec(app), world)

    /// reloadOn で繋いだキーが押された瞬間だけ、リロード関数で World を作り直す（record は道具の記録を通して流す口）。
    /// 第 2 要素は「このフレームで読み直しが起きたか」（タイル層の世代を進める合図）。
    def applyReload(app: App[w, ef], frame: App.Frame, world: w, record: (Unit -> w \ Fs.FileRead) -> w \ {Fs.FileRead, IO}): (w, Bool) \ {Fs.FileRead, IO} =
        match App.Internal.RecFields.simOf(App.rec(app))#reload {
            case Some((key, f)) => if (App.justPressed(key, frame)) (record(() -> f(world)), true) else (world, false)
            case None           => (world, false)
        }

    /// 閉じる要求を World へ渡し、窓の閉じる印を下ろす（withCloseRequest が無ければそのまま）。
    def noticeCloseRequest(app: App[w, ef], hooks: App.Internal.DevTools.Hooks[w, ef, efTools], st: LoopState[w]): LoopState[w] \ (ef + Platform.Window + IO) =
        match App.Internal.RecFields.simOf(App.rec(app))#closeRequest {
            case None    => st
            case Some(f) =>
                Platform.Window.setShouldClose(false);
                let closed = f(st#world);
                App.Internal.DevTools.hookRecordJump(hooks, Some("close"), closed, st#tools);
                { world = closed | st }
        }

    /// 時計は World の外に住む。エンジンが値をクランプするので、長いカクつきでも先へワープしない。
    def readDt(): Float64 \ Platform.FrameClock =
        Duration.toSeconds(Platform.FrameClock.getDeltaTime())
}
