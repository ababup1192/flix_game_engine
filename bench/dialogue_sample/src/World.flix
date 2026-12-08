// WhyNot: 会話の流れ・背景の入れ替えを World の欄に平らに書き散らさない。Plugin.Conversation の State と ScreenFx の State を 1 欄ずつ持つだけ。
mod World {

    use fge::{Clock, Yarn}
    use Plugin.Conversation
    use Util.Json.Json

    /// 物語の時計の名前（Clock.Time の型引数）。
    pub enum Story

    pub type alias Entry = { speaker = String, text = String, mark = Option[Conversation.Mark] }

    pub type alias World = {
        t = Float64,
        now = Clock.Time[Story],
        begun = Bool,
        conversation = Conversation.State[Story],
        fx = ScreenFx.State,
        cast = List[String],
        log = List[Entry],
        backlogOpen = Bool
    }

    pub def width(): Float64 = 480.0
    pub def height(): Float64 = 300.0

    pub def initial(): World =
        { t = 0.0, now = Clock.zero(), begun = false, conversation = Conversation.empty(), fx = ScreenFx.empty("meadow"),
          cast = Nil, log = Nil, backlogOpen = false }

    pub def firstNode(): String = "Gate"

    pub def begin(res: Res.Res, w: World): World =
        Conversation.open(res#dialogue, firstNode(), w#now, hooks(), { begun = true | w }) |> syncLog

    // ── コマンド ──

    pub def hooks(): Conversation.Hooks[World] =
        { command = onCommand, snapshot = snapshotOf, reset = resetTo }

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

    // ── 履歴と戻る ──

    /// 新しい台詞が出ていたら履歴の頭へ足す（Conversation の serial で同じ行かを見る）。
    pub def syncLog(w: World): World =
        let v = Conversation.view(w);
        let mark = Conversation.markOf(w);
        let sameAsHead = match (List.head(w#log) |> Option.flatMap(e -> e#mark), mark) {
            case (Some(a), Some(b)) => a#serial == b#serial
            case _                  => false
        };
        if (v#line == "" or sameAsHead) w
        else { log = { speaker = v#speaker, text = v#line, mark = mark } :: w#log | w }

    /// 1 つ前の台詞へ戻る（今の台詞の履歴を捨て、前の戻る先へ流し直す）。
    pub def rollback(res: Res.Res, w: World): World = match w#log {
        case _ :: prev :: rest => match prev#mark {
            case Some(m) => { log = prev :: rest | Conversation.restoreTo(res#dialogue, w#now, hooks(), m, w) }
            case None    => w
        }
        case _ => w
    }

    // ── 描き出し・テスト用に読み進める ──

    /// 待ちと字送りを全部済ませる。
    pub def settle(res: Res.Res, w: World): World =
        let now = Clock.after(10.0, w#now);
        Conversation.tick(res#dialogue, 40.0, 10.0, now, hooks(), ScreenFx.tick(10.0, { now = now | w })) |> syncLog

    /// 今の台詞を読み終えて次へ。
    pub def readOn(res: Res.Res, w: World): World =
        let w1 = settle(res, w);
        Conversation.advance(res#dialogue, w1#now, hooks(), w1) |> settle(res) |> syncLog

    /// i 番目の選択肢を選んで読み終える。
    pub def pickOption(res: Res.Res, i: Int32, w: World): World =
        Conversation.pick(res#dialogue, i, w#now, hooks(), settle(res, w)) |> settle(res) |> syncLog

    pub def readOnN(res: Res.Res, n: Int32, w: World): World =
        if (n <= 0) w else readOnN(res, n - 1, readOn(res, w))
}
