// Flow — 1 行 1 手の手順書 e2e/<名前>.flow を、実機と同じ 1 フレーム（App.traceFrame）で流す実行器。
// e2e のテスト・動画の手順・遊んだ記録の再生（DEBUG の起動が debug/flow-record/latest.flow に書く）が同じ物を通る。
// 形は Maestro の flow に合わせた（手の語は閉じた一覧・別の flow は run で入れる）。設計のメモは docs/flow.md。
//
//   fps 60                          先頭の設定（fps・ready on|off・ゲームが宣言した設定 look night など）
//   start stack gap=0               始まりの登録簿（App.withStarts）の名前と引数。start のたびに World を作り直す
//   tap confirm                     1 フレーム押して離す（役の名前・キー Z,Enter・点 = クリック。点は 120,80・ui:名前・ui:名前/行・表の points の名前）
//   hold soft 0.5                   押しっぱなし（長さは秒か 30f。書かなければ release まで）
//   release soft
//   drag ui:card1 to ui:trash       点で押す → まっすぐ動かす → 離す（over <長さ> か speed <px/秒>。既定 0.3 秒）
//   move 200,100 over 1             マウスだけを動かす（押しっぱなしの物はそのまま。mouse=right は動かす間だけ押す）
//   wait 0.8                        何も触らない（押しっぱなしの物はそのまま）
//   until lines>=4 max 10           問いが立つまで待つ（max 秒は必須。当たったら失敗）
//   drive reader until choice max 60   名前付きの操作に任せて問いが立つまで
//   expect phase=GameOver           ここで立っていなければ失敗（フレームは使わない）
//   mark cleared                    ここのフレームに名前を付ける（動画の切り出しの印）
//   run open_menu.flow              別の flow をここに入れる（同じフォルダ・8 段まで）
//   saveload                        セーブ → 読み直し（docs/flow.md の「セーブの読み直しの門」）
//   walk landing max 20             一人称の体を場所へ歩かせる（詰まった・落ちたらその行で失敗。max は書かなければ 30 秒）
//   face tv                         向きだけ場所へ合わせる
//
// ゲームが出す表（App.withFlow）:
//   roles   = 役の名前 → キーの表（InputMap.Table[String]。表の先頭のキーを押す）
//   probes  = 問いの名前 → World から読む関数（Num・Text・Flag）
//   drives  = 名前付きの操作（待った秒と World → Tap(役)・Idle・Restart）
//   ready   = 入力を受けられるか（Ready・Busy(理由)）。宣言すると tap・hold の前に自動で待つ（ready off で止まる）
//   replies = 返事の通し番号（押して離した後に進まなければ、押した行の番号つきで失敗。ready off で止まる）
//   options = ヘッダの設定の名前と値の候補（値はこの実行器では使わず、動画を撮るゲームが読む）
//   saveRoundTrip = セーブを書く関数と読む関数（saveload の行が使う）
//   points  = 名前 → 画面の点（design 座標。今は無ければ None）。tap・hold・release・drag・move が名前で指す
//   walker  = 歩かせる体（姿勢・場所の表・前の役・向きの変え方。これがあると walk・face の行と問い near を書ける）
//
// 読む順: 表（Table）→ 手順（Script・Step）→ play（Outcome か Failure）。読み手は Flow.Parse、headless の入口は Flow.Cli。
pub mod Flow {
    use GameEngine.Key
    use Flow.Internal.Parts.{Ctx, compareNum, ctxOf, PartsOf, appIn, closeIn, designIn, driveNamed, dtIn, fingerprintIn, freshIn, limitIn, partsIn, partsOf,
        probeNamed, readyIn, readyOnIn, reloadWorld, remoteIn, repliesIn, rolesIn, statusIn, tableIn, tripIn, walkerIn}
    use Flow.Internal.Cursor.{PlayState, PlayedOf, beginAt, playedIn, restIn, restartedWith, rewoundBy, steppedTo, withRest, withWorld, worldIn}
    use Flow.Internal.Input.{FrameOf, OptOf, dtAt, frameOf, isRaw, laterOpt, noOptOf, optRec, withLeft, withServedFiles}
    use Flow.Internal.Walk
    use Flow.Internal.Rest.{Awaiting, Hand, Pressed, Rest, RestOf, awaitRelease, awaitedSeq, reloaded, buttonsIn, cursorIn, pointerHeld, pointerHoldIn, countIn, cutAwaiting, downBefore, framed, freshHand,
        heldKeys, isHolding, judged, jumped, marked, marksIn, noted, notesIn, outstandingRelease, releasedKeys, releasedWait, restFrom, restRec,
        restarted, restored, startsIn, stateIn, unjudgedNote, unreleasedWait}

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
        saveRoundTrip = Option[SaveRoundTrip[w]],
        walker = Option[Walker[w]],
        // flow の tap・drag・move が名前で指せる画面の点（design 座標。None = 今は無い）。
        points = List[(String, w -> Option[Vec2.Vec2])]
    }

    /// 一人称の体の今の様子。feet = 足元・facing = 水平の前の向き（y は見ない）・onFloor = 床に立っている。
    // WhyNot: yaw の数で受けない — 0 度がどちらを向くか・右回りで増えるかはゲームごとに違い、取り違えると逆へ回り続ける。
    pub type alias Pose = { feet = Vec3.Vec3, facing = Vec3.Vec3, onFloor = Bool }

    /// 歩いて行く先。at = 立つ点・radius = 着いたとみなす水平の半径（m）。
    pub type alias Place = { at = Vec3.Vec3, radius = Float64 }

    /// 向きの変え方。Keys(左の役, 右の役) = 押している間一定の速さで回るゲーム。右 = +Z を向いて +X の方へ回る向き。
    pub enum Turn with Eq, ToString {
        case Keys(String, String)
    }

    /// walk・face で歩かせる体。pose と places は World から読む（places は Doc から読めば保存即反映）。
    /// forward = 前へ歩く役・turn = 向きの変え方。歩かせるのはゲームの役のキーなので、プレイヤーと同じ移動（当たり・段差・坂）を通る。
    pub type alias Walker[w] = { pose = w -> Pose, places = w -> Map[String, Place], forward = String, turn = Turn }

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
        { roles = _ -> Nil, probes = Nil, drives = Nil, ready = None, replies = None, options = Nil, saveRoundTrip = None, walker = None, points = Nil }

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
        saveLoad = Bool,
        walker = Bool,
        places = List[String],
        points = List[String]
    }

    /// 手の語（閉じた一覧）。記録が書く語（reload・request・close・rewind）も同じ文法で読める。
    pub def verbs(): List[String] =
        "start" :: "tap" :: "hold" :: "release" :: "wait" :: "until" :: "drive" :: "expect" :: "mark" :: "run" ::
        "saveload" :: "reload" :: "request" :: "close" :: "rewind" :: "walk" :: "face" :: "drag" :: "move" :: Nil

    /// エンジンが持つ設定の語（ゲームの設定は Table#options）。
    pub def settings(): List[String] = "fps" :: "ready" :: Nil

    /// 指紋の問いの名前（App.withFingerprint を繋いだゲームだけ）。
    pub def fingerprintProbe(): String = "fp"

    /// World 全体の要約の問いの名前（WorldHash.sha256Of。どのゲームにもある）。遊んだ記録の最後の expect world= が使う。
    /// fp と同じく予約の名前: ゲームの問い（Table#probes）に world と付けると、こちらが先に引かれて隠れる。
    pub def worldProbe(): String = "world"

    /// 今いる場所の名前の問い（Table#walker を宣言したゲームだけ・どの場所にも入っていなければ -）。fp と同じく予約の名前。
    pub def nearProbe(): String = "near"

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
          saveLoad = Option.nonEmpty(table#saveRoundTrip),
          walker = Option.nonEmpty(table#walker),
          places = placeVocab(table, world),
          points = pointNames(table) }

    @DontInline
    def pointNames(table: Table[w]): List[String] = List.map(fst, table#points)

    @DontInline
    def roleNamesOf(table: Table[w], world: w): List[String] =
        let roles = table#roles;
        roles(world) |> List.map(snd) |> List.distinct

    def placeVocab(table: Table[w], world: w): List[String] = match table#walker {
        case Some(walker) => walker#places(world) |> Map.keysOf |> Set.toList
        case None         => Nil
    }

    @DontInline
    def probeVocab(table: Table[w]): List[(String, Kind, String)] =
        table#probes |> List.map(row -> (row#name, kindOf(row#read), row#doc))

    @DontInline
    def driveVocab(table: Table[w]): List[(String, String)] =
        table#drives |> List.map(row -> (row#name, row#doc))

    /// 始まりの登録簿の名前・説明・引数と、描き出しの場面（shot:<場面> の名前）の同じ物。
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

    /// Yarn.escape と同じ出力にする。engine_world の Flow が talk 側の Yarn へ向かないようにするための写し。
    def escapeJson(text: String): String =
        text |> String.replace(src = "\\", dst = "\\\\") |> String.replace(src = "\"", dst = "\\\"")
             |> String.replace(src = "\n", dst = "\\n")

    /// 語彙を e2e/vocab.json の形にする（bin/fge flow check が読む。キーの順は固定）。
    pub def vocabJson(vocab: Vocab): String =
        let quote = text -> "\"" + escapeJson(text) + "\"";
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
        "  \"saveLoad\": ${vocab#saveLoad},\n" +
        "  \"walker\": ${vocab#walker},\n" +
        "  \"places\": ${list(vocab#places)}" +
        // WhyNot: 空でも書かない — 点を宣言しないゲームの vocab.json の形を変えない。
        (if (List.isEmpty(vocab#points)) "\n" else ",\n  \"points\": ${list(vocab#points)}\n") +
        "}\n"

    // ── 手順（読み手が作る形）──

    /// 押す物: 役の名前・キーの集合・画面の点（design 座標。クリック）・画面の部品・表の点。
    pub enum Target with Eq, ToString {
        case Role(String)
        case Keys(Set[Key])
        case Point(Float64, Float64)
        case Widget(Ui.Key)
        case Named(String)
    }

    /// drag の速さの決め方: かける長さか、px/秒。
    pub enum Pace with Eq, ToString {
        case Over(Span)
        case Speed(Float64)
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
        case Drag(Target, Target, Pace, Opt)
        case Move(Target, Span, Opt)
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
        case Walk(String, Float64)                      // 場所の名前・max 秒（向きを合わせて歩く）
        case Face(String, Float64)                      // 場所の名前・max 秒（向きだけ合わせる）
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


    /// 止まる理由: そこまでの PlayState・行・理由・見た値（失敗の知らせに使った問いの式。無ければ空）。
    // WhyNot: record にしない — PlayState と Line を抱えた record の型が、止まる所を書くたびに w に多相な def の Monomorph に載る。
    enum Stop[w] {
        case Stop(PlayState[w], Line, String, String)
    }

    def halt(c: PlayState[w], at: Line, why: String): Result[Stop[w], PlayState[w]] = Err(Stop.Stop(c, at, why, ""))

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
          last = worldIn(c), state = stateIn(rest), notes = List.append(notesIn(rest), unjudgedNotes(ctx, c)) }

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
        case Step.Drag(_, _, _, _)    => true
        case Step.Drive(_, _, _)      => true
        case Step.Start(_, _, _)      => true
        case Step.Rewind(_)           => true
        case Step.Reload(_, _)        => true
        case Step.Request(_, _, _)    => true
        case Step.Close               => true
        case Step.SaveLoad            => true
        case Step.Walk(_, _)          => true
        case Step.Face(_, _)          => true
        case _                        => false
    }

    def runLine(ctx: Ctx[w, ef], line: Line, c: PlayState[w]): Result[Stop[w], PlayState[w]] \ ef + Fs.FileRead =
        match line#step {
            case Step.Start(name, args, files)     => startLine(ctx, line, name, args, files, c)
            case Step.Tap(target, opt)             => press(ctx, line, target, None, OptOf.OptOf(opt), c)
            case Step.Hold(target, span, opt)      => holdLine(ctx, line, target, span, OptOf.OptOf(opt), c)
            case Step.Release(target, opt)         => releaseLine(ctx, line, target, OptOf.OptOf(opt), c)
            case Step.Drag(src, dest, pace, opt)   => dragLine(ctx, line, src, dest, pace, OptOf.OptOf(opt), c)
            case Step.Move(dest, span, opt)        => moveLine(ctx, line, dest, span, OptOf.OptOf(opt), c)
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
            case Step.Walk(place, max)             => walkLine(ctx, line, Walk.Leg.Walk, place, max, c)
            case Step.Face(place, max)             => walkLine(ctx, line, Walk.Leg.Face, place, max, c)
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

    def holdLine(ctx: Ctx[w, ef], line: Line, target: Target, span: Option[Span], o: OptOf,
                 c: PlayState[w]): Result[Stop[w], PlayState[w]] \ ef =
        let held = press(ctx, line, target, Some(span), o, c);
        if (not isPointer(target)) held
        else Result.map(after -> withRest(after, pointerHeld(restIn(after), target)), held)

    def releaseLine(ctx: Ctx[w, ef], line: Line, target: Target, o: OptOf, c0: PlayState[w]): Result[Stop[w], PlayState[w]] \ ef =
        let c = notedOtherRelease(line, target, c0);
        let (buttons, opt) =
            if (not isPointer(target)) (Set.empty(), o)
            // WhyNot: x,y の release は mouse= を読まない — 前からある台本は、書いたボタンを付け足しとしてそのコマに押す。
            else match target {
                case Target.Point(_, _) => (buttonsIn(restIn(c)), o)
                case _                  => (chosenButtons(o, buttonsIn(restIn(c))), withoutButtons(o))
            };
        let rest = releasedKeys(restIn(c), keysOf(ctx, target, worldIn(c)), buttons);
        frames(ctx, line, countOf(dtIn(ctx), Span.Frames(1), opt), Set.empty(), opt, withRest(c, rest))

    /// 部品・表の点の release が直前の hold と違えば知らせる（止めない）。
    def notedOtherRelease(line: Line, target: Target, c: PlayState[w]): PlayState[w] =
        let isNamed = match target {
            case Target.Widget(_) => true
            case Target.Named(_)  => true
            case _                => false
        };
        let held = pointerHoldIn(restIn(c));
        if (not isNamed or held == Some(target)) c
        else {
            let before = match held {
                case Some(other) => "直前の hold（${writtenOf(other)}）と違う"
                case None        => "対になる hold が無い"
            };
            withRest(c, noted(restIn(c), "${line#file}:${line#number}: release ${writtenOf(target)} は${before}"))
        }

    /// 台本に書く形（ui:名前・x,y・表の点の名前）。
    def writtenOf(target: Target): String = match target {
        case Target.Widget(key)  => writtenKey(key)
        case Target.Named(name)  => name
        case Target.Point(x, y)  => "${x},${y}"
        case Target.Role(name)   => name
        case Target.Keys(keys)   => keys |> Set.toList |> List.map(k -> "${k}") |> String.intercalate(",")
    }

    def writtenKey(key: Ui.Key): String = match key {
        case Ui.Key.Name(name)       => "ui:${name}"
        case Ui.Key.Item(name, row)  => "ui:${name}/${row}"
    }

    /// mouse= で書いたボタン（書いていなければ fallback）。
    def chosenButtons(o: OptOf, fallback: Set[GameEngine.MouseButton]): Set[GameEngine.MouseButton] =
        let opt = optRec(o);
        let written = withLeft(opt#mouse, opt#otherButtons);
        if (Set.isEmpty(written)) fallback else written

    def leftOnly(): Set[GameEngine.MouseButton] = Set#{GameEngine.MouseButton.Left}

    def withoutButtons(o: OptOf): OptOf = OptOf.OptOf({ mouse = false, otherButtons = Set.empty() | optRec(o) })
    def withCursor(o: OptOf, at: Vec2.Vec2): OptOf = OptOf.OptOf({ at = Some(at) | optRec(o) })

    /// 指す先の今の画面の点（design 座標）。指せなければ理由。
    def pointOf(ctx: Ctx[w, ef], target: Target, c: PlayState[w]): Result[String, Vec2.Vec2] \ ef =
        match target {
            case Target.Point(x, y) => Ok({ x = x, y = y })
            case Target.Widget(key) =>
                match App.Internal.Frame.uiCenterOf(appIn(ctx), designIn(ctx), key, stateIn(restIn(c)), worldIn(c)) {
                    case Some(Ok(at))     => Ok(at)
                    case Some(Err(known)) => Err(noWidgetWhy(key, known))
                    case None             => Err("${writtenKey(key)} は指せない（このゲームには App.withUi の画面が無い）")
                }
            case Target.Named(name) => namedPoint(partsIn(ctx), name, worldIn(c)) |> Option.toOk(noPointWhy(target))
            case _                  => Err(noPointWhy(target))
        }

    def noWidgetWhy(key: Ui.Key, known: List[Ui.Key]): String =
        let name = writtenKey(key);
        "${name} が今の画面に無い${Suggest.hint(name, List.map(writtenKey, known))}"

    def namedPoint(parts: PartsOf[w, ef], name: String, world: w): Option[Vec2.Vec2] =
        match List.find(entry -> fst(entry) == name, tableIn(parts)#points) {
            case Some(entry) => snd(entry)(world)
            case None => None
        }

    def noPointWhy(target: Target): String = "${showTarget(target)} が今の画面に無い"

    /// src で押し、dest までまっすぐ動かして離す。
    // WhyNot: 返事の番号は確かめない — 置けない所へ落とすのを試す台本があり、受け付けないのが正しいことがある。
    def dragLine(ctx: Ctx[w, ef], line: Line, src: Target, dest: Target, pace: Pace, o: OptOf,
                 c0: PlayState[w]): Result[Stop[w], PlayState[w]] \ ef =
        let readied = if (readyOnIn(ctx) and not isRaw(o)) untilReady(ctx, line, c0) else Ok(c0);
        match readied {
            case Err(stop) => Err(stop)
            case Ok(c) => match pointOf(ctx, src, c) {
                case Err(why) => halt(c, line, why)
                case Ok(a)    => dragFrom(ctx, line, a, dest, pace, chosenButtons(o, leftOnly()), withoutButtons(o), c)
            }
        }

    @DontInline
    def dragFrom(ctx: Ctx[w, ef], line: Line, a: Vec2.Vec2, dest: Target, pace: Pace, buttons: Set[GameEngine.MouseButton], o: OptOf,
                 c: PlayState[w]): Result[Stop[w], PlayState[w]] \ ef =
        // 前のフレームで押していたら、間に離すフレームを 1 つ挟む。
        let released = if (not downBefore(restIn(c), Set.empty(), buttons)) Ok(c)
                       else frames(ctx, line, 1, Set.empty(), noOptOf(), withRest(c, releasedKeys(restIn(c), Set.empty(), buttons)));
        let pressed = Result.flatMap(gap -> frames(ctx, line, 1, Set.empty(), withCursor(o, a),
                                                   withRest(gap, heldKeys(restIn(gap), Set.empty(), buttons))), released);
        match pressed {
            case Err(stop) => Err(stop)
            // 行き先は押した後に引く — 持ち上げた時にだけ出る部品（捨てる先など）へも運べる。
            case Ok(down) => match pointOf(ctx, dest, down) {
                case Err(why) => halt(down, line, why)
                case Ok(b)    => match moveAlong(ctx, line, a, b, movesOf(dtIn(ctx), pace, a, b), o, down) {
                    case Err(stop)  => Err(stop)
                    case Ok(there) => frames(ctx, line, 1, Set.empty(), withCursor(o, b),
                                             withRest(there, releasedKeys(restIn(there), Set.empty(), buttons)))
                }
            }
        }

    def moveLine(ctx: Ctx[w, ef], line: Line, dest: Target, span: Span, o: OptOf,
                 c: PlayState[w]): Result[Stop[w], PlayState[w]] \ ef =
        match pointOf(ctx, dest, c) {
            case Err(why) => halt(c, line, why)
            case Ok(b)    =>
                let n = movesOf(dtIn(ctx), Pace.Over(span), cursorIn(restIn(c)), b);
                moveAlong(ctx, line, cursorIn(restIn(c)), b, n, o, c)
        }

    def movesOf(dt: Float64, pace: Pace, a: Vec2.Vec2, b: Vec2.Vec2): Int32 =
        Int32.max(1, match pace {
            case Pace.Over(Span.Secs(secs)) => framesIn(dt, secs)
            case Pace.Over(Span.Frames(n))  => n
            case Pace.Speed(speed)          => framesIn(dt, Vec2.distanceTo(a, b) / speed)
        })

    /// a の次から b まで moves フレームで等間隔にマウスを置く（PropertyTest の Drag を moves 個並べた列と同じ）。
    def moveAlong(ctx: Ctx[w, ef], line: Line, a: Vec2.Vec2, b: Vec2.Vec2, moves: Int32, o: OptOf,
                  c: PlayState[w]): Result[Stop[w], PlayState[w]] \ ef =
        List.range(1, moves + 1) |> List.foldLeft((acc, i) -> match acc {
            case Err(stop) => Err(stop)
            case Ok(cur)   => frames(ctx, line, 1, Set.empty(), withCursor(o, stepPoint(a, b, i, moves)), cur)
        }, Ok(c))

    def stepPoint(a: Vec2.Vec2, b: Vec2.Vec2, i: Int32, moves: Int32): Vec2.Vec2 =
        if (i >= moves) b
        else Vec2.add(a, Vec2.mul(Vec2.sub(b, a), Int32.toFloat64(i) / Int32.toFloat64(moves)))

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
                case Ok(loaded) => Ok(restartedWith(c, loaded, reloaded(cutAwaiting(rest))))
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
            case Ok(c)     => pressTarget(ctx, line, target, span, opt, checked, c)
        }

    @DontInline
    def pressTarget(ctx: Ctx[w, ef], line: Line, target: Target, span: Option[Option[Span]], opt: OptOf, checked: Bool,
                    c: PlayState[w]): Result[Stop[w], PlayState[w]] \ ef =
        let raw = isRaw(opt);
        if (isPointer(target)) match pointOf(ctx, target, c) {
            case Err(why) => halt(c, line, why)
            case Ok(at)   =>
                let (buttons, pressOpt) = pointerPress(target, at, opt);
                pressKeys(ctx, line, Pressing.Pressing({ keys = Set.empty(), buttons = buttons }, raw, checked), span, pressOpt, c)
        }
        else {
            let keys = keysOf(ctx, target, worldIn(c));
            if (Set.isEmpty(keys)) halt(c, line, noKeysWhy(target))
            else pressKeys(ctx, line, Pressing.Pressing({ keys = keys, buttons = Set.empty() }, raw, checked), span, opt, c)
        }

    /// マウスで指す対象か（役とキーでない）。
    def isPointer(target: Target): Bool = match target {
        case Target.Point(_, _) => true
        case Target.Widget(_)   => true
        case Target.Named(_)    => true
        case Target.Role(_)     => false
        case Target.Keys(_)     => false
    }

    /// 点を指して押す時の、押しっぱなしにするボタンと押すコマの付け足し。
    // WhyNot: x,y の点にも mouse= だけを使わない — 前から書ける `tap x,y mouse=right` は左右の両方を押す。
    def pointerPress(target: Target, at: Vec2.Vec2, o: OptOf): (Set[GameEngine.MouseButton], OptOf) =
        match target {
            case Target.Point(_, _) => (leftOnly(), OptOf.OptOf({ at = Some(at), mouse = true | optRec(o) }))
            case _ =>
                let buttons = chosenButtons(o, leftOnly());
                (buttons, OptOf.OptOf({ at = Some(at), mouse = Set.memberOf(GameEngine.MouseButton.Left, buttons),
                                        otherButtons = Set.remove(GameEngine.MouseButton.Left, buttons) | optRec(o) }))
        }

    /// 押す物（キーとマウスのボタン）・ns を書いた行か・返事を確かめるか。
    enum Pressing(Pressed, Bool, Bool)

    /// press の、押す物が決まった後: 要れば離すフレームを挟んで押し、span だけ押しっぱなしにし、返事待ちを置く。
    @DontInline
    def pressKeys(ctx: Ctx[w, ef], line: Line, pressing: Pressing, span: Option[Option[Span]], pressOpt: OptOf,
                  c: PlayState[w]): Result[Stop[w], PlayState[w]] \ ef =
        let Pressing.Pressing(pressed, raw, checked) = pressing;
        let keys = pressed#keys;
        let buttons = pressed#buttons;
        let first = countOf(dtIn(ctx), Span.Frames(1), pressOpt);
        // 前のフレームで押していた物をもう一度押すなら、間に離すフレームを 1 つ挟む（実機でも離さずに 2 回は押せない）。
        let released = if (raw or not downBefore(restIn(c), keys, buttons)) Ok(c)
                       else frames(ctx, line, 1, Set.empty(), noOptOf(), withRest(c, releasedKeys(restIn(c), keys, buttons)));
        match released {
            case Err(stop) => Err(stop)
            case Ok(gap)   =>
                let replies = repliesIn(partsIn(ctx));
                // 返事の番号は、押すフレームの直前の World で取る（離すフレームと前の tap の返事の後）。
                // 離したフレームの次でも番号が進まないゲーム（入力を 1 フレーム遅れて処理する物）は、ready off で書く。
                let before = replyOf(replies, worldIn(gap));
                let held = match frames(ctx, line, first, keys, pressOpt, gap) {
                    case Err(stop) => Err(stop)
                    case Ok(after) => holdFor(ctx, line, span, keys, buttons, restIn(c), after)
                };
                // WhyNot: ここで失敗にしない — 離した時に受けるゲーム（点のタップを離した時にタップか払いかを決める物）は、
                // 離したフレームまで番号が進まない。判定は advance が離したフレームの後にする。
                match (held, before) {
                    case (Ok(after), Some(seq)) if checked =>
                        if (Some(seq) != replyOf(replies, worldIn(after))) Ok(after)
                        else Ok(withRest(after, awaitRelease(restIn(after), line, seq, keys, buttons)))
                    case _ => held
                }
        }

    /// 押したフレームの後: span = None は離した物として、Some(None) は release まで、Some(Some(長さ)) はその長さだけ押しっぱなし。
    /// prior = 押す前の手（長さのある hold の後に戻す）。
    @DontInline
    def holdFor(ctx: Ctx[w, ef], line: Line, span: Option[Option[Span]], keys: Set[Key], buttons: Set[GameEngine.MouseButton], prior: RestOf,
                after: PlayState[w]): Result[Stop[w], PlayState[w]] \ ef =
        match span {
            case None               => Ok(after)
            case Some(None)         => Ok(withRest(after, heldKeys(restIn(after), keys, buttons)))
            case Some(Some(length)) =>
                match frames(ctx, line, countOf(dtIn(ctx), length, noOptOf()) - 1, Set.empty(), noOptOf(),
                             withRest(after, heldKeys(restIn(after), keys, buttons))) {
                    case Ok(done)  => Ok(withRest(done, restored(restIn(done), prior, keys, buttons)))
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
                        if (downBefore(restIn(c), roleKeys, Set.empty())) (Set.empty(), waited + dt) else (roleKeys, 0.0)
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

    // ── walk・face ──

    /// walk・face の行: 場所へ向きを合わせて（walk は歩いて）着くまで、毎フレーム今の姿勢を読み直して役のキーを押す。
    /// 終わった後は何も押していない（次の行へ押しっぱなしを持ち越さない）。
    def walkLine(ctx: Ctx[w, ef], line: Line, leg: Walk.Leg, place: String, max: Float64,
                 c0: PlayState[w]): Result[Stop[w], PlayState[w]] \ ef =
        match walkerIn(partsIn(ctx)) {
            case None         => halt(c0, line, Walk.noWalkerWhy())
            case Some(walker) => walkReady(ctx, line, walker, leg, place, max, c0)
        }

    @DontInline
    def walkReady(ctx: Ctx[w, ef], line: Line, walker: Walker[w], leg: Walk.Leg, place: String, max: Float64,
                  c0: PlayState[w]): Result[Stop[w], PlayState[w]] \ ef =
        let readied = if (readyOnIn(ctx)) untilReady(ctx, line, c0) else Ok(c0);
        match readied {
            case Err(stop) => Err(stop)
            case Ok(c)     => walkFrom(ctx, line, walker, leg, place, max, c)
        }

    @DontInline
    def walkFrom(ctx: Ctx[w, ef], line: Line, walker: Walker[w], leg: Walk.Leg, place: String, max: Float64,
                 c: PlayState[w]): Result[Stop[w], PlayState[w]] \ ef =
        let world = worldIn(c);
        let keys = { forward = keysOf(ctx, Target.Role(walker#forward), world),
                     left = keysOf(ctx, Target.Role(turnLeftRole(walker#turn)), world),
                     right = keysOf(ctx, Target.Role(turnRightRole(walker#turn)), world) };
        match (Map.get(place, walker#places(world)), missingRole(walker, keys)) {
            case (None, _)          => halt(c, line, Walk.noPlaceWhy(place))
            case (_, Some(role))    => halt(c, line, noKeysWhy(Target.Role(role)))
            case (Some(target), None) =>
                legLoop(ctx, line, walker, keys, Walk.legOf(leg, place, max, framesIn(dtIn(ctx), max), walker#pose(world), target), c)
        }

    @DontInline
    def legLoop(ctx: Ctx[w, ef], line: Line, walker: Walker[w], keys: Walk.LegKeys, rec0: Walk.LegRec,
                c0: PlayState[w]): Result[Stop[w], PlayState[w]] \ ef =
        let dt = dtIn(ctx);
        def loop(rec: Walk.LegRec, c: PlayState[w]): Result[Stop[w], PlayState[w]] \ ef = {
            let world = worldIn(c);
            match Walk.legMoveOf(dt, rec, walker#pose(world), Map.get(rec#name, walker#places(world))) {
                case Walk.LegMove.Done(None)       => Ok(c)
                case Walk.LegMove.Done(Some(note)) => Ok(withRest(c, noted(restIn(c), note)))
                case Walk.LegMove.Fail(why)        => halt(c, line, why)
                case Walk.LegMove.Go(next, forward, turn) =>
                    match frames(ctx, line, 1, Walk.legKeysOf(keys, forward, turn), noOptOf(), c) {
                        case Ok(after) => loop(next, after)
                        case Err(stop) => Err(stop)
                    }
            }
        };
        loop(rec0, c0)

    def turnLeftRole(turn: Turn): String = match turn {
        case Turn.Keys(left, _) => left
    }

    def turnRightRole(turn: Turn): String = match turn {
        case Turn.Keys(_, right) => right
    }

    def missingRole(walker: Walker[w], keys: Walk.LegKeys): Option[String] =
        if (Set.isEmpty(keys#forward)) Some(walker#forward)
        else if (Set.isEmpty(keys#left)) Some(turnLeftRole(walker#turn))
        else if (Set.isEmpty(keys#right)) Some(turnRightRole(walker#turn))
        else None

    /// 問い near の値: 足元が入っている場所のうち一番近い物の名前（無ければ -）。
    def nearOf(walker: Walker[w], world: w): String = Walk.nearName(walker#pose(world)#feet, walker#places(world))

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

    /// App.traceFrame で 1 フレーム進めた記録・後の World・後の持ち越し。
    // WhyNot: advance の中で traceFrame を呼ばない — TraceStep と App.Frame の record の型が advance の式ごとに Monomorph で作り直される。
    def traceOnce(app: App.App[w, ef], frame: FrameOf, state: App.StepState, world: w): (PlayedOf[w], w, App.StepState) \ ef =
        let FrameOf.FrameOf(f) = frame;
        let (step, next) = App.traceFrame(app, f, state, world);
        (PlayedOf.PlayedOf({ step = step, state = next }), step#after, next)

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
            case Target.Widget(_)   => Set.empty()
            case Target.Named(_)    => Set.empty()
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
        else if (name == nearProbe() and Option.nonEmpty(walkerIn(parts))) walkerIn(parts) |> Option.map(walker -> Value.Text(nearOf(walker, world)))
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
        case Target.Widget(key) => writtenKey(key)
        case Target.Named(name) => "表の点 '${name}'"
    }
}
