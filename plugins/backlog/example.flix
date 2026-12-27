// app() をそのまま起動するか、ゲームの App へ足す。World に conversation・backlog・isShown の欄を持つ形（base はゲームのテーマ）:
//   let look = base;
//   app |> App.withUi({ view = BacklogExample.view, update = (m, w) -> {
//              let next = BacklogExample.update(program(), Clock.nowOf(w#clock), hooks(), m,
//                  { conversation = w#conversation, backlog = w#backlog, isShown = w#isShown });
//              { conversation = next#conversation, backlog = next#backlog, isShown = next#isShown | w } } })
//       |> App.withUiTheme(_ -> look)
// app() の Clock.zero() と program()・hooks() は、ゲームの時計の今の時刻・台本・hooks に替える。
// セーブ時に Backlog.readKeys で保存した既読情報を、ロード時に restore で空の履歴へ戻す。
mod BacklogExample {
    use Plugin.Backlog
    use Plugin.Conversation
    use Util.Json.Json
    use fge::{App, Clock, Label, Ui, Yarn}

    pub enum Story

    pub enum Msg with Eq {
        case Return(Int32)
        case Close
        case Show
    }

    pub type alias State = { conversation = Conversation.State[Story], backlog = Backlog.State, isShown = Bool }

    pub def app(): App.App[State, {}] =
        App.make(sample())
            |> App.withUi({ view = view, update = (msg, s) -> update(program(), Clock.zero(), hooks(), msg, s) })

    pub def restore(limit: Int32, keys: List[String]): Backlog.State =
        let world = Backlog.withRead(keys, { backlog = Backlog.empty(limit) });
        world#backlog

    pub def program(): Yarn.Program =
        let line = (n, speaker, text) -> "{'kind':'line','line':${n},'speaker':'${speaker}','text':'${text}'}";
        let tree = "{'version':2,'files':['talk.yarn'],'variables':[],'nodes':[{'title':'Start','file':'talk.yarn','line':1,'headers':[],'body':["
            + line(2, "店主", "いらっしゃい。") + "," + line(3, "旅人", "この町は初めてです。") + ","
            + line(4, "店主", "それなら地図を持っていきな。") + ","
            + "{'kind':'options','line':5,'options':[{'line':5,'text':'地図を受け取る','body':[" + line(6, "旅人", "ありがとう。") + ","
            + line(7, "店主", "北の橋は夜になると閉まるから、気を付けて。") + "]}]}]}]}";
        Yarn.fromJson(String.replace(src = "'", dst = "\"", tree)) |> Option.getWithDefault(Yarn.empty())

    pub def hooks(): Conversation.Hooks[State] =
        { command = (_, _, w) -> (w, Conversation.Wants.Nothing),
          line = Backlog.recordLine,
          chose = Backlog.recordChoice,
          snapshot = _ -> Json.JNull,
          reset = (_, w) -> w }

    pub def sample(): State =
        let start = Conversation.open(program(), "Start", Clock.zero(), hooks(),
            { conversation = Conversation.empty(), backlog = Backlog.empty(200), isShown = true });
        let next = w -> Conversation.advance(program(), Clock.zero(), hooks(), Conversation.revealAll(w));
        start |> next |> next |> next |> w -> Conversation.pick(program(), 0, Clock.zero(), hooks(), w) |> next

    pub def update(script: Yarn.Program, now: Clock.Time[Story], rules: Conversation.Hooks[State], msg: Msg, s: State): State = match msg {
        case Msg.Return(i) => { isShown = false | Backlog.rollbackTo(script, now, rules, i, s) }
        case Msg.Close => { isShown = false | s }
        case Msg.Show => { isShown = true | s }
    }

    pub def view(s: { backlog = Backlog.State, isShown = Bool | r }): Ui.Node[Msg] =
        if (not s#isShown) Ui.button("履歴", Msg.Show) |> Ui.key(Ui.Key.Name("show"))
            else Ui.panel(Ui.Surface.Window, Ui.column(
                Ui.text(Ui.Role.Heading, "履歴") ::
                rows(List.toVector(List.reverse(Backlog.view(s)))) ::
                (Ui.row((Ui.button("閉じる", Msg.Close) |> Ui.key(Ui.Key.Name("close"))) :: Nil) |> Ui.justify(Ui.Justify.End)) :: Nil))
                |> Ui.width(Ui.Size.Percent(1.0))
                |> Ui.maxWidth(860.0)

    def rows(items: Vector[Backlog.Item]): Ui.Node[Msg] =
        if (Vector.length(items) == 0) Ui.text(Ui.Role.Body, "—")
        else Ui.list("backlog", Vector.length(items), n -> row(Vector.get(n, items)))
            // WhyNot: 行の高さを 1 行ぶんの既定にしない — 本文 2 行に面の上下の余白を足さないと字が枠に被る。
            |> Ui.rowHeight(rowHeight())
            |> Ui.gap(Ui.Gap.Px(rowGap()))
            // WhyNot: 一覧の高さを窓の残りに任せない — 1 行に満たない端の空きが目立つ。
            |> Ui.height(Ui.Size.Px(heightOf(Int32.min(4, Vector.length(items)))))
            |> Ui.itemIds(n -> Vector.get(n, items)#i)

    def rowHeight(): Float64 = 104.0

    def rowGap(): Float64 = 8.0

    def heightOf(shown: Int32): Float64 =
        Int32.toFloat64(shown) * rowHeight() + Int32.toFloat64(shown - 1) * rowGap()

    def row(item: Backlog.Item): Ui.Node[Msg] =
        let who = if (item#kind == Backlog.Kind.Chose) "選択" else item#speaker;
        Ui.panel(Ui.Surface.Item, Ui.row(
            (Ui.text(Ui.Role.Body, who) |> Ui.width(Ui.Size.Px(72.0))) ::
            (Ui.label(Label.of(Ui.Role.Body, item#text) |> Label.maxLines(2)) |> Ui.width(Ui.Size.Grow(1.0))) :: Nil))
            |> Ui.onPress(Msg.Return(item#i))
            |> Ui.enabled(item#canReturn)
}
