// Flow — 1 行 1 手の手順書 e2e/<名前>.flow を、実機と同じ 1 フレーム（App.traceFrame）で流す実行器。
// e2e のテスト・動画の手順・遊んだ記録の再生（DEBUG の起動が debug/flow-record/latest.flow に書く）が同じ物を通る。
// 形は Maestro の flow に合わせた（手の語は閉じた一覧・別の flow は run で入れる）。設計のメモは docs/flow.md。
//
//   fps 60                          先頭の設定（fps・ready on|off・ゲームが宣言した設定 look night など）
//   start stack gap=0               始まりの登録簿（App.withStarts）の名前と引数。start のたびに World を作り直す
//   tap confirm                     1 フレーム押して離す（役の名前・キー Z,Enter・点 120,80 = クリック）
//   hold soft 0.5                   押しっぱなし（長さは秒か 30f。書かなければ release まで）
//   release soft
//   wait 0.8                        何も触らない（押しっぱなしの物はそのまま）
//   until lines>=4 max 10           問いが立つまで待つ（max 秒は必須。当たったら失敗）
//   drive reader until choice max 60   名前付きの操作に任せて問いが立つまで
//   expect phase=GameOver           ここで立っていなければ失敗（フレームは使わない）
//   mark cleared                    ここのフレームに名前を付ける（動画の切り出しの印）
//   run open_menu.flow              別の flow をここに入れる（同じフォルダ・8 段まで）
//   saveload                        セーブ → 読み直し（docs/flow.md の「セーブの読み直しの門」）
//
// ゲームが出す表（App.withFlow）:
//   roles   = 役の名前 → キーの表（InputMap.Table[String]。表の先頭のキーを押す）
//   probes  = 問いの名前 → World から読む関数（Num・Text・Flag）
//   drives  = 名前付きの操作（待った秒と World → Tap(役)・Idle・Restart）
//   ready   = 入力を受けられるか（Ready・Busy(理由)）。宣言すると tap・hold の前に自動で待つ（ready off で止まる）
//   replies = 返事の通し番号（押して離した後に進まなければ、押した行の番号つきで失敗。ready off で止まる）
//   options = ヘッダの設定の名前と値の候補（値はこの実行器では使わず、動画を撮るゲームが読む）
//   saveRoundTrip = セーブを書く関数と読む関数（saveload の行が使う）
//
// 読む順: 表（Table）→ 手順（Script・Step）→ play（Outcome か Failure）。読み手は Flow.Parse、headless の入口は Flow.Cli。
pub mod Flow {
    use GameEngine.Key

    import java.util.{Base64 => JBase64}
    import java.lang.{String => JString}
    import java.lang.IllegalArgumentException

    // ── ゲームが出す表 ──

    /// 問い 1 つの読み方。Num は < <= = >= > != で比べ、Text は = と != で比べ、Flag はそのまま（!名前 で否定）。
    pub enum Probe[w] {
        case Num(w -> Float64)
        case Text(w -> String)
        case Flag(w -> Bool)
    }

    /// 入力を受けられるか。Busy の理由は、待ちが 10 秒に当たった時の知らせに載る。
    pub enum Ready with Eq, ToString {
        case Ready
        case Busy(String)
    }

    /// 名前付きの操作の 1 フレームの決め事。Tap = その役を 1 フレーム押す（待った秒は 0 に戻る）・
    /// Idle = 押さずに待つ（待った秒は増え続ける）・Restart = 押さずに待った秒を 0 に戻す（読み始めを数え直す）。
    pub enum DriveAct with Eq, ToString {
        case Tap(String)
        case Idle
        case Restart
    }

    pub type alias ProbeRow[w] = { name = String, doc = String, read = Probe[w] }

    /// act の引数は (drive の始まりか最後の Tap・Restart から待った秒, いまの World)。
    pub type alias DriveRow[w] = { name = String, doc = String, act = (Float64, w) -> DriveAct }

    /// ゲームが出す表。ready と replies を宣言しないゲームは、自動の待ちと返事の確かめをしない。
    pub type alias Table[w] = {
        roles = w -> InputMap.Table[String],
        probes = List[ProbeRow[w]],
        drives = List[DriveRow[w]],
        ready = Option[w -> Ready],
        replies = Option[w -> Int64],
        options = List[(String, List[String])],
        saveRoundTrip = Option[SaveRoundTrip[w]]
    }

    /// セーブの書き出しと読み直し（docs/flow.md の「セーブの読み直しの門」）。実機と同じ書き方・読み方を渡す。
    /// save = 今の World を書くセーブの字（書かない場面は None）。
    /// load = その字と起動したての World（App.freshWorld）から、続きから始めて動けるようになった所の World。
    ///        起動したての World から取るのは Doc と描く元だけ（遊びの値は字から読む）。
    /// unsaved = わざとセーブに書かない値の問いの名前（読み直すと変わるので比べない。セーブの回数・遊んだ時間など）。
    pub type alias SaveRoundTrip[w] = { save = w -> Option[String], load = (String, w) -> Result[String, w], unsaved = List[String] }

    /// saveload の行の扱い: Reload = 読み直す（make flow の 2 本目）・Skip = World を替えない（make flow の 1 本目と、ほかの流し手）。
    pub enum SaveLoadPass with Eq {
        case Reload
        case Skip
    }

    /// 何も宣言しない表（{ probes = … | Flow.emptyTable() } で要る欄だけ書く）。
    pub def emptyTable(): Table[w] =
        { roles = _ -> Nil, probes = Nil, drives = Nil, ready = None, replies = None, options = Nil, saveRoundTrip = None }

    /// ゲームの役の enum の表（InputMap.Table[a]）を、名前の表にする。
    pub def rolesOf(name: a -> String, table: InputMap.Table[a]): InputMap.Table[String] =
        table |> List.map(entry -> { let (key, role) = entry; (key, name(role)) })

    // ── 語彙（読み手・check・e2e/vocab.json が使う名前の一覧）──

    pub enum Kind with Eq, ToString {
        case Num
        case Text
        case Flag
    }

    /// 名前の一覧。roles は World から読むので、語彙は World を 1 つ決めて作る（ふつうは新しく作った初期の World）。
    pub type alias Vocab = {
        roles = List[String],
        probes = List[(String, Kind, String)],
        drives = List[(String, String)],
        starts = List[(String, String, Map[String, String])],
        options = List[(String, List[String])],
        keys = List[String],
        ready = Bool,
        replies = Bool,
        fingerprint = Bool,
        saveLoad = Bool
    }

    /// 手の語（閉じた一覧）。記録が書く語（reload・request・close・rewind）も同じ文法で読める。
    pub def verbs(): List[String] =
        "start" :: "tap" :: "hold" :: "release" :: "wait" :: "until" :: "drive" :: "expect" :: "mark" :: "run" ::
        "saveload" :: "reload" :: "request" :: "close" :: "rewind" :: Nil

    /// エンジンが持つ設定の語（ゲームの設定は Table#options）。
    pub def settings(): List[String] = "fps" :: "ready" :: Nil

    /// 指紋の問いの名前（App.withFingerprint を繋いだゲームだけ）。
    pub def fingerprintProbe(): String = "fp"

    /// World 全体の要約の問いの名前（WorldHash.sha256Of。どのゲームにもある）。遊んだ記録の最後の expect world= が使う。
    /// fp と同じく予約の名前: ゲームの問い（Table#probes）に world と付けると、こちらが先に引かれて隠れる。
    pub def worldProbe(): String = "world"

    // WhyNot: 欄ごとの List.map を vocabOf の本文に書かない・下の def をインライン展開させない — vocabOf は w と ef に多相で、
    //   Table・ScenesFields・ToolsFields の関数の欄を持つ record の型が展開した式ごとに Optimizer で作り直される。
    pub def vocabOf(app: App.App[w, ef], world: w): Vocab =
        let table = App.Internal.RecFields.flowOf(App.rec(app));
        { roles = roleNamesOf(table, world),
          probes = probeVocab(table),
          drives = driveVocab(table),
          starts = startVocab(app),
          options = table#options,
          keys = keyNames(),
          ready = Option.nonEmpty(table#ready),
          replies = Option.nonEmpty(table#replies),
          fingerprint = hasFingerprint(app),
          saveLoad = Option.nonEmpty(table#saveRoundTrip) }

    @DontInline
    def roleNamesOf(table: Table[w], world: w): List[String] =
        let roles = table#roles;
        roles(world) |> List.map(snd) |> List.distinct

    @DontInline
    def probeVocab(table: Table[w]): List[(String, Kind, String)] =
        table#probes |> List.map(row -> (row#name, kindOf(row#read), row#doc))

    @DontInline
    def driveVocab(table: Table[w]): List[(String, String)] =
        table#drives |> List.map(row -> (row#name, row#doc))

    /// 始まりの登録簿の名前・説明・引数と、ギャラリーの場面（shot:<場面> の名前）の同じ物。
    @DontInline
    def startVocab(app: App.App[w, ef]): List[(String, String, Map[String, String])] =
        let { starts = starts, shots = shots | _ } = App.Internal.RecFields.scenesOf(App.rec(app));
        List.append(starts |> List.map(start -> (start#name, start#doc, start#args)),
                    shots |> List.map(shot -> (App.shotStartName(shot#name), shot#doc, shot#args)))

    @DontInline
    def hasFingerprint(app: App.App[w, ef]): Bool = Option.nonEmpty(App.Internal.RecFields.toolsOf(App.rec(app))#fingerprint)
    def keyNames(): List[String] = GameEngine.allKeys() |> List.map(key -> "${key}")

    def kindOf(probe: Probe[w]): Kind = match probe {
        case Probe.Num(_)  => Kind.Num
        case Probe.Text(_) => Kind.Text
        case Probe.Flag(_) => Kind.Flag
    }

    /// 語彙を e2e/vocab.json の形にする（bin/fge flow check が読む。キーの順は固定）。
    pub def vocabJson(vocab: Vocab): String =
        let quote = text -> "\"" + escape(text) + "\"";
        let list = xs -> "[" + (xs |> List.map(quote) |> String.intercalate(", ")) + "]";
        let argsJson = args -> "{" + (args |> Map.toList |> List.map(entry -> { let (k, v) = entry; "${quote(k)}: ${quote(v)}" }) |> String.intercalate(", ")) + "}";
        let probes = vocab#probes |> List.map(row -> { let (name, kind, doc) = row;
            "    {\"name\": ${quote(name)}, \"kind\": ${quote(String.toLowerCase("${kind}"))}, \"doc\": ${quote(doc)}}" });
        let drives = vocab#drives |> List.map(row -> { let (name, doc) = row; "    {\"name\": ${quote(name)}, \"doc\": ${quote(doc)}}" });
        let starts = vocab#starts |> List.map(row -> { let (name, doc, args) = row;
            "    {\"name\": ${quote(name)}, \"doc\": ${quote(doc)}, \"args\": ${argsJson(args)}}" });
        let options = vocab#options |> List.map(row -> { let (name, values) = row; "    ${quote(name)}: ${list(values)}" });
        let block = rows -> if (List.isEmpty(rows)) "[]" else "[\n" + String.intercalate(",\n", rows) + "\n  ]";
        "{\n" +
        "  \"verbs\": ${list(verbs())},\n" +
        "  \"settings\": ${list(settings())},\n" +
        "  \"options\": " + (if (List.isEmpty(options)) "{}" else "{\n" + String.intercalate(",\n", options) + "\n  }") + ",\n" +
        "  \"roles\": ${list(vocab#roles)},\n" +
        "  \"probes\": ${block(probes)},\n" +
        "  \"drives\": ${block(drives)},\n" +
        "  \"starts\": ${block(starts)},\n" +
        "  \"keys\": ${list(vocab#keys)},\n" +
        "  \"ready\": ${vocab#ready},\n" +
        "  \"replies\": ${vocab#replies},\n" +
        "  \"fingerprint\": ${vocab#fingerprint},\n" +
        "  \"saveLoad\": ${vocab#saveLoad}\n" +
        "}\n"

    def escape(text: String): String =
        text |> String.replace(src = "\\", dst = "\\\\") |> String.replace(src = "\"", dst = "\\\"")
             |> String.replace(src = "\n", dst = "\\n")

    // ── 手順（読み手が作る形）──

    /// 押す物: 役の名前・キーの集合・画面の点（design 座標。クリック）。
    pub enum Target with Eq, ToString {
        case Role(String)
        case Keys(Set[Key])
        case Point(Float64, Float64)
    }

    /// 長さ: 秒（fps でフレーム数に丸める）かフレーム数。
    pub enum Span with Eq, ToString {
        case Secs(Float64)
        case Frames(Int32)
    }

    /// フレームの手の付け足し（ほとんどは記録が書く）。ns = フレームごとの経過ナノ秒（数がフレーム数）・dt = 経過秒・
    /// at = マウスの位置・look = マウスの動いた量（App.Frame の mouseDelta。キャプチャ中は at が止まるので位置の差から出ない時だけ）・
    /// lstick / rstick = スティックの倒し方（Frame の leftStick / rightStick・長さ 0..1・上が +y・書かなければ (0, 0)）・
    /// mouse = 左ボタンを押している・otherButtons = 押している右と中のボタン・wheel = ホイール・pad = パッドに触っている・
    /// keys = 押しているキーの丸ごと・pressed / click / moved = 前のフレームとの差分から出ない押した瞬間・左のクリック・動き・
    /// otherClicks = 同じく右と中のクリック。focus = 窓のフォーカス（Frame#windowFocused）・padKind = パッドの機種（Frame#padKind）は、
    /// 変わった行にだけ書き、次に書くまで続く（書かなければ focus は真・機種は pad から出す: pad なら Generic、無ければ Unknown）。
    pub type alias Opt = {
        ns = List[Int64], dt = Option[Float64], at = Option[Vec2.Vec2], look = Option[Vec2.Vec2], mouse = Bool, otherButtons = Set[GameEngine.MouseButton], wheel = Float64, pad = Bool,
        lstick = Vec2.Vec2, rstick = Vec2.Vec2,
        keys = Option[Set[Key]], pressed = Option[Set[Key]], click = Option[Bool], otherClicks = Option[Set[GameEngine.MouseButton]], moved = Option[Bool],
        focus = Option[Bool], padKind = Option[GamepadMap.PadKind]
    }

    pub def noOpt(): Opt =
        { ns = Nil, dt = None, at = None, look = None, mouse = false, otherButtons = Set.empty(), wheel = 0.0, pad = false, lstick = Vec2.zero(), rstick = Vec2.zero(),
          keys = None, pressed = None, click = None, otherClicks = None, moved = None, focus = None, padKind = None }

    /// 書いていない間のパッドの機種（pad の付け足しから出す。記録の Flow.Record も同じ物で書くかを決める）。
    pub def padKindOf(touched: Bool): GamepadMap.PadKind =
        if (touched) GamepadMap.PadKind.Generic else GamepadMap.PadKind.Unknown

    /// padkind= の字（generic・steam・unknown）→ 機種。
    pub def padKindNamed(name: String): Option[GamepadMap.PadKind] = match name {
        case "generic" => Some(GamepadMap.PadKind.Generic)
        case "steam"   => Some(GamepadMap.PadKind.Steam)
        case "unknown" => Some(GamepadMap.PadKind.Unknown)
        case _         => None
    }

    /// 機種 → padkind= の字。
    pub def padKindName(kind: GamepadMap.PadKind): String = match kind {
        case GamepadMap.PadKind.Generic => "generic"
        case GamepadMap.PadKind.Steam   => "steam"
        case GamepadMap.PadKind.Unknown => "unknown"
    }

    pub enum Cmp with Eq, ToString {
        case Lt
        case Le
        case Same
        case Ge
        case Gt
        case Differ
    }

    /// 問いの式。Name は真偽の問い・Compare は (名前, 比べ方, 書いた値の文字)。
    pub enum Expr with Eq, ToString {
        case Name(String)
        case Not(Expr)
        case Both(Expr, Expr)
        case Compare(String, Cmp, String)
    }

    /// 記録が書いたファイルの中身（再生はこの中身を読ませる）。Missing = 読めなかった（無いセーブ）。
    pub enum File with Eq, ToString {
        case Text(String)
        case Missing
    }

    /// 手 1 つ。tap・hold・release・wait はフレームを使い、expect・mark は使わない。
    pub enum Step {
        case Start(String, Map[String, String], Map[String, File])
        case Tap(Target, Opt)
        case Hold(Target, Option[Span], Opt)
        case Release(Target, Opt)
        case Wait(Span, Opt)
        case Until(Expr, Float64)
        case Drive(String, Expr, Float64)
        case Expect(Expr)
        case Mark(String)
        case Reload(String, Map[String, File])          // "key" = reloadOn の関数（F1）・それ以外 = watchFile のパス
        case Request(String, Map[String, String], Map[String, File]) // onRequest のパスとクエリ
        case Close                                      // 窓の閉じるボタン（withCloseRequest）
        case Rewind(Int32)                              // F8 の巻き戻しから再開した（N フレーム前の World へ）
        case SaveLoad                                   // セーブ → 読み直し（読み直すかは playWith の SaveLoadPass）
    }

    /// 手 1 つと、その書いてある所（失敗の知らせに載せる）。
    pub type alias Line = { file = String, number = Int32, text = String, step = Step }

    /// 読んだ手順。ready = None は on と同じ（ready off だけが待ちと返事の確かめを止める）。
    pub type alias Script = { fps = Float64, ready = Option[Bool], options = Map[String, String], lines = List[Line] }

    // ── 流した結果 ──

    /// 1 フレームとその後の固定刻みの持ち越し（/step が途中で止める時に要る）。
    pub type alias Played[w] = { step = App.TraceStep[w], state = App.StepState }

    /// 流し終えた結果。frames は先頭から。marks = 名前 → その時までのフレーム数・starts = (その時までのフレーム数, 始まりの名前)。
    /// notes = 失敗にはしないが知らせる事（最後の押し方を離す前に手順が終わり、返事を確かめられなかった など）。
    pub type alias Outcome[w] = { frames = List[Played[w]], marks = Map[String, Int32], starts = List[(Int32, String)],
                                  last = w, state = App.StepState, notes = List[String] }

    /// 止まった所。frame = それまでのフレーム数・why = 理由・seen = 使った問いの今の値と statusLine・upTo = そこまで。
    pub type alias Failure[w] = { at = Line, frame = Int32, why = String, seen = String, upTo = Outcome[w] }

    /// play の設定: design = 解像度（Frame#viewport）・limit = フレーム数の上限（超えたら失敗）。
    pub type alias Setup = { design = Vec2.Vec2, limit = Int32 }

    /// フレームの列（World の列。動画が描く物）。
    pub def worldsOf(outcome: Outcome[w]): List[w] = outcome#frames |> List.map(played -> played#step#after)

    // ── 実行器 ──

    /// フレームをまたいで持つ手の様子。held = 押しっぱなしのキー・button = 左ボタンを押しっぱなし・cursor = マウスの位置・
    /// prev* = 前のフレームで実際に押していた物（押した瞬間・クリック・動きを出す。prevOtherButtons は右と中）。
    /// focused・padKind = 最後に書いた focus= と padkind=（padKind が None の間は pad から出す）。
    type alias Hand = { held = Set[Key], button = Bool, cursor = Vec2.Vec2,
                        prevDown = Set[Key], prevButton = Bool, prevOtherButtons = Set[GameEngine.MouseButton], prevCursor = Option[Vec2.Vec2],
                        focused = Bool, padKind = Option[GamepadMap.PadKind] }

    def freshHand(): Hand =
        { held = Set.empty(), button = false, cursor = { x = -100.0, y = -100.0 },
          prevDown = Set.empty(), prevButton = false, prevOtherButtons = Set.empty(), prevCursor = None,
          focused = true, padKind = None }

    /// 流している途中の物。frames と history は新しい順。World に依らない物は rest。
    // WhyNot: 持ち越し・手・フレーム数・印・返事待ちを PlayState に平らに並べない — w に多相な runLine・press などの Monomorph が
    //   `{ x = .. | c }` と欄を読む式ごとに Hand と Awaiting まで展開した型の木を作り直して重い。触るのは多相でない def だけにする。
    // WhyNot: 4 欄の record のまま runLine・press などに渡さない — `{ x = .. | c }` と欄を読む式ごとに record の型の木が w ごとの
    //   Monomorph に載る。読み書きは下の小さな def に閉じる。
    type alias PlayRec[w] = { world = w, frames = List[PlayedOf[w]], history = List[w], rest = RestOf }

    enum PlayState[w](PlayRec[w])

    def playRec(c: PlayState[w]): PlayRec[w] = match c { case PlayState.PlayState(r) => r }

    def beginAt(start: { world = w, state = App.StepState }): PlayState[w] =
        PlayState.PlayState({ world = start#world, frames = Nil, history = start#world :: Nil, rest = restFrom(start#state) })

    def worldIn(c: PlayState[w]): w = playRec(c)#world
    def restIn(c: PlayState[w]): RestOf = playRec(c)#rest

    /// 流したフレーム（先頭から）。
    def playedIn(c: PlayState[w]): List[Played[w]] = List.reverse(List.map(playedRec, playRec(c)#frames))
    def withWorld(c: PlayState[w], world: w): PlayState[w] = PlayState.PlayState({ world = world | playRec(c) })
    def withRest(c: PlayState[w], rest: RestOf): PlayState[w] = PlayState.PlayState({ rest = rest | playRec(c) })

    /// World を差し替え、履歴をその World 1 つから始め直す（start・saveload）。
    def restartedWith(c: PlayState[w], world: w, rest: RestOf): PlayState[w] =
        PlayState.PlayState({ world = world, history = world :: Nil, rest = rest | playRec(c) })

    /// back フレーム前の World へ戻す（その先の履歴は捨てる）。無ければ None。
    def rewoundBy(c: PlayState[w], back: Int32): Option[PlayState[w]] =
        let rec = playRec(c);
        List.nth(back, rec#history) |> Option.map(world ->
            PlayState.PlayState({ world = world, history = List.drop(back, rec#history), rest = jumped(rec#rest) | rec }))

    /// 1 フレーム進めた後: 後の World・そのフレームの記録・履歴（上限まで）・rest を差し替える。
    def steppedTo(c: PlayState[w], played: PlayedOf[w], after: w, rest: RestOf): PlayState[w] =
        let rec = playRec(c);
        PlayState.PlayState({ world = after, frames = played :: rec#frames,
                              history = List.take(App.historyLimit(), after :: rec#history), rest = rest })

    enum PlayedOf[w](Played[w])

    def playedRec(p: PlayedOf[w]): Played[w] = match p { case PlayedOf.PlayedOf(r) => r }

    /// World に依らない流れの様子。state = 固定刻みの持ち越し・count = それまでのフレーム数・awaiting = 返事を待っている押し方。
    type alias Rest = { state = App.StepState, hand = Hand, count = Int32, marks = Map[String, Int32],
                        starts = List[(Int32, String)], awaiting = Option[Awaiting] }

    enum RestOf(Rest)

    def restRec(r: RestOf): Rest = match r { case RestOf.RestOf(x) => x }

    def restFrom(state: App.StepState): RestOf =
        RestOf.RestOf({ state = state, hand = freshHand(), count = 0, marks = Map.empty(), starts = Nil, awaiting = None })

    def stateIn(r: RestOf): App.StepState = restRec(r)#state
    def countIn(r: RestOf): Int32 = restRec(r)#count
    def marksIn(r: RestOf): Map[String, Int32] = restRec(r)#marks

    /// 始まりの一覧（古い順）。
    def startsIn(r: RestOf): List[(Int32, String)] = List.reverse(restRec(r)#starts)

    /// start の行の後: 持ち越し・手・返事待ちを初めに戻し、始まりを足す。
    def restarted(r: RestOf, name: String): RestOf =
        let rec = restRec(r);
        RestOf.RestOf({ state = App.freshStepState(), hand = freshHand(), awaiting = None, starts = (rec#count, name) :: rec#starts | rec })

    def marked(r: RestOf, name: String): RestOf =
        let rec = restRec(r);
        RestOf.RestOf({ marks = Map.insert(name, rec#count, rec#marks) | rec })

    def jumped(r: RestOf): RestOf =
        let rec = restRec(r);
        RestOf.RestOf({ state = App.Internal.Physics.afterJump(rec#state) | rec })

    def cutAwaiting(r: RestOf): RestOf = RestOf.RestOf({ awaiting = None | restRec(r) })

    /// 1 フレーム進めた後: 持ち越しを差し替えてフレーム数を 1 つ足す。
    def framed(r: RestOf, state: App.StepState): RestOf =
        let rec = restRec(r);
        RestOf.RestOf({ state = state, count = rec#count + 1 | rec })

    /// 押しっぱなしの物があるか。
    def isHolding(r: RestOf): Bool =
        let hand = restRec(r)#hand;
        not Set.isEmpty(hand#held) or hand#button

    /// keys を離す（clicking なら左ボタンも）。
    def releasedKeys(r: RestOf, keys: Set[Key], clicking: Bool): RestOf =
        let rec = restRec(r);
        let hand = rec#hand;
        RestOf.RestOf({ hand = { held = Set.difference(hand#held, keys), button = hand#button and not clicking | hand } | rec })

    /// keys を押しっぱなしにする（clicking なら左ボタンも）。
    def heldKeys(r: RestOf, keys: Set[Key], clicking: Bool): RestOf =
        let rec = restRec(r);
        let hand = rec#hand;
        RestOf.RestOf({ hand = { held = Set.union(hand#held, keys), button = hand#button or clicking | hand } | rec })

    /// 長さのある hold の後: 押しっぱなしの物を、押す前の手（prior）から keys を離した物へ戻す。
    def restored(done: RestOf, prior: RestOf, keys: Set[Key], clicking: Bool): RestOf =
        let rec = restRec(done);
        let was = restRec(prior)#hand;
        RestOf.RestOf({ hand = { held = Set.difference(was#held, keys), button = was#button and not clicking | rec#hand } | rec })

    /// 前のフレームで keys のどれか（clicking なら左ボタン）を押していたか。
    def downBefore(r: RestOf, keys: Set[Key], clicking: Bool): Bool =
        let hand = restRec(r)#hand;
        not Set.isEmpty(Set.intersection(keys, hand#prevDown)) or (clicking and hand#prevButton)

    def awaitRelease(r: RestOf, line: Line, seq: Int64, keys: Set[Key], clicking: Bool): RestOf =
        RestOf.RestOf({ awaiting = Some({ line = line, seq = seq, release = Some({ keys = keys, button = clicking }) }) | restRec(r) })

    def awaitedSeq(r: RestOf): Option[Int64] = restRec(r)#awaiting |> Option.map(wait -> wait#seq)

    /// 離すのがまだで、固定刻みの持ち越しも残っていない返事待ちの行と、手がまだ押しっぱなしにしているか。
    def outstandingRelease(r: RestOf): Option[(Line, Bool)] =
        let rec = restRec(r);
        match rec#awaiting {
            case Some(wait) if Option.nonEmpty(wait#release) and isSettled(rec#state) => Some((wait#line, isHeld(wait, rec#hand)))
            case _ => None
        }

    /// 離し終えた返事待ちの行。
    def releasedWait(r: RestOf): Option[Line] = match restRec(r)#awaiting {
        case Some(wait) if Option.isEmpty(wait#release) => Some(wait#line)
        case _ => None
    }

    /// まだ離していない返事待ちの行。
    def unreleasedWait(r: RestOf): Option[Line] = match restRec(r)#awaiting {
        case Some(wait) if Option.nonEmpty(wait#release) => Some(wait#line)
        case _ => None
    }

    /// このフレームの後の返事待ち（answered = 番号が進んだ）。Err は受け付けられなかった押し方の行。
    /// 押した物がまだどれか下りている間は見ない。離したフレームの後に番号が進まず、固定刻みで持ち越した押した瞬間も残っていなければ失敗。
    def judged(r: RestOf, answered: Bool): Result[Line, RestOf] =
        let rec = restRec(r);
        match rec#awaiting {
            case None => Ok(r)
            case Some(wait) =>
                let hand = rec#hand;
                let stillDown = wait#release |> Option.exists(p -> not Set.isEmpty(Set.intersection(p#keys, hand#prevDown)) or (p#button and hand#prevButton));
                if (answered) Ok(RestOf.RestOf({ awaiting = None | rec }))
                else if (stillDown) Ok(r)
                else if (isSettled(rec#state)) Err(wait#line)
                else Ok(RestOf.RestOf({ awaiting = Some({ release = None | wait }) | rec }))
        }

    def unjudgedNote(line: Line): String =
        "${line#file}:${Int32.toString(line#number)}: 離す前に手順が終わったので、返事を確かめていない（${line#text}）"

    /// 手順を流す間に使う App の欄（流し始めに 1 回だけ開く）。
    // WhyNot: 行ごとの def で App.rec から読まない — App.Rec の型の木が式ごとに Monomorph で作り直され、w ごとに重い。
    type alias Parts[w: Type, ef: Eff] = {
        table = Table[w], reload = Option[(GameEngine.Key, w -> w \ {Fs.FileRead})], watch = List[(String, w -> w \ {Fs.FileRead})],
        remoteHandlers = List[(String, (Map[String, String], w) -> Result[String, w] \ {Fs.FileRead})], closeRequest = Option[w -> w \ ef],
        fingerprint = Option[w -> String], statusLine = Option[w -> String \ ef]
    }

    enum PartsOf[w: Type, ef: Eff](Parts[w, ef])

    def partsOf(app: App.App[w, ef]): PartsOf[w, ef] =
        let r = App.rec(app);
        let { reload = reload, watch = watch, closeRequest = closeRequest | _ } = App.Internal.RecFields.simOf(r);
        let { remoteHandlers = remoteHandlers, fingerprint = fingerprint, statusLine = statusLine | _ } = App.Internal.RecFields.toolsOf(r);
        let table = App.Internal.RecFields.flowOf(r);
        PartsOf.PartsOf({ table = table, reload = reload, watch = watch, remoteHandlers = remoteHandlers, closeRequest = closeRequest,
                          fingerprint = fingerprint, statusLine = statusLine })

    def partsRec(p: PartsOf[w, ef]): Parts[w, ef] = match p { case PartsOf.PartsOf(r) => r }

    // WhyNot: 呼び手で partsRec(…)#欄 と読まない — 読む式ごとに Parts と Table の関数の型の木が呼び手の Monomorph に載る。欄 1 つの def に閉じる。
    def tableIn(p: PartsOf[w, ef]): Table[w] = partsRec(p)#table
    def repliesIn(p: PartsOf[w, ef]): Option[w -> Int64] = tableIn(p)#replies
    def readyIn(p: PartsOf[w, ef]): Option[w -> Ready] = tableIn(p)#ready
    def rolesIn(p: PartsOf[w, ef]): w -> InputMap.Table[String] = tableIn(p)#roles
    def tripIn(p: PartsOf[w, ef]): Option[SaveRoundTrip[w]] = tableIn(p)#saveRoundTrip

    def driveNamed(p: PartsOf[w, ef], name: String): Option[(Float64, w) -> DriveAct] =
        tableIn(p)#drives |> List.find(row -> row#name == name) |> Option.map(row -> row#act)

    def probeNamed(p: PartsOf[w, ef], name: String): Option[Probe[w]] =
        tableIn(p)#probes |> List.find(row -> row#name == name) |> Option.map(row -> row#read)

    def remoteIn(p: PartsOf[w, ef]): List[(String, (Map[String, String], w) -> Result[String, w] \ {Fs.FileRead})] = partsRec(p)#remoteHandlers
    def closeIn(p: PartsOf[w, ef]): Option[w -> w \ ef] = partsRec(p)#closeRequest
    def fingerprintIn(p: PartsOf[w, ef]): Option[w -> String] = partsRec(p)#fingerprint
    def statusIn(p: PartsOf[w, ef]): Option[w -> String \ ef] = partsRec(p)#statusLine

    /// reload の行: "key" = reloadOn の関数・それ以外 = そのパスの watchFile の関数。
    def reloadWorld(p: PartsOf[w, ef], target: String, world: w): w \ Fs.FileRead =
        let r = partsRec(p);
        match target {
            case "key" => match r#reload {
                case Some((_, reloadAll)) => reloadAll(world)
                case None                 => world
            }
            case path => r#watch |> List.foldLeft((acc, entry) -> {
                let (watched, f) = entry;
                if (watched == path) f(acc) else acc
            }, world)
        }

    /// 返事を待っている押し方: 押した行・押す前の番号・まだ離していない物（None = 離し終えて、固定刻みで持ち越した押した瞬間が消化されるのを待つ）。
    type alias Awaiting = { line = Line, seq = Int64, release = Option[Pressed] }

    /// 押した物（キーと左ボタン）。どれも離れたフレームが「離したフレーム」。
    type alias Pressed = { keys = Set[Key], button = Bool }

    /// 止まる理由: そこまでの PlayState・行・理由・見た値（失敗の知らせに使った問いの式。無ければ空）。
    // WhyNot: record にしない — PlayState と Line を抱えた record の型が、止まる所を書くたびに w に多相な def の Monomorph に載る。
    enum Stop[w] {
        case Stop(PlayState[w], Line, String, String)
    }

    def halt(c: PlayState[w], at: Line, why: String): Result[Stop[w], PlayState[w]] = Err(Stop.Stop(c, at, why, ""))

    /// 行の手の付け足し（Opt）。
    // WhyNot: Opt の record のまま frames・advance・press に渡さない — 17 欄の型が w に多相な def の Monomorph に載る。
    enum OptOf(Opt)

    def optRec(o: OptOf): Opt = match o { case OptOf.OptOf(x) => x }
    def noOptOf(): OptOf = OptOf.OptOf(noOpt())

    /// ns（フレームごとの経過ナノ秒）を書いた行か。
    def isRaw(o: OptOf): Bool = not List.isEmpty(optRec(o)#ns)

    /// 2 フレーム目からの付け足し（押した瞬間・クリック・動きは 1 フレーム目だけ）。
    def laterOpt(o: OptOf): OptOf = OptOf.OptOf({ pressed = None, click = None, moved = None | optRec(o) })

    /// 点を押すなら、そこへマウスを置いて左ボタンを押す付け足し。
    def clickOpt(target: Target, o: OptOf): OptOf = match target {
        case Target.Point(x, y) => OptOf.OptOf({ at = Some({ x = x, y = y }), mouse = true | optRec(o) })
        case _                  => o
    }

    def isPoint(target: Target): Bool = match target {
        case Target.Point(_, _) => true
        case _                  => false
    }

    /// index 番目のフレームの経過秒（ns・dt が無ければ fallback）。
    def dtAt(o: OptOf, index: Int32, fallback: Float64): Float64 =
        let opt = optRec(o);
        match List.nth(index, opt#ns) {
            case Some(nanos) => Int64.toFloat64(nanos) / 1000000000.0
            case None        => opt#dt |> Option.map(roundToNanos) |> Option.getWithDefault(fallback)
        }

    /// 手順を流す。start = 最初の手が start でない時に使う World と持ち越し（/step は走っている World、
    /// ファイルの flow は先頭の始まり）。tap・hold は ready on なら入力を受けられるまで待ち、返事を確かめる。
    /// saveload の行は World を替えない（読み直して比べるのは make flow の Flow.SaveLoad だけ）。
    pub def play(app: App.App[w, ef], setup: Setup, script: Script,
                 start: { world = w, state = App.StepState }): Result[Failure[w], Outcome[w]] \ ef + Fs.FileRead =
        playWith(app, setup, script, start, SaveLoadPass.Skip)

    /// play と同じ。pass = Reload なら saveload の行でセーブ → 読み直した World へ差し替える。
    pub def playWith(app: App.App[w, ef], setup: Setup, script: Script,
                     start: { world = w, state = App.StepState }, pass: SaveLoadPass): Result[Failure[w], Outcome[w]] \ ef + Fs.FileRead =
        let ctx = ctxOf(app, setup, script, pass);
        let stepped = script#lines |> List.foldLeft((acc, line) -> lineStep(ctx, acc, line), Ok(beginAt(start)));
        match stepped |> Result.flatMap(c -> finished(ctx, c)) {
            case Ok(c)     => Ok(outcomeOf(ctx, c))
            case Err(stop) => Err(failureOf(ctx, stop))
        }

    def ctxOf(app: App.App[w, ef], setup: Setup, script: Script, pass: SaveLoadPass): Ctx[w, ef] \ ef + Fs.FileRead =
        let fresh = if (pass == SaveLoadPass.Reload) Some(App.freshWorld(app, setup#design)) else None;
        Ctx.Ctx({ app = app, setup = setup, dt = frameDtOf(script), readyOn = isReadyOn(script), fresh = fresh, parts = partsOf(app) })

    /// ready off だけが「書いたフレームでそのまま押し、確かめない」。待つのは ready を、確かめるのは replies を宣言したゲームだけ。
    def isReadyOn(script: Script): Bool = script#ready |> Option.getWithDefault(true)
    def frameDtOf(script: Script): Float64 = roundToNanos(if (script#fps > 0.0) 1.0 / script#fps else 1.0 / 60.0)

    /// 行 1 つ: 前の押し方の返事を確かめてから流す（止まっていればそのまま）。
    def lineStep(ctx: Ctx[w, ef], acc: Result[Stop[w], PlayState[w]], line: Line): Result[Stop[w], PlayState[w]] \ ef + Fs.FileRead =
        match acc {
            case Err(stop) => Err(stop)
            case Ok(c)     => match settleBefore(ctx, line, c) {
                case Err(stop)   => Err(stop)
                case Ok(settled) => runLine(ctx, line, settled)
            }
        }

    /// 手順の終わり: 離し終えて返事を待っている押し方の番号が進んでいなければ失敗。
    // WhyNot: 離す前に終わった押し方を失敗にしない — 離した時に受けるゲームでは、まだ受けていないだけで誤りとは言えない（notes で知らせる）。
    def finished(ctx: Ctx[w, ef], c: PlayState[w]): Result[Stop[w], PlayState[w]] =
        match releasedWait(restIn(c)) {
            case Some(at) if not answered(ctx, c) => halt(c, at, unansweredWhy())
            case _ => Ok(c)
        }

    def failureOf(ctx: Ctx[w, ef], stop: Stop[w]): Failure[w] \ ef =
        let Stop.Stop(cursor, at, why, seen) = stop;
        { at = at, frame = countIn(restIn(cursor)), why = why, seen = seenOf(ctx, seen, worldIn(cursor)), upTo = outcomeOf(ctx, cursor) }

    def outcomeOf(ctx: Ctx[w, ef], c: PlayState[w]): Outcome[w] =
        let rest = restIn(c);
        { frames = playedIn(c), marks = marksIn(rest), starts = startsIn(rest),
          last = worldIn(c), state = stateIn(rest), notes = unjudgedNotes(ctx, c) }

    /// fresh = 読み直す流れの起動したての World（load に渡す）。None なら saveload の行で読み直さない。
    type alias CtxRec[w: Type, ef: Eff] = { app = App.App[w, ef], setup = Setup, dt = Float64, readyOn = Bool, fresh = Option[w], parts = PartsOf[w, ef] }

    // WhyNot: record のまま行ごとの def に渡さない — `ctx#欄` と読む式ごとに 6 欄の型の木が w と ef ごとの Monomorph に載る。
    enum Ctx[w: Type, ef: Eff](CtxRec[w, ef])

    def ctxRec(ctx: Ctx[w, ef]): CtxRec[w, ef] = match ctx { case Ctx.Ctx(r) => r }
    def appIn(ctx: Ctx[w, ef]): App.App[w, ef] = ctxRec(ctx)#app
    def designIn(ctx: Ctx[w, ef]): Vec2.Vec2 = ctxRec(ctx)#setup#design
    def limitIn(ctx: Ctx[w, ef]): Int32 = ctxRec(ctx)#setup#limit
    def dtIn(ctx: Ctx[w, ef]): Float64 = ctxRec(ctx)#dt
    def readyOnIn(ctx: Ctx[w, ef]): Bool = ctxRec(ctx)#readyOn
    def freshIn(ctx: Ctx[w, ef]): Option[w] = ctxRec(ctx)#fresh
    def partsIn(ctx: Ctx[w, ef]): PartsOf[w, ef] = ctxRec(ctx)#parts

    /// 前の押し方の返事を、この行が押す・World を差し替える前に確かめる（それ以外の行はそのまま）。
    /// 押したフレームで返事が無く、固定刻みで持ち越した押した瞬間も残っていない押し方だけが対象で、まだ押していれば失敗、離すだけなら離すフレームを 1 つ進めて確かめる。
    // WhyNot: 離すのを次の押し方の 1 フレーム目に任せない — 次の押し方の返事を前の押し方の返事と取り違えて、両方が偽の合格になる。
    // WhyNot: 持ち越した押した瞬間が残っている押し方には挟まない — 押したフレームで失敗にならなかった押し方で、挟むと今通っている flow のフレーム数が変わる。
    def settleBefore(ctx: Ctx[w, ef], line: Line, c: PlayState[w]): Result[Stop[w], PlayState[w]] \ ef =
        match outstandingRelease(restIn(c)) {
            case Some((at, held)) if jumpsOver(line#step) and not answered(ctx, c) =>
                if (held) halt(c, at, unansweredWhy())
                else frames(ctx, line, 1, Set.empty(), noOptOf(), c)
            case _ => Ok(c)
        }

    def unansweredWhy(): String = "押したが受け付けられなかった（返事の番号が進まない）"

    /// 押す・World を差し替える手か（settleBefore が前の押し方の返事を確かめる手）。
    def jumpsOver(step: Step): Bool = match step {
        case Step.Tap(_, _)           => true
        case Step.Hold(_, _, _)       => true
        case Step.Drive(_, _, _)      => true
        case Step.Start(_, _, _)      => true
        case Step.Rewind(_)           => true
        case Step.Reload(_, _)        => true
        case Step.Request(_, _, _)    => true
        case Step.Close               => true
        case Step.SaveLoad            => true
        case _                        => false
    }

    /// 返事を待っている押し方の物を、手がまだ押しっぱなしにしているか（hold <対象> の release 前）。
    def isHeld(wait: Awaiting, hand: Hand): Bool =
        wait#release |> Option.exists(p -> not Set.isEmpty(Set.intersection(p#keys, hand#held)) or (p#button and hand#button))

    def runLine(ctx: Ctx[w, ef], line: Line, c: PlayState[w]): Result[Stop[w], PlayState[w]] \ ef + Fs.FileRead =
        match line#step {
            case Step.Start(name, args, files)     => startLine(ctx, line, name, args, files, c)
            case Step.Tap(target, opt)             => press(ctx, line, target, None, OptOf.OptOf(opt), c)
            case Step.Hold(target, span, opt)      => press(ctx, line, target, Some(span), OptOf.OptOf(opt), c)
            case Step.Release(target, opt)         => releaseLine(ctx, line, target, OptOf.OptOf(opt), c)
            case Step.Wait(span, opt)              => frames(ctx, line, countOf(dtIn(ctx), span, OptOf.OptOf(opt)), Set.empty(), OptOf.OptOf(opt), c)
            case Step.Until(expr, max)             => waitFor(ctx, line, None, expr, framesIn(dtIn(ctx), max), c)
            case Step.Drive(name, expr, max)       =>
                match driveNamed(partsIn(ctx), name) {
                    case None      => halt(c, line, noDriveWhy(name))
                    case Some(act) => waitFor(ctx, line, Some(act), expr, framesIn(dtIn(ctx), max), c)
                }
            case Step.Expect(expr)                 =>
                if (holdsWith(appIn(ctx), partsIn(ctx), expr, worldIn(c))) Ok(c)
                else Err(Stop.Stop(c, line, expectWhy(expr), showExpr(expr)))
            case Step.Mark(name)                   => Ok(withRest(c, marked(restIn(c), name)))
            case Step.Reload(target, files)        =>
                // 履歴（rewind が戻る先）には触らない —— 実機の履歴に積まれるのは、進めた後の World だけ。
                Ok(withWorld(c, reloadLine(partsIn(ctx), target, files, worldIn(c))))
            case Step.Request(path, params, files) => requestLine(ctx, line, path, params, files, c)
            case Step.Close                        => match closeIn(partsIn(ctx)) {
                case Some(f) => Ok(withWorld(c, f(worldIn(c))))
                case None    => Ok(c)
            }
            case Step.SaveLoad                     => saveLoadLine(ctx, line, c)
            case Step.Rewind(back)                 => match rewoundBy(c, back) {
                case Some(rewound) => Ok(rewound)
                case None          => halt(c, line, noHistoryWhy(back))
            }
        }

    def startLine(ctx: Ctx[w, ef], line: Line, name: String, args: Map[String, String], files: Map[String, File],
                  c: PlayState[w]): Result[Stop[w], PlayState[w]] \ ef + Fs.FileRead =
        match withServedFiles(files, () -> App.buildStart(appIn(ctx), designIn(ctx), name, args)) {
            case Err(why)  => halt(c, line, why)
            case Ok(world) => Ok(restartedWith(c, world, restarted(restIn(c), name)))
        }

    def releaseLine(ctx: Ctx[w, ef], line: Line, target: Target, o: OptOf, c: PlayState[w]): Result[Stop[w], PlayState[w]] \ ef =
        let rest = releasedKeys(restIn(c), keysOf(ctx, target, worldIn(c)), isPoint(target));
        frames(ctx, line, countOf(dtIn(ctx), Span.Frames(1), o), Set.empty(), o, withRest(c, rest))

    def reloadLine(parts: PartsOf[w, ef], target: String, files: Map[String, File], world: w): w \ Fs.FileRead =
        withServedFiles(files, () -> reloadWorld(parts, target, world))

    def requestLine(ctx: Ctx[w, ef], line: Line, path: String, params: Map[String, String], files: Map[String, File],
                    c: PlayState[w]): Result[Stop[w], PlayState[w]] \ Fs.FileRead =
        match App.RemoteDebug.findRoute(path, remoteIn(partsIn(ctx))) {
            case None        => halt(c, line, noRouteWhy(path))
            case Some(apply) =>
                match withServedFiles(files, () -> apply(params, worldIn(c))) {
                    case Ok(changed) => Ok(withWorld(c, changed))
                    case Err(why)    => halt(c, line, requestWhy(path, why))
                }
        }

    def noDriveWhy(name: String): String = "操作 '${name}' は表に無い"
    def expectWhy(expr: Expr): String = "expect が立たない: ${showExpr(expr)}"
    def noRouteWhy(path: String): String = "onRequest のルート '${path}' が無い"
    def requestWhy(path: String, why: String): String = "onRequest '${path}': ${why}"
    def noHistoryWhy(back: Int32): String = "rewind ${Int32.toString(back)}: そこまでの履歴が無い"

    /// saveload の行。押しっぱなしの物があれば止める。ctx の fresh が Some（読み直す流れ）なら roundTrip の World へ差し替える。
    /// 返事待ちと履歴は読み直すかによらず切る（2 本の流れで同じに扱う。rewind は saveload より前へ戻れない）。
    // WhyNot: 返事待ちを持ち越さない — 読み直した World の返事の番号は前の World の続きでなく、次の押し方で偽の赤になる（start と同じ）。
    // WhyNot: 持ち越し（state）は替えない — 替えると読み直さない流れと刻みがずれる。
    def saveLoadLine(ctx: Ctx[w, ef], line: Line, c: PlayState[w]): Result[Stop[w], PlayState[w]] =
        let rest = restIn(c);
        if (isHolding(rest)) Err(Stop.Stop(c, line, saveLoadWhy("押しっぱなしの物がある（release してから書く）"), ""))
        else match (freshIn(ctx), tripIn(partsIn(ctx))) {
            case (None, _)               => Ok(restartedWith(c, worldIn(c), cutAwaiting(rest)))
            case (Some(_), None)         => Err(Stop.Stop(c, line, saveLoadWhy("表（App.withFlow）に saveRoundTrip が無い"), ""))
            case (Some(fresh), Some(rt)) => match roundTrip(rt, worldIn(c), fresh) {
                case Ok(loaded) => Ok(restartedWith(c, loaded, cutAwaiting(rest)))
                case Err(why)   => Err(Stop.Stop(c, line, saveLoadWhy(why), ""))
            }
        }

    def saveLoadWhy(why: String): String = "saveload: ${why}"

    /// 今の World をセーブの字にし、その字と起動したての World から読み直した World。読み直した World をもう一度書いた字が元と違えば Err（違うキーを言う）。
    def roundTrip(trip: SaveRoundTrip[w], world: w, fresh: w): Result[String, w] =
        forM (
            text   <- (trip#save)(world) |> Option.toOk("この場面ではセーブを書かない（save が None）");
            loaded <- (trip#load)(text, fresh) |> Result.mapErr(why -> "読めない（${why}）");
            again  <- (trip#save)(loaded) |> Option.toOk("読み直した World がセーブを書かない（save が None）");
            _      <- if (again == text) Ok(()) else Err("読み直してすぐ書いたセーブが元と違う: ${Flow.SaveLoad.diffText(text, again)}")
        ) yield loaded

    /// tap（span = None）と hold（span = Some(長さか release まで)）。ready on なら入力を受けられるまで待ち（10 秒まで）、
    /// 押してから離したフレームの後までに返事の番号が進んだかを見る（離したフレームは次の手が進める。
    /// 固定刻みで押した瞬間が取り置かれている間は、消化されるまで待つ）。
    // WhyNot: 押す・離す・押しっぱなし・返事の確かめを 1 つの本文に Result.flatMap の閉包で並べない・下の def をインライン展開させない —
    //   press は w と ef に多相で、閉包と untilReady などを開いた本文が Optimizer で w と ef ごとに作り直される。
    def press(ctx: Ctx[w, ef], line: Line, target: Target, span: Option[Option[Span]], opt: OptOf,
              c0: PlayState[w]): Result[Stop[w], PlayState[w]] \ ef =
        let raw = isRaw(opt);
        let checked = readyOnIn(ctx) and not raw;
        let readied = if (checked) untilReady(ctx, line, c0) else Ok(c0);
        match readied {
            case Err(stop) => Err(stop)
            case Ok(c)     =>
                let keys = keysOf(ctx, target, worldIn(c));
                let clicking = isPoint(target);
                if (not clicking and Set.isEmpty(keys)) halt(c, line, noKeysWhy(target))
                else pressKeys(ctx, line, Pressing.Pressing({ keys = keys, button = clicking }, raw, checked), span, clickOpt(target, opt), c)
        }

    /// 押す物（キーと左ボタン）・ns を書いた行か・返事を確かめるか。
    enum Pressing(Pressed, Bool, Bool)

    /// press の、押す物が決まった後: 要れば離すフレームを挟んで押し、span だけ押しっぱなしにし、返事待ちを置く。
    @DontInline
    def pressKeys(ctx: Ctx[w, ef], line: Line, pressing: Pressing, span: Option[Option[Span]], pressOpt: OptOf,
                  c: PlayState[w]): Result[Stop[w], PlayState[w]] \ ef =
        let Pressing.Pressing(pressed, raw, checked) = pressing;
        let keys = pressed#keys;
        let clicking = pressed#button;
        let first = countOf(dtIn(ctx), Span.Frames(1), pressOpt);
        // 前のフレームで押していた物をもう一度押すなら、間に離すフレームを 1 つ挟む（実機でも離さずに 2 回は押せない）。
        let released = if (raw or not downBefore(restIn(c), keys, clicking)) Ok(c)
                       else frames(ctx, line, 1, Set.empty(), noOptOf(), withRest(c, releasedKeys(restIn(c), keys, clicking)));
        match released {
            case Err(stop) => Err(stop)
            case Ok(gap)   =>
                let replies = repliesIn(partsIn(ctx));
                // 返事の番号は、押すフレームの直前の World で取る（離すフレームと前の tap の返事の後）。
                // 離したフレームの次でも番号が進まないゲーム（入力を 1 フレーム遅れて処理する物）は、ready off で書く。
                let before = replyOf(replies, worldIn(gap));
                let held = match frames(ctx, line, first, keys, pressOpt, gap) {
                    case Err(stop) => Err(stop)
                    case Ok(after) => holdFor(ctx, line, span, keys, clicking, restIn(c), after)
                };
                // WhyNot: ここで失敗にしない — 離した時に受けるゲーム（点のタップを離した時にタップか払いかを決める物）は、
                // 離したフレームまで番号が進まない。判定は advance が離したフレームの後にする。
                match (held, before) {
                    case (Ok(after), Some(seq)) if checked =>
                        if (Some(seq) != replyOf(replies, worldIn(after))) Ok(after)
                        else Ok(withRest(after, awaitRelease(restIn(after), line, seq, keys, clicking)))
                    case _ => held
                }
        }

    /// 押したフレームの後: span = None は離した物として、Some(None) は release まで、Some(Some(長さ)) はその長さだけ押しっぱなし。
    /// prior = 押す前の手（長さのある hold の後に戻す）。
    @DontInline
    def holdFor(ctx: Ctx[w, ef], line: Line, span: Option[Option[Span]], keys: Set[Key], clicking: Bool, prior: RestOf,
                after: PlayState[w]): Result[Stop[w], PlayState[w]] \ ef =
        match span {
            case None               => Ok(after)
            case Some(None)         => Ok(withRest(after, heldKeys(restIn(after), keys, clicking)))
            case Some(Some(length)) =>
                match frames(ctx, line, countOf(dtIn(ctx), length, noOptOf()) - 1, Set.empty(), noOptOf(),
                             withRest(after, heldKeys(restIn(after), keys, clicking))) {
                    case Ok(done)  => Ok(withRest(done, restored(restIn(done), prior, keys, clicking)))
                    case Err(stop) => Err(stop)
                }
        }

    def replyOf(replies: Option[w -> Int64], world: w): Option[Int64] = match replies {
        case Some(f) => Some(f(world))
        case None    => None
    }

    def noKeysWhy(target: Target): String = "${showTarget(target)} にキーが無い（表の役か、キーの名前）"

    /// 入力を受けられるまで（ready が Ready になるまで）何も触らずに待つ。今の World で問う（1 フレーム遅れてよい）。
    @DontInline
    def untilReady(ctx: Ctx[w, ef], line: Line, c0: PlayState[w]): Result[Stop[w], PlayState[w]] \ ef =
        match readyIn(partsIn(ctx)) {
            case None => Ok(c0)
            case Some(readyOf) =>
                def loop(left: Int32, c: PlayState[w]): Result[Stop[w], PlayState[w]] \ ef = match readyOf(worldIn(c)) {
                    case Ready.Ready => Ok(c)
                    case Ready.Busy(why) =>
                        if (left <= 0) halt(c, line, notReadyWhy(why))
                        else match frames(ctx, line, 1, Set.empty(), noOptOf(), c) {
                            case Ok(next)  => loop(left - 1, next)
                            case Err(stop) => Err(stop)
                        }
                };
                loop(framesIn(dtIn(ctx), 10.0), c0)
        }

    def notReadyWhy(why: String): String = "押せるようにならなかった（10 秒・${why}）"

    /// 問いが立つまで回す（立っていれば 1 フレームも使わない）。drive があれば毎フレーム押すかを決めさせる。
    def waitFor(ctx: Ctx[w, ef], line: Line, drive: Option[(Float64, w) -> DriveAct], expr: Expr, max: Int32,
                c0: PlayState[w]): Result[Stop[w], PlayState[w]] \ ef =
        let dt = dtIn(ctx);
        def loop(left: Int32, waited: Float64, c: PlayState[w]): Result[Stop[w], PlayState[w]] \ ef =
            if (holdsWith(appIn(ctx), partsIn(ctx), expr, worldIn(c))) Ok(c)
            else if (left <= 0) Err(Stop.Stop(c, line, maxWhy(max, expr), showExpr(expr)))
            else {
                let act = match drive {
                    case None         => DriveAct.Idle
                    case Some(decide) => decide(waited, worldIn(c))
                };
                let (keys, nextWaited) = match act {
                    case DriveAct.Tap(role) =>
                        let roleKeys = keysOf(ctx, Target.Role(role), worldIn(c));
                        // 前のフレームで押していたなら、まず離すフレーム（次の回でもう一度決めさせる）。
                        if (downBefore(restIn(c), roleKeys, false)) (Set.empty(), waited + dt) else (roleKeys, 0.0)
                    case DriveAct.Restart => (Set.empty(), 0.0)
                    case DriveAct.Idle    => (Set.empty(), waited + dt)
                };
                match frames(ctx, line, 1, keys, noOptOf(), c) {
                    case Ok(next)  => loop(left - 1, nextWaited, next)
                    case Err(stop) => Err(stop)
                }
            };
        loop(max, 0.0, c0)

    def maxWhy(max: Int32, expr: Expr): String = "待ちが max（${Int32.toString(max)} フレーム）に当たった: ${showExpr(expr)}"

    /// n フレーム進める。1 フレーム目だけ extra（押す物）を足し、opt の ns があればフレームごとの経過秒にする。
    // WhyNot: 呼び手へインライン展開させない — 畳み込みの閉包ごと press・waitFor などへ何度も開かれ、Optimizer で w と ef ごとに重い。
    @DontInline
    def frames(ctx: Ctx[w, ef], line: Line, n: Int32, extra: Set[Key], opt: OptOf, c: PlayState[w]): Result[Stop[w], PlayState[w]] \ ef =
        List.range(0, n) |> List.foldLeft((acc, index) -> match acc {
            case Err(stop) => Err(stop)
            case Ok(cur)   => advance(ctx, line, dtAt(opt, index, dtIn(ctx)), extraAt(index, extra), optAt(index, opt), cur)
        }, Ok(c))

    def extraAt(index: Int32, extra: Set[Key]): Set[Key] = if (index == 0) extra else Set.empty()
    def optAt(index: Int32, opt: OptOf): OptOf = if (index == 0) opt else laterOpt(opt)

    /// 1 フレーム: 手の様子と opt から Frame を組み、App.traceFrame（実機と同じ 1 フレーム）で進める。
    def advance(ctx: Ctx[w, ef], line: Line, dt: Float64, extra: Set[Key], opt: OptOf, c: PlayState[w]): Result[Stop[w], PlayState[w]] \ ef =
        let limit = limitIn(ctx);
        let rest = restIn(c);
        if (countIn(rest) >= limit)
            halt(c, line, limitWhy(limit))
        else {
            let (frame, handed) = frameOf(designIn(ctx), dt, extra, opt, rest);
            let (played, after, state) = traceOnce(appIn(ctx), frame, stateIn(rest), worldIn(c));
            let next = steppedTo(c, played, after, framed(handed, state));
            match judged(restIn(next), answered(ctx, next)) {
                case Ok(judgedRest) => Ok(withRest(next, judgedRest))
                case Err(at)        => halt(next, at, unansweredWhy())
            }
        }

    def limitWhy(limit: Int32): String = "フレームの上限（${Int32.toString(limit)}）に当たった"

    enum FrameOf(App.Frame)

    /// App.traceFrame で 1 フレーム進めた記録・後の World・後の持ち越し。
    // WhyNot: advance の中で traceFrame を呼ばない — TraceStep と App.Frame の record の型が advance の式ごとに Monomorph で作り直される。
    def traceOnce(app: App.App[w, ef], frame: FrameOf, state: App.StepState, world: w): (PlayedOf[w], w, App.StepState) \ ef =
        let FrameOf.FrameOf(f) = frame;
        let (step, next) = App.traceFrame(app, f, state, world);
        (PlayedOf.PlayedOf({ step = step, state = next }), step#after, next)

    /// 手の様子と opt から 1 フレームの Frame と、そのフレームの後の手の様子にした rest を組む。
    // WhyNot: advance の中で組まない — advance は w に多相で、App.Frame の record の式が w ごとに Monomorph で作り直される。
    def frameOf(design: Vec2.Vec2, dt: Float64, extra: Set[Key], o: OptOf, r: RestOf): (FrameOf, RestOf) =
            let opt = optRec(o);
            let rec = restRec(r);
            let hand = rec#hand;
            let down = opt#keys |> Option.getWithDefault(Set.union(hand#held, extra));
            let cursor = opt#at |> Option.getWithDefault(hand#cursor);
            let button = opt#mouse or hand#button;
            let derivedClicks = Set.difference(opt#otherButtons, hand#prevOtherButtons);
            let leftClicked = opt#click |> Option.getWithDefault(button and not hand#prevButton);
            let otherClicks = opt#otherClicks |> Option.getWithDefault(derivedClicks);
            let moved = hand#prevCursor |> Option.exists(p -> p#x != cursor#x or p#y != cursor#y);
            let focused = opt#focus |> Option.getWithDefault(hand#focused);
            let padKind = if (Option.nonEmpty(opt#padKind)) opt#padKind else hand#padKind;
            let frame = { down = down,
                          justPressed = opt#pressed |> Option.getWithDefault(Set.difference(down, hand#prevDown)),
                          dt = dt, viewport = design, cursor = cursor,
                          mouseDown = button,
                          mouseClicked = leftClicked,
                          mouseButtons = withLeft(button, opt#otherButtons),
                          mouseClickedButtons = withLeft(leftClicked, otherClicks),
                          mouseMoved = opt#moved |> Option.getWithDefault(moved),
                          wheel = opt#wheel, padTouched = opt#pad,
                          leftStick = opt#lstick, rightStick = opt#rstick,
                          padKind = padKind |> Option.getWithDefault(padKindOf(opt#pad)),
                          windowFocused = focused,
                          mouseDelta = opt#look |> Option.getWithDefault(App.Internal.Frame.cursorDelta(hand#prevCursor, cursor))
                          | App.emptyFrame() };
            let nextHand = { cursor = cursor, prevDown = down, prevButton = button, prevOtherButtons = opt#otherButtons, prevCursor = Some(cursor),
                             held = opt#keys |> Option.getWithDefault(hand#held), focused = focused, padKind = padKind | hand };
            (FrameOf.FrameOf(frame), RestOf.RestOf({ hand = nextHand | rec }))

    /// others（右と中）に、left が真なら左を足した集合。
    def withLeft(left: Bool, others: Set[GameEngine.MouseButton]): Set[GameEngine.MouseButton] =
        if (left) Set.insert(GameEngine.MouseButton.Left, others) else others

    /// flow のマウスのボタンの名前（left・right・middle）→ ボタン。
    pub def mouseButtonOf(name: String): Option[GameEngine.MouseButton] = match name {
        case "left"   => Some(GameEngine.MouseButton.Left)
        case "right"  => Some(GameEngine.MouseButton.Right)
        case "middle" => Some(GameEngine.MouseButton.Middle)
        case _        => None
    }

    /// ボタン → flow の名前（mouseButtonOf の逆）。
    pub def mouseButtonName(button: GameEngine.MouseButton): String = match button {
        case GameEngine.MouseButton.Left   => "left"
        case GameEngine.MouseButton.Right  => "right"
        case GameEngine.MouseButton.Middle => "middle"
    }

    /// 経過秒をナノ秒の整数に丸める。実機の経過秒もナノ秒から来るので、flow で流したフレームを記録して
    /// 再生しても同じ秒になる（1/60 秒のまま流すと、記録のナノ秒と時計が少しずつずれて指紋が合わない）。
    pub def roundToNanos(secs: Float64): Float64 =
        Float64.round(secs * 1000000000.0) / 1000000000.0

    /// 返事を待っている押し方の番号が進んだか。
    def answered(ctx: Ctx[w, ef], c: PlayState[w]): Bool =
        match (awaitedSeq(restIn(c)), repliesIn(partsIn(ctx))) {
            case (Some(seq), Some(f)) => f(worldIn(c)) != seq
            case _                    => true
        }

    /// 離す前に手順が終わって返事を確かめられなかった押し方の知らせ（無ければ空）。
    def unjudgedNotes(ctx: Ctx[w, ef], c: PlayState[w]): List[String] =
        match unreleasedWait(restIn(c)) {
            case Some(at) if not answered(ctx, c) => unjudgedNote(at) :: Nil
            case _ => Nil
        }

    /// 固定刻みで取り置いた押した瞬間が残っていないか（残っている間は、次のフレームで系に届く）。
    def isSettled(state: App.StepState): Bool =
        Set.isEmpty(state#pending#justPressed) and not state#pending#mouseClicked and Set.isEmpty(state#pending#mouseClickedButtons)

    def countOf(dt: Float64, span: Span, o: OptOf): Int32 =
        let ns = optRec(o)#ns;
        if (not List.isEmpty(ns)) List.length(ns)
        else match span {
            case Span.Secs(secs) => framesIn(dt, secs)
            case Span.Frames(n)  => n
        }

    def framesIn(dt: Float64, secs: Float64): Int32 =
        Float64.tryToInt32(Float64.round(secs / dt)) |> Option.getWithDefault(0)

    /// 押すキー: 役なら表の先頭のキー（いまの World の表）・キーならそのまま・点なら無し。
    def keysOf(ctx: Ctx[w, ef], target: Target, world: w): Set[Key] =
        match target {
            case Target.Role(name) =>
                let roles = rolesIn(partsIn(ctx));
                roles(world) |> List.find(entry -> snd(entry) == name) |> Option.map(entry -> Set#{fst(entry)})
                    |> Option.getWithDefault(Set.empty())
            case Target.Keys(keys)  => keys
            case Target.Point(_, _) => Set.empty()
        }

    /// files を読ませる Fs.FileRead で f を流す（記録の再生。載っていないパスは本物のファイルを読む）。
    def withServedFiles(files: Map[String, File], f: Unit -> a \ ef): a \ ef + Fs.FileRead =
        if (Map.isEmpty(files)) f()
        else run { f() } with handler Fs.FileRead {
            def read(path, k) = match Map.get(path, files) {
                case Some(File.Text(text)) => k(Ok(text))
                case Some(File.Missing)    => k(Err(IoError.IoError(IoError.ErrorKind.NotFound, path)))
                case None                  => k(Fs.FileRead.read(path))
            }
            def readLines(path, k) = match Map.get(path, files) {
                case Some(File.Text(text)) => k(Ok(TextSplit.lines(text)))
                case Some(File.Missing)    => k(Err(IoError.IoError(IoError.ErrorKind.NotFound, path)))
                case None                  => k(Fs.FileRead.readLines(path))
            }
            def readBytes(path, k) = match Map.get(path, files) {
                case Some(File.Text(text)) => k(Ok(String.toBytes(text)))
                case Some(File.Missing)    => k(Err(IoError.IoError(IoError.ErrorKind.NotFound, path)))
                case None                  => k(Fs.FileRead.readBytes(path))
            }
        }

    // ── 問い ──

    /// 問いの式が今の World で立っているか。表に無い名前・型の違う比べは立たない（読み手と check が先に止める）。
    pub def holds(app: App.App[w, ef], expr: Expr, world: w): Bool = holdsWith(app, partsOf(app), expr, world)

    def holdsWith(app: App.App[w, ef], parts: PartsOf[w, ef], expr: Expr, world: w): Bool =
        match expr {
            case Expr.Not(inner)    => not holdsWith(app, parts, inner, world)
            case Expr.Both(a, b)    => holdsWith(app, parts, a, world) and holdsWith(app, parts, b, world)
            case Expr.Name(name)    => match valueWith(app, parts, name, world) {
                case Some(Value.Flag(on)) => on
                case _                    => false
            }
            case Expr.Compare(name, cmp, text) => match valueWith(app, parts, name, world) {
                case Some(Value.Num(x)) => match Float64.fromString(text) {
                    case Some(y) => compareNum(cmp, x, y)
                    case None    => false
                }
                case Some(Value.Text(x)) => match cmp {
                    case Cmp.Same   => x == text
                    case Cmp.Differ => x != text
                    case _          => false
                }
                case Some(Value.Flag(on)) => match cmp {
                    case Cmp.Same   => "${on}" == text
                    case Cmp.Differ => "${on}" != text
                    case _          => false
                }
                case None => false
            }
        }

    def compareNum(cmp: Cmp, x: Float64, y: Float64): Bool = match cmp {
        case Cmp.Lt     => x < y
        case Cmp.Le     => x <= y
        case Cmp.Same   => x == y
        case Cmp.Ge     => x >= y
        case Cmp.Gt     => x > y
        case Cmp.Differ => x != y
    }

    /// 問いの今の値。
    pub enum Value with Eq, ToString {
        case Num(Float64)
        case Text(String)
        case Flag(Bool)
    }

    pub def valueOf(app: App.App[w, ef], name: String, world: w): Option[Value] = valueWith(app, partsOf(app), name, world)

    def valueWith(app: App.App[w, ef], parts: PartsOf[w, ef], name: String, world: w): Option[Value] =
        if (name == fingerprintProbe()) fingerprintIn(parts) |> Option.map(f -> Value.Text(fingerprintOf(f(world))))
        else if (name == worldProbe()) Some(Value.Text(WorldHash.sha256Of(App.summaryWorldOf(app, world))))
        else probeNamed(parts, name) |> Option.map(read -> match read {
            case Probe.Num(f)  => Value.Num(f(world))
            case Probe.Text(f) => Value.Text(f(world))
            case Probe.Flag(f) => Value.Flag(f(world))
        })

    /// 指紋の元の文字を 8 字の 16 進の指紋にする（記録の expect fp= と同じ物）。
    pub def fingerprintOf(text: String): String =
        let hash = Hash.hash(text);
        let unsigned = Int32.toInt64(hash) + (if (hash < 0) 4294967296i64 else 0i64);
        let (_, digits) = List.range(0, 8) |> List.foldLeft((acc, _) -> {
            let (rest, out) = acc;
            let digit = Int64.modulo(rest, 16i64) |> Int64.tryToInt32 |> Option.getWithDefault(0);
            (rest / 16i64, String.charAt(digit, "0123456789abcdef") :: out)
        }, (unsigned, Nil));
        digits |> List.map(Char.toString) |> String.intercalate("")

    /// 記録の行に載せるファイルの中身（UTF-8 の Base64。改行や空白を 1 語に収める）。
    pub def base64Encode(text: String): String =
        unsafe IO { JBase64.getEncoder().encodeToString(text.getBytes("UTF-8")) }

    /// base64Encode の逆（戻せなければ None）。
    pub def base64Decode(text: String): Option[String] =
        unsafe IO {
            try { Some(new JString(JBase64.getDecoder().decode(text), "UTF-8")) }
            catch { case _: IllegalArgumentException => None }
        }

    /// 式に出てくる名前の今の値（失敗の知らせ）と statusLine。
    def seenOf(ctx: Ctx[w, ef], exprText: String, world: w): String \ ef =
        let names = namesIn(exprText);
        let values = names |> List.map(name -> match valueWith(appIn(ctx), partsIn(ctx), name, world) {
            case Some(Value.Num(x))   => "${name}=${x}"
            case Some(Value.Text(x))  => "${name}=${x}"
            case Some(Value.Flag(on)) => "${name}=${on}"
            case None                 => "${name}=?"
        }) |> String.intercalate(" ");
        let status = match statusIn(partsIn(ctx)) {
            case Some(line) => line(world)
            case None       => ""
        };
        String.trim(values + (if (values != "" and status != "") " / " else "") + status)

    /// 式の文字から問いの名前を拾う（!・&・比べの記号の前）。
    def namesIn(text: String): List[String] =
        if (text == "") Nil
        else String.splitOn({substr = "&"}, text)
            |> List.map(part -> { let trimmed = String.trim(part); if (String.startsWith(prefix = "!", trimmed)) String.dropLeft(1, trimmed) else trimmed })
            |> List.map(part -> splitCompare(part) |> Option.map(match (name, _, _) -> name) |> Option.getWithDefault(part))
            |> List.distinct

    /// "lines>=4" を (名前, 比べ方, 値) に分ける。比べの記号が無ければ None。
    pub def splitCompare(text: String): Option[(String, Cmp, String)] =
        let ops = ("<=", Cmp.Le) :: (">=", Cmp.Ge) :: ("!=", Cmp.Differ) :: ("<", Cmp.Lt) :: (">", Cmp.Gt) :: ("=", Cmp.Same) :: Nil;
        let found = ops |> List.filterMap(entry -> {
            let (symbol, cmp) = entry;
            String.indexOfLeft({substr = symbol}, text) |> Option.map(i -> (i, symbol, cmp))
        });
        match found |> List.map(match (i, symbol, _) -> i * 10 - String.length(symbol)) |> List.minimum {
            case None => None
            case Some(best) => found |> List.find(match (i, symbol, _) -> i * 10 - String.length(symbol) == best)
                |> Option.map(match (i, symbol, cmp) -> (String.takeLeft(i, text), cmp, String.dropLeft(i + String.length(symbol), text)))
        }

    /// 式を書いた形に戻す（知らせ用）。
    pub def showExpr(expr: Expr): String = match expr {
        case Expr.Name(name)    => name
        case Expr.Not(inner)    => "!" + showExpr(inner)
        case Expr.Both(a, b)    => showExpr(a) + "&" + showExpr(b)
        case Expr.Compare(name, cmp, text) => name + cmpSymbol(cmp) + text
    }

    pub def cmpSymbol(cmp: Cmp): String = match cmp {
        case Cmp.Lt     => "<"
        case Cmp.Le     => "<="
        case Cmp.Same   => "="
        case Cmp.Ge     => ">="
        case Cmp.Gt     => ">"
        case Cmp.Differ => "!="
    }

    def showTarget(target: Target): String = match target {
        case Target.Role(name)  => "役 '${name}'"
        case Target.Keys(keys)  => "キー '${keys |> Set.toList |> List.map(k -> "${k}") |> String.intercalate(",")}'"
        case Target.Point(x, y) => "点 ${x},${y}"
    }
}
