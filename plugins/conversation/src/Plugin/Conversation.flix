// Plugin.Conversation — Yarn の台詞・選択肢・コマンドを State に畳み、送り方の規則（字送り・待ち・当て直し）を持つ。
// 描く物も矩形も持たない（view が論理の一覧を返す）。ゲームの World は欄 conversation を持てば足りる（row 型で受ける）。
//
// 例:
//   World:    { conversation = Conversation.empty(), now = Clock.zero() ... }
//   開く:     Conversation.open(program, "Gate", w#now, hooks, w)
//   変数を持ち越す: 閉じる前に Conversation.storageOf(w) を取り（World の欄へ）、次は Conversation.openWith(storage, program, "Next", w#now, hooks, w)
//   行から遊ぶ: YarnStorage.withArgs(args, program, YarnStorage.empty()) が Ok(storage) なら Conversation.openAtWith(storage, program, node, line, w#now, hooks, w)
//   コマンドの行から遊ぶ: 演出が見えるよう直前の台詞から始めて 1 回送る。
//             match YarnLines.sayLineBefore(rows, line) { case Some(prev) => Conversation.advance(program, now, hooks, Conversation.revealAll(Conversation.openAtWith(storage, program, node, prev, now, hooks, w))) case None => Conversation.openAtWith(storage, program, node, line, now, hooks, w) }
//             （rows = YarnLines.rowsOf(ノード)。続くコマンドは Live で takeCommands に出る）
//   直したシナリオで遊ぶ: Conversation.openAtWith(storage, YarnPatch.applyTo(patch, program), node, line, now, hooks, w)（毎回元の program から当てる）
//   毎フレーム: Conversation.tick(program, 40.0, dt, w#now, hooks, w)
//   決定:     決定キーが押された時に Conversation.advance(program, w#now, hooks, w)  // 字を出し切る → 送る → 選択肢なら止まる
//   選択肢:   Conversation.moveCursor(1, w) / Conversation.confirm(program, w#now, hooks, w)
//   描く:     let v = Conversation.view(w);  v#line・v#visible（見せる字数）・v#options（本文・選べるか・選んでいるか）をゲームが貼る
//   hooks:    { command = (replay, cmd, w) -> (w, Conversation.Wants.Nothing), line = (replay, line, w) -> w, chose = (replay, line, w) -> w,
//             snapshot = w -> Json, reset = (json, w) -> w }
//   行を受ける: hooks#line は行が出るたび（Silent の流し直しでも）・hooks#chose は選んだ選択肢ごとに呼ぶ。頁・履歴・既読・オートセーブはここで受け、markOf(w) で戻る先を取る
//   保存:     markToJson(mark) / markFromJson(json)（セーブ枠の payload へ）。Tape へ: lineMarker(at, line)・choiceMarker(at, line)・optionMarkers(at, w)・track(markers)
//   出来事:   効果音など World に収まらない物は Live のコマンドが State に溜まる。毎フレーム takeCommands(w) で取り出して鳴らす
pub mod Plugin.Conversation {

    use fge::{Clock, JsonCodec, RichText, Tape, UiTypewriter, Yarn, YarnRunner, YarnStorage}
    use Util.Json.Json

    /// 通常の流れ（Live）か、当て直し（Silent: 音・合図・tween を飛ばして終わりの形だけ置く）か。コマンドの処理が見る。
    pub enum Replay with Eq, ToString {
        case Live
        case Silent
    }

    /// コマンドが頼む待ち。Wait = 押しても明けず次の行を出さない・WaitOrTap = 押すと明ける・LineWait = 次の行は出すが字送りを遅らせる（押すと明ける）。
    pub enum Wants {
        case Nothing
        case Wait(Float64)
        case WaitOrTap(Float64)
        case LineWait(Float64)
    }

    pub enum Hold[c] {
        case Free
        case Wait(Clock.Time[c])
        case WaitOrTap(Clock.Time[c])
        case LineWait(Clock.Time[c])
    }

    /// ゲームが渡す 5 つの口。command = コマンドの処理（World を直す・待ちを頼む）・line = 行が出た（待ちが明けて見える時・Silent の流し直しも）・
    /// chose = 選択肢を選んだ（選んだ行）・snapshot = 今のゲームの舞台を Json に・reset = Json の舞台へ戻す。
    /// line と chose の時点では State の runner が進み終えており、markOf(w) がその行へ戻る先になる。
    pub type alias Hooks[w] = {
        command = (Replay, Yarn.Command, w) -> (w, Wants),
        line = (Replay, Yarn.Line, w) -> w,
        chose = (Replay, Yarn.Line, w) -> w,
        snapshot = w -> Json,
        reset = (Json, w) -> w
    }

    /// ノードの頭の舞台。entry の node・lastLine は、ノードへ入り直した（別のノード・自分への jump）事を見分ける。
    pub type alias Entry = { node = String, lastLine = Int32, at = Json }

    pub type alias State[c] = {
        runner = YarnRunner.Runner[c],
        line = Option[Yarn.Line],
        held = Option[Yarn.Line],
        reveal = UiTypewriter.Reveal,
        options = List[YarnRunner.DialogueOption],
        cursor = Int32,
        hold = Hold[c],
        entry = Entry,
        closed = Bool,
        serial = Int32,
        emitted = List[Yarn.Command]
    }

    /// 戻る先 1 つ: ブックマークと、そのノードの頭の舞台。履歴・セーブ枠が持つ（中身を見ない値）。
    pub type alias Mark = { bookmark = YarnRunner.Bookmark, entry = Json, serial = Int32 }

    pub type alias Option1 = { i = Int32, text = String, available = Bool, selected = Bool }

    /// ゲームが描く元にする論理の一覧。
    pub type alias View = {
        speaker = String,
        line = String,
        rubies = List[RichText.Ruby],
        visible = Int32,
        shown = String,
        phase = Phase,
        options = List[Option1],
        serial = Int32
    }

    pub def empty(): State[c] =
        { runner = YarnRunner.closed(), line = None, held = None, reveal = UiTypewriter.done(""), options = Nil, cursor = 0,
          hold = Hold.Free, entry = { node = "", lastLine = 0, at = Json.JNull }, closed = true, serial = 0, emitted = Nil }

    pub def view(w: { conversation = State[c] | r }): View =
        let s = w#conversation;
        { speaker = s#line |> Option.map(l -> l#speaker) |> Option.getWithDefault(""),
          line = s#line |> Option.map(l -> l#text) |> Option.getWithDefault(""),
          rubies = s#line |> Option.map(Yarn.rubiesOf) |> Option.getWithDefault(Nil),
          visible = UiTypewriter.visibleCount(s#reveal),
          shown = UiTypewriter.visibleText(s#reveal),
          phase = phaseOf(s),
          options = s#options |> List.mapWithIndex((i, o) -> { i = i, text = o#line#text, available = o#available, selected = i == s#cursor }),
          serial = s#serial }

    /// 描く側の分かれ目: 閉じた・待ち中・字送り中・出し終えた。
    pub enum Phase with Eq, ToString {
        case Closed
        case Holding
        case Typing
        case Typed
    }

    def phaseOf(s: State[c]): Phase =
        if (s#closed) Phase.Closed
        else if (Option.nonEmpty(YarnRunner.waitUntilOf(s#runner))) Phase.Holding
        else match s#hold {
            case Hold.Free =>
                if (UiTypewriter.isDone(s#reveal)) Phase.Typed else Phase.Typing
            case _ => Phase.Holding
        }

    /// Yarn の <<wait>> またはコマンドの Hold で待機中か。
    pub def isWaiting(w: { conversation = State[c] | r }): Bool =
        phaseOf(w#conversation) == Phase.Holding

    /// 入力を受けられない時（待ち中、または次の行を出していない）。
    pub def isBlocked(w: { conversation = State[c] | r }): Bool =
        not w#conversation#closed and (Option.isEmpty(w#conversation#line) or isWaiting(w))

    // ── 開く・当て直す ──

    pub def open(program: Yarn.Program, node: String, now: Clock.Time[c], hooks: Hooks[{ conversation = State[c] | r }],
                 w: { conversation = State[c] | r }): { conversation = State[c] | r } =
        openWith(YarnStorage.empty(), program, node, now, hooks, w)

    /// open と同じだが、変数と訪れた数を storage から始める（前の会話の storageOf・セーブから読んだ物）。
    pub def openWith(storage: YarnStorage.Storage, program: Yarn.Program, node: String, now: Clock.Time[c], hooks: Hooks[{ conversation = State[c] | r }],
                     w: { conversation = State[c] | r }): { conversation = State[c] | r } =
        let (runner, events) = YarnRunner.startWith(storage, program, node, now);
        let fresh = { runner = runner, entry = { node = node, lastLine = 0, at = hooks#snapshot(w) }, closed = false | empty() };
        absorb(program, Replay.Live, now, hooks, events, { conversation = fresh | w })

    /// 今の Yarn の変数と訪れた数。閉じた後も残るので、次の会話の openWith へ渡せば変数を持ち越せる。
    pub def storageOf(w: { conversation = State[c] | r }): YarnStorage.Storage = YarnRunner.storageOf(w#conversation#runner)

    /// 今の Yarn の変数・訪れた数を差し替える（ライブエディタの POST /vars 連携用）。
    pub def withStorage(storage: YarnStorage.Storage, w: { conversation = State[c] | r }): { conversation = State[c] | r } =
        { conversation = { runner = YarnRunner.withStorage(storage, w#conversation#runner) | w#conversation } | w }

    /// 今の戻る先（ノードの頭の舞台と、今の所のブックマーク）。台詞の行ごとに履歴へ足す。
    pub def markOf(w: { conversation = State[c] | r }): Option[Mark] =
        YarnRunner.bookmarkOf(w#conversation#runner) |> Option.map(b -> { bookmark = b, entry = w#conversation#entry#at, serial = w#conversation#serial })

    /// 戻る先へ当て直す: ノードの頭の舞台へ reset し、ブックマークの頭から 1 手ずつ Silent で流し直す。途中の行・選択肢も hooks に届く
    /// （流し直す間の serial は 0 から数え、終わりに mark の serial へ置く）。
    // WhyNot: 行ごとの舞台を持たない — 履歴の上限 × 舞台の大きさで重く、頭から流し直せば同じ形になる（S0b の test で確かめる）。
    pub def restoreTo(program: Yarn.Program, now: Clock.Time[c], hooks: Hooks[{ conversation = State[c] | r }], mark: Mark,
                      w: { conversation = State[c] | r }): { conversation = State[c] | r } =
        let bm = mark#bookmark;
        let fresh = { entry = { node = bm#node, lastLine = 0, at = mark#entry }, closed = false | empty() };
        let reset = hooks#reset(mark#entry, { conversation = fresh | w });
        let (runner, events) = YarnRunner.startWith(bm#storage, program, bm#node, now);
        let started = absorb(program, Replay.Silent, now, hooks, events, { conversation = { runner = runner | reset#conversation } | reset });
        let done = replaySteps(replayBudget(), program, now, hooks, bm#steps, started);
        { conversation = { reveal = UiTypewriter.skip(done#conversation#reveal), serial = mark#serial | done#conversation } | done }

    def replayBudget(): Int32 = 10000

    def replaySteps(budget: Int32, program: Yarn.Program, now: Clock.Time[c], hooks: Hooks[{ conversation = State[c] | r }],
                    steps: List[YarnRunner.Action], w: { conversation = State[c] | r }): { conversation = State[c] | r } =
        if (budget <= 0) w
        else match (YarnRunner.waitUntilOf(w#conversation#runner), steps) {
            case (Some(until), _)        => replaySteps(budget - 1, program, now, hooks, steps, stepRunner(program, Replay.Silent, YarnRunner.Action.Tick, until, hooks, w))
            case (None, Nil)             => w
            case (None, action :: rest)  => replaySteps(budget - 1, program, now, hooks, rest, stepRunner(program, Replay.Silent, action, now, hooks, w))
        }

    /// .yarn の line 行（1 始まり）を出している所から始める（章の途中から・検証の場面から）。それまでのコマンドは Silent で流す。
    pub def openAt(program: Yarn.Program, node: String, line: Int32, now: Clock.Time[c], hooks: Hooks[{ conversation = State[c] | r }],
                   w: { conversation = State[c] | r }): { conversation = State[c] | r } =
        openAtWith(YarnStorage.empty(), program, node, line, now, hooks, w)

    /// openAt と同じだが、変数と訪れた数を storage から始める（$変数つきで行から遊ぶ。storage は YarnStorage.withArgs・storageOf・セーブから）。
    // WhyNot: コマンドの行から遊ぶ口（直前の台詞から始めて 1 回送る）は足さない — 手順は mod の頭の例にして、呼ぶ側が行の一覧を見て選ぶ。
    pub def openAtWith(storage: YarnStorage.Storage, program: Yarn.Program, node: String, line: Int32, now: Clock.Time[c],
                       hooks: Hooks[{ conversation = State[c] | r }], w: { conversation = State[c] | r }): { conversation = State[c] | r } =
        let (runner, events) = YarnRunner.startAtWith(storage, program, node, line, now);
        let fresh = { runner = runner, entry = { node = node, lastLine = 0, at = hooks#snapshot(w) }, closed = false | empty() };
        let done = absorb(program, Replay.Silent, now, hooks, events, { conversation = fresh | w });
        { conversation = { reveal = UiTypewriter.skip(done#conversation#reveal) | done#conversation } | done }

    // ── 出来事を畳む ──

    def absorb(program: Yarn.Program, replay: Replay, now: Clock.Time[c], hooks: Hooks[{ conversation = State[c] | r }],
               events: List[YarnRunner.Event], w: { conversation = State[c] | r }): { conversation = State[c] | r } =
        List.foldLeft((acc, e) -> absorbOne(program, replay, now, hooks, e, acc), w, events)

    def absorbOne(program: Yarn.Program, replay: Replay, now: Clock.Time[c], hooks: Hooks[{ conversation = State[c] | r }],
                  event: YarnRunner.Event, w: { conversation = State[c] | r }): { conversation = State[c] | r } =
        let w1 = trackEntry(program, hooks, event, w);
        match event {
            case YarnRunner.Event.Line(line) => showLine(replay, hooks, line, w1)
            case YarnRunner.Event.Choices(options) =>
                let s = w1#conversation;
                { conversation = { options = options, cursor = firstAvailable(0, options) | s } | w1 }
            case YarnRunner.Event.Command(cmd) =>
                let (w2, wants) = hooks#command(replay, cmd, w1);
                wantHold(replay, now, wants, emit(replay, cmd, w2))
            case YarnRunner.Event.Done =>
                { conversation = { closed = true, line = None, options = Nil | w1#conversation } | w1 }
        }

    def sourceOf(event: YarnRunner.Event): Option[Yarn.Source] = match event {
        case YarnRunner.Event.Line(line)   => Some(line#source)
        case YarnRunner.Event.Command(cmd) => Some(cmd#source)
        case _                             => None
    }

    /// 別のノード・同じノードで前に通った行より上（自分への jump）へ入ったら、入る直前の舞台を entry に残す。
    def trackEntry(program: Yarn.Program, hooks: Hooks[{ conversation = State[c] | r }], event: YarnRunner.Event,
                   w: { conversation = State[c] | r }): { conversation = State[c] | r } =
        let place = sourceOf(event) |> Option.flatMap(src ->
            Yarn.nodeAtLine(src#file, src#line, program) |> Option.map(node -> (node, src#line)));
        let entry = w#conversation#entry;
        match place {
            case Some((node, line)) if node != entry#node or line <= entry#lastLine =>
                { conversation = { entry = { node = node, lastLine = line, at = hooks#snapshot(w) } | w#conversation } | w }
            case Some((_, line)) => { conversation = { entry = { lastLine = line | entry } | w#conversation } | w }
            case None            => w
        }

    def showLine(replay: Replay, hooks: Hooks[{ conversation = State[c] | r }], line: Yarn.Line,
                 w: { conversation = State[c] | r }): { conversation = State[c] | r } =
        let s = { serial = w#conversation#serial + 1 | w#conversation };
        match (replay, s#hold) {
            case (Replay.Silent, _) =>
                hooks#line(replay, line, { conversation = { line = Some(line), held = None, reveal = UiTypewriter.done(line#text), options = Nil | s } | w })
            case (_, Hold.Wait(_)) =>
                { conversation = { held = Some(line), line = None, options = Nil | s } | w }
            case (_, Hold.WaitOrTap(_)) =>
                { conversation = { held = Some(line), line = None, options = Nil | s } | w }
            case _ =>
                hooks#line(replay, line, { conversation = { line = Some(line), held = None, reveal = UiTypewriter.start(line#text), options = Nil | s } | w })
        }

    /// Live のコマンドを State に溜める（Silent の流し直しは溜めない — 音を二度鳴らさない）。
    def emit(replay: Replay, cmd: Yarn.Command, w: { conversation = State[c] | r }): { conversation = State[c] | r } =
        if (replay == Replay.Silent) w
        else { conversation = { emitted = List.append(w#conversation#emitted, cmd :: Nil) | w#conversation } | w }

    /// 溜まった Live のコマンドを古い順に取り出して空にする。ゲームが毎フレーム 1 回呼び、音や合図を鳴らす。
    pub def takeCommands(w: { conversation = State[c] | r }): (List[Yarn.Command], { conversation = State[c] | r }) =
        (w#conversation#emitted, { conversation = { emitted = Nil | w#conversation } | w })

    def wantHold(replay: Replay, now: Clock.Time[c], wants: Wants, w: { conversation = State[c] | r }): { conversation = State[c] | r } =
        if (replay == Replay.Silent) w
        else {
            let hold = match wants {
                case Wants.Nothing         => w#conversation#hold
                case Wants.Wait(sec)       => Hold.Wait(Clock.after(sec, now))
                case Wants.WaitOrTap(sec)  => Hold.WaitOrTap(Clock.after(sec, now))
                case Wants.LineWait(sec)   => Hold.LineWait(Clock.after(sec, now))
            };
            { conversation = { hold = hold | w#conversation } | w }
        }

    // ── 毎フレーム・入力 ──

    /// 時刻 now で、待ちが明けたか・字送り・<<wait>> を進める。
    pub def tick(program: Yarn.Program, cps: Float64, dt: Float64, now: Clock.Time[c], hooks: Hooks[{ conversation = State[c] | r }],
                 w: { conversation = State[c] | r }): { conversation = State[c] | r } =
        let w1 = if (holdExpired(now, w#conversation#hold)) release(hooks, w) else w;
        let s = w1#conversation;
        let w2 = if (isLineWaiting(s#hold)) w1 else { conversation = { reveal = UiTypewriter.step({ cps = cps }, dt, s#reveal) | s } | w1 };
        let (runner, events) = YarnRunner.step(YarnRunner.Action.Tick, now, w2#conversation#runner);
        absorb(program, Replay.Live, now, hooks, events, { conversation = { runner = runner | w2#conversation } | w2 })

    def holdExpired(now: Clock.Time[c], hold: Hold[c]): Bool = match hold {
        case Hold.Free             => false
        case Hold.Wait(until)      => now >= until
        case Hold.WaitOrTap(until) => now >= until
        case Hold.LineWait(until)  => now >= until
    }

    def isLineWaiting(hold: Hold[c]): Bool = match hold {
        case Hold.LineWait(_) => true
        case _                => false
    }

    /// 待ちを外し、隠していた行を出す（hooks#line を呼ぶ）。時刻の他の条件（素材が届いた・演出が終わった）で外したい時にゲームが呼ぶ。
    pub def release(hooks: Hooks[{ conversation = State[c] | r }], w: { conversation = State[c] | r }): { conversation = State[c] | r } =
        let s = w#conversation;
        match s#held {
            case Some(line) =>
                hooks#line(Replay.Live, line, { conversation = { hold = Hold.Free, held = None, line = Some(line), reveal = UiTypewriter.start(line#text) | s } | w })
            case None => { conversation = { hold = Hold.Free | s } | w }
        }

    /// 字送りを出し切る（見出しの途中でも全文を見せたい時・早送り）。
    pub def revealAll(w: { conversation = State[c] | r }): { conversation = State[c] | r } =
        { conversation = { reveal = UiTypewriter.skip(w#conversation#reveal) | w#conversation } | w }

    /// 決定: 押しても明けない待ちは何もしない・押すと明ける待ちは明ける・字の途中なら出し切る・出し終えていれば次へ（選択肢が出ている間は止まる）。
    pub def advance(program: Yarn.Program, now: Clock.Time[c], hooks: Hooks[{ conversation = State[c] | r }],
                    w: { conversation = State[c] | r }): { conversation = State[c] | r } =
        let s = w#conversation;
        match s#hold {
            case Hold.Wait(_)       => w
            case Hold.WaitOrTap(_)  => release(hooks, w)
            case Hold.LineWait(_)   => release(hooks, w)
            case Hold.Free =>
                if (s#closed or not List.isEmpty(s#options)) w
                else if (not UiTypewriter.isDone(s#reveal)) { conversation = { reveal = UiTypewriter.skip(s#reveal) | s } | w }
                else if (Option.isEmpty(s#line)) w
                else stepRunner(program, Replay.Live, YarnRunner.Action.Advance, now, hooks, w)
        }

    /// 実行器を 1 手進めて出来事を畳む。Choose は選ぶ前に options を消し（次が台詞でなく終わりでも選択肢が残らない）、hooks#chose を呼ぶ。
    def stepRunner(program: Yarn.Program, replay: Replay, action: YarnRunner.Action, at: Clock.Time[c], hooks: Hooks[{ conversation = State[c] | r }],
                   w: { conversation = State[c] | r }): { conversation = State[c] | r } =
        let w1 = match action {
            case YarnRunner.Action.Choose(i) => chooseFrom(replay, i, hooks, w)
            case _                           => w
        };
        let (runner, events) = YarnRunner.step(action, at, w1#conversation#runner);
        absorb(program, replay, at, hooks, events, { conversation = { runner = runner | w1#conversation } | w1 })

    def chooseFrom(replay: Replay, i: Int32, hooks: Hooks[{ conversation = State[c] | r }],
                   w: { conversation = State[c] | r }): { conversation = State[c] | r } =
        let cleared = { conversation = { options = Nil | w#conversation } | w };
        match List.nth(i, w#conversation#options) {
            case Some(o) => hooks#chose(replay, o#line, cleared)
            case None    => cleared
        }

    /// 入力を食ったか。ゲームの Controls が上の層から順に interact を呼び、Taken で止める。
    pub enum Consumed with Eq, ToString {
        case Taken
        case Ignored
    }

    /// この層が見る入力。
    pub enum Key with Eq {
        case Confirm
        case Up
        case Down
        case Nothing
    }

    /// pick = 当たりで選んだ番号（決める）・point = 指しているだけの番号（カーソルだけ動かす。マウスの hover）。
    pub type alias Input = { key = Key, pick = Option[Int32], point = Option[Int32] }

    pub def interact(program: Yarn.Program, now: Clock.Time[c], hooks: Hooks[{ conversation = State[c] | r }], input: Input,
                     w: { conversation = State[c] | r }): ({ conversation = State[c] | r }, Consumed) =
        let w0 = match input#point { case Some(i) => pointCursor(i, w) case None => w };
        let s = w0#conversation;
        if (not List.isEmpty(s#options)) {
            match input#pick {
                case Some(i) => (pick(program, i, now, hooks, w0), Consumed.Taken)
                case None =>
                    if (input#key == Key.Up) (moveCursor(-1, w0), Consumed.Taken)
                    else if (input#key == Key.Down) (moveCursor(1, w0), Consumed.Taken)
                    else if (input#key == Key.Confirm) (confirm(program, now, hooks, w0), Consumed.Taken)
                    else (w0, Consumed.Ignored)
            }
        }
        else if (input#key == Key.Confirm) (advance(program, now, hooks, w0), Consumed.Taken)
        else (w0, Consumed.Ignored)

    /// i 番目へカーソルを置く（選べない物・範囲の外は動かさない）。マウスで指した時。
    pub def pointCursor(i: Int32, w: { conversation = State[c] | r }): { conversation = State[c] | r } =
        if (availableAt(i, w#conversation#options)) { conversation = { cursor = i | w#conversation } | w } else w

    /// 選べる選択肢だけを飛ばしてカーソルを動かす（端で回り込む）。
    pub def moveCursor(delta: Int32, w: { conversation = State[c] | r }): { conversation = State[c] | r } =
        let s = w#conversation;
        let n = List.length(s#options);
        { conversation = { cursor = nextAvailable(delta, n, s#cursor, s#options, n) | s } | w }

    def nextAvailable(delta: Int32, n: Int32, cursor: Int32, options: List[YarnRunner.DialogueOption], budget: Int32): Int32 =
        if (n <= 0 or budget <= 0) cursor
        else {
            let next = Int32.modulo(cursor + delta + n, n);
            if (availableAt(next, options)) next else nextAvailable(delta, n, next, options, budget - 1)
        }

    def availableAt(i: Int32, options: List[YarnRunner.DialogueOption]): Bool =
        List.nth(i, options) |> Option.exists(o -> o#available)

    def firstAvailable(i: Int32, options: List[YarnRunner.DialogueOption]): Int32 =
        if (availableAt(i, options)) i
        else if (i >= List.length(options)) 0
        else firstAvailable(i + 1, options)

    pub def confirm(program: Yarn.Program, now: Clock.Time[c], hooks: Hooks[{ conversation = State[c] | r }],
                    w: { conversation = State[c] | r }): { conversation = State[c] | r } =
        pick(program, w#conversation#cursor, now, hooks, w)

    /// i 番目を選ぶ（選べない物・範囲の外は何もしない）。
    pub def pick(program: Yarn.Program, i: Int32, now: Clock.Time[c], hooks: Hooks[{ conversation = State[c] | r }],
                   w: { conversation = State[c] | r }): { conversation = State[c] | r } =
        if (availableAt(i, w#conversation#options)) stepRunner(program, Replay.Live, YarnRunner.Action.Choose(i), now, hooks, w) else w

    // ── Json（保存）・Tape（注釈）──

    /// 戻る先を Json に（セーブ枠の中身）。
    pub def markToJson(mark: Mark): Json =
        JsonCodec.encodeObject(("bookmark", YarnRunner.bookmarkToJson(mark#bookmark)) :: ("entry", mark#entry)
            :: ("serial", JsonCodec.encodeInt(mark#serial)) :: Nil)

    /// markToJson の逆。形が違えば None。
    pub def markFromJson(json: Json): Option[Mark] =
        JsonCodec.expectObject(json) |> Option.flatMap(o ->
            Map.get("bookmark", o) |> Option.flatMap(YarnRunner.bookmarkFromJson) |> Option.map(bookmark ->
                { bookmark = bookmark, entry = Map.get("entry", o) |> Option.getWithDefault(Json.JNull), serial = JsonCodec.intOr("serial", 0, o) }))

    /// 出た行を at 秒の Tape の注釈へ（label = 本文・ref = 話し手があれば speaker:名前）。
    pub def lineMarker(at: Float64, line: Yarn.Line): Tape.Marker = markerOf("line", at, line)

    /// 選んだ選択肢を at 秒の Tape の注釈へ。
    pub def choiceMarker(at: Float64, line: Yarn.Line): Tape.Marker = markerOf("choice", at, line)

    /// 今出ている選択肢を at 秒の Tape の注釈へ（出した順・選べるかは payload の available）。
    pub def optionMarkers(at: Float64, w: { conversation = State[c] | r }): List[Tape.Marker] =
        List.map(o -> optionMarker(at, o), w#conversation#options)

    def optionMarker(at: Float64, o: YarnRunner.DialogueOption): Tape.Marker =
        { payload = JsonCodec.encodeObject(("kind", JsonCodec.encodeString("option")) :: ("available", Json.JBool(o#available)) :: Nil) | markerOf("option", at, o#line) }

    /// 注釈を 1 本の Tape のトラックにする。
    pub def track(markers: List[Tape.Marker]): Tape.Track =
        { name = "conversation", version = 1, title = "会話", clips = Nil, markers = markers, series = Nil, data = Json.JNull }

    def markerOf(kind: String, at: Float64, line: Yarn.Line): Tape.Marker =
        { at = at, id = Yarn.sourceText(line#source), label = line#text,
          ref = if (line#speaker == "") "" else "speaker:${line#speaker}",
          payload = JsonCodec.encodeObject(("kind", JsonCodec.encodeString(kind)) :: ("speaker", JsonCodec.encodeString(line#speaker)) :: Nil) }
}
