// app() をそのまま起動するか、ゲームの App へ足す。State を World の欄 loot に持つ形（base はゲームのテーマ）:
//   let look = ToastQueueExample.theme(base);
//   app |> App.withUi({ view = w -> ToastQueueExample.view(w#loot), update = (m, w) -> { loot = ToastQueueExample.update(m, w#loot) | w } })
//       |> App.withUiTheme(_ -> look)
// loot#clock は App.addClock で進める。ゲームの時計を使う時は clock の欄を外して、その時刻を渡す。
pub mod ToastQueueExample {
    use Plugin.ToastQueue
    use fge::{App, Clock, Color, PxSpriteAtlas, Ui, UiTheme}

    pub enum Tag

    pub enum Msg with Eq {
        case Pick(String)
    }

    pub type alias Loot = { name = String, picture = String }

    pub type alias State = { clock = Clock.Clock[Tag], toasts = ToastQueue.Queue[Loot, Tag] }

    pub def initial(): State = { clock = Clock.start(), toasts = ToastQueue.empty("loot") }

    pub def app(): App.App[State, {}] =
        let art = pictures();
        // WhyNot: withUiTheme の関数の中でテーマを組まない — 毎コマ組み直す。
        let look = theme(UiTheme.development());
        App.make(initial())
            |> App.addClock({ clockOf = s -> s#clock, withClock = (c, s) -> { clock = c | s }, paceOf = _ -> Clock.paceOf(Clock.Run.Running) })
            |> App.withUi({ view = view, update = update })
            |> App.withUiTheme(_ -> look)
            |> App.withGeneratedTextures(_ -> art)

    pub def theme(base: UiTheme.Theme): UiTheme.Theme = UiTheme.withBox("news", UiTheme.box(), base)

    pub def update(msg: Msg, s: State): State = match msg {
        case Msg.Pick(name) =>
            let loot = { name = name, picture = if (name == "りんご") "toast_apple" else "toast_key" };
            { toasts = ToastQueue.push(Clock.nowOf(s#clock), ToastQueue.toast(name, loot), s#toasts) | s }
    }

    pub def view(s: State): Ui.Node[Msg] =
        let pick = (picture, name) -> Ui.button("${name}を拾う", Msg.Pick(name)) |> Ui.key(Ui.Key.Name(picture));
        let actions = Ui.row(pick("apple", "りんご") :: pick("key", "鍵") :: Nil)
            |> Ui.justify(Ui.Justify.Center);
        let news = ToastQueue.view(Clock.nowOf(s#clock), s#toasts, newsRow)
            |> Ui.width(Ui.Size.Px(320.0))
            |> Ui.anchor(Ui.Align.End, Ui.Align.Start);
        Ui.stack(
            (Ui.column(actions :: Nil) |> Ui.justify(Ui.Justify.End) |> Ui.align(Ui.Align.Center) |> Ui.fill) ::
            news :: Nil)
            |> Ui.padding(Ui.Gap.Large)
            |> Ui.fill

    def newsRow(e: ToastQueue.Entry[Loot]): Ui.Node[Msg] =
        Ui.card("news", Ui.row(
            Ui.image(e#payload#picture, { x = 40.0, y = 40.0 }) ::
            (Ui.text(Ui.Role.Body, e#payload#name) |> Ui.width(Ui.Size.Grow(1.0))) ::
            Ui.text(Ui.Role.Numeric, "×${e#count}") :: Nil)
            |> Ui.align(Ui.Align.Center))

    // ── ドット絵。自分のテクスチャ名に替えれば、ここから下と app() の withGeneratedTextures は消せる ──

    def pictures(): List[App.GeneratedTexture] =
        picture("toast_apple",
            "......k....." ::
            "......kgg..." ::
            ".....kggg..." ::
            "..kkkkkkkk.." ::
            ".krrrrrrrrk." ::
            "krwwrrrrrrrk" ::
            "krwrrrrrrrrk" ::
            "krrrrrrrrrrk" ::
            "krrrrrrrrrrk" ::
            ".krrrrrrrrk." ::
            "..krrkkrrk.." ::
            "...kk..kk..." :: Nil) ::
        picture("toast_key",
            "............" ::
            "..kkkk......" ::
            ".kyyyyk....." ::
            "kyyk.yyk...." ::
            "kyk..kyk...." ::
            "kyyk.yyk...." ::
            ".kyyyyyykkk." ::
            "..kkkkyyyyyk" ::
            "......kyykyk" ::
            ".......kk.kk" ::
            "............" ::
            "............" :: Nil) :: Nil

    /// 1 文字 = 1 画素の小さな絵。同じ名前で Ui.image から引く。
    def picture(name: String, rows: List[String]): App.GeneratedTexture =
        let width = List.head(rows) |> Option.map(String.length) |> Option.getWithDefault(0);
        let argb = rows |> List.flatMap(String.toList) |> List.map(ink) |> List.toVector;
        { name = name, key = name, image = { width = width, height = List.length(rows), argb = argb } }

    def ink(c: Char): Int32 =
        let of = (r, g, b) -> PxSpriteAtlas.argbOf(Color.rgb8(r, g, b));
        match c {
            case 'k' => of(30, 24, 32)
            case 'w' => of(244, 240, 232)
            case 'r' => of(214, 82, 74)
            case 'g' => of(108, 176, 92)
            case 'y' => of(236, 190, 80)
            case _ => 0
        }
}
