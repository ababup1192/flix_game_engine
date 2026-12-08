// WhyNot: 会話の流れ・背景の入れ替えを World の欄に平らに書き散らさない。Plugin.Conversation の State と ScreenFx の State を 1 欄ずつ持つだけ。
mod World {

    use fge::{Clock, Yarn}
    use Plugin.Backlog
    use Plugin.Conversation
    use Plugin.SaveSlots
    use Util.Json.Json

    /// 物語の時計の名前（Clock.Time の型引数）。
    pub enum Story

    /// 前面に出している画面。Saves の数はカーソル（ページ内の手動の枠の何番目か）。
    pub enum Screen with Eq {
        case Talk
        case Log
        case Saves(Int32)
    }

    pub type alias World = {
        t = Float64,
        now = Clock.Time[Story],
        begun = Bool,
        conversation = Conversation.State[Story],
        fx = ScreenFx.State,
        cast = List[String],
        backlog = Backlog.State,
        slots = SaveSlots.State,
        screen = Screen
    }

    pub def width(): Float64 = 480.0
    pub def height(): Float64 = 300.0

    pub def initial(): World = initialWith(SaveSlots.empty(6, 3))

    pub def initialWith(slots: SaveSlots.State): World =
        { t = 0.0, now = Clock.zero(), begun = false, conversation = Conversation.empty(), fx = ScreenFx.empty("meadow"),
          cast = Nil, backlog = Backlog.empty(200), slots = slots, screen = Screen.Talk }

    pub def firstNode(): String = "Gate"

    pub def begin(res: Res.Res, w: World): World =
        Conversation.open(res#dialogue, firstNode(), w#now, hooks(), { begun = true | w })

    // ── コマンド ──

    pub def hooks(): Conversation.Hooks[World] =
        { command = onCommand, line = onLine, chose = Backlog.recordChoice, snapshot = snapshotOf, reset = resetTo }

    def argOf(i: Int32, cmd: Yarn.Command): String = List.nth(i, cmd#args) |> Option.getWithDefault("")

    def onCommand(replay: Conversation.Replay, cmd: Yarn.Command, w: World): (World, Conversation.Wants) =
        let live = replay == Conversation.Replay.Live;
        let key = argOf(0, cmd);
        match cmd#name {
            case "bg" =>
                let seconds = if (live) 0.6 else 0.0;
                (ScreenFx.setBg(key, seconds, w), if (live) Conversation.Wants.LineWait(seconds) else Conversation.Wants.Nothing)
            case "show" => ({ cast = key :: List.filter(k -> k != key, w#cast) | w }, Conversation.Wants.Nothing)
            case "hide" => ({ cast = List.filter(k -> k != key, w#cast) | w }, Conversation.Wants.Nothing)
            case "shake" => (if (live) ScreenFx.addShake(0.8, w) else w, Conversation.Wants.Nothing)
            case "beat" => (w, Conversation.Wants.Wait(Option.getWithDefault(0.5, Float64.fromString(key))))
            case "hold" => (w, Conversation.Wants.WaitOrTap(Option.getWithDefault(2.0, Float64.fromString(key))))
            case _ => (w, Conversation.Wants.Nothing)
        }

    /// 舞台（背景と立ち絵の並び）を 1 本の字にして Json へ。
    def snapshotOf(w: World): Json = Json.JString("${w#fx#bg}|${String.intercalate(",", w#cast)}")

    def resetTo(json: Json, w: World): World = match json {
        case Json.JString(text) => match String.splitOn({ substr = "|" }, text) {
            case bg :: casts :: Nil =>
                { fx = ScreenFx.empty(bg), cast = List.filter(k -> k != "", String.splitOn({ substr = "," }, casts)) | w }
            case _ => w
        }
        case _ => w
    }

    // ── 履歴・セーブ・戻る ──

    /// 行が出たら履歴へ足し、ノードへ入った時はオートセーブする（Silent の流し直しでは書かない）。
    def onLine(replay: Conversation.Replay, line: Yarn.Line, w: World): World =
        let w1 = Backlog.recordLine(replay, line, w);
        if (replay == Conversation.Replay.Silent) w1
        else metaOf(w1) |> Option.map(m -> SaveSlots.autosave(w1#conversation#entry#node, m, w1)) |> Option.getWithDefault(w1)

    /// 枠の見出しは今の行・中身は戻る先の Json。出している行が無ければ None。
    def metaOf(w: World): Option[SaveSlots.Meta] =
        Conversation.markOf(w) |> Option.map(mark ->
            { stamp = "${Float64.truncateToInt32(w#t)} 秒", place = w#fx#bg, excerpt = Conversation.view(w)#line, payload = Conversation.markToJson(mark) })

    /// 1 つ前の台詞へ戻る。
    pub def rollback(res: Res.Res, w: World): World = Backlog.rollback(res#dialogue, w#now, hooks(), w)

    pub def saveTo(slot: Int32, w: World): World =
        metaOf(w) |> Option.map(m -> SaveSlots.save(slot, m, w)) |> Option.map(fst) |> Option.getWithDefault(w)

    pub def quickSave(w: World): World = metaOf(w) |> Option.map(m -> SaveSlots.quicksave(m, w)) |> Option.getWithDefault(w)

    /// 枠の続きから始める（空の枠は何もしない）。履歴は今の台詞から始め直す。
    pub def loadFrom(res: Res.Res, slot: Int32, w: World): World =
        SaveSlots.entryAt(slot, w) |> Option.flatMap(e -> Conversation.markFromJson(e#payload))
            |> Option.map(mark -> Backlog.restart(Conversation.restoreTo(res#dialogue, w#now, hooks(), mark, { screen = Screen.Talk | w })))
            |> Option.getWithDefault(w)

    // ── 描き出し・テスト用に読み進める ──

    /// 待ちと字送りを全部済ませる。
    pub def settle(res: Res.Res, w: World): World =
        let now = Clock.after(10.0, w#now);
        Conversation.tick(res#dialogue, 40.0, 10.0, now, hooks(), ScreenFx.tick(10.0, { now = now | w }))

    /// 今の台詞を読み終えて次へ。
    pub def readOn(res: Res.Res, w: World): World =
        let w1 = settle(res, w);
        Conversation.advance(res#dialogue, w1#now, hooks(), w1) |> settle(res)

    /// i 番目の選択肢を選んで読み終える。
    pub def pickOption(res: Res.Res, i: Int32, w: World): World =
        Conversation.pick(res#dialogue, i, w#now, hooks(), settle(res, w)) |> settle(res)

    pub def readOnN(res: Res.Res, n: Int32, w: World): World =
        if (n <= 0) w else readOnN(res, n - 1, readOn(res, w))
}
