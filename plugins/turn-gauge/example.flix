// app() をそのまま起動するか、ゲームの App へ足す。State を World の欄 turns に持つ形（base はゲームのテーマ）:
//   let look = TurnGaugeExample.theme(base);
//   app |> App.withUi({ view = w -> TurnGaugeExample.view(w#turns), update = (m, w) -> { turns = TurnGaugeExample.update(m, w#turns) | w } })
//       |> App.withUiTheme(_ -> look)
// actors をゲームのユニットに置き換える。行動確定時に update へ Msg.Act を渡す。id は一意、speed と cost は正の値。
// theme は Card の面を差し替えて敵の赤い縁を描く。base に Card の面の絵がある時は、cardFace の味方側にその絵を描く。
mod TurnGaugeExample {
    use Plugin.TurnGauge
    use fge::{App, Color, PxSpriteAtlas, RawDraw, Render, Ui, UiTheme}

    pub type alias Actor = { id = Int32, speed = Int32, gauge = Int32, name = String, isFoe = Bool, picture = String }

    pub enum Msg with Eq {
        case Act
    }

    pub type alias State = { actors = List[Actor] }

    pub def initial(): State =
        let actor = (id, speed, name, isFoe, picture) ->
            { id = id, speed = speed, gauge = 0, name = name, isFoe = isFoe, picture = picture };
        { actors = actor(1, 3, "ソラ", false, "turn_ally1") :: actor(2, 4, "ナギ", false, "turn_ally2") ::
                   actor(3, 4, "カゲ", true, "turn_enemy") :: Nil }

    pub def app(): App.App[State, {}] =
        let art = pictures();
        App.make(initial())
            |> App.withUi({ view = view, update = update })
            |> App.withUiTheme(_ -> theme(UiTheme.development()))
            |> App.withGeneratedTextures(_ -> art)

    pub def theme(base: UiTheme.Theme): UiTheme.Theme =
        let edge = { left = 2.0, top = 2.0, right = 2.0, bottom = 2.0 };
        base
            |> UiTheme.withBox("turn", UiTheme.box())
            |> UiTheme.withBox("foe", UiTheme.box())
            |> UiTheme.withFrame(Ui.Surface.Card, edge, cardFace)

    def cardFace(f: UiTheme.FaceInput): List[Render.PlacedItem] =
        let card = RawDraw.box(f#rect#size, UiTheme.colorOf(UiTheme.Slot.Card, f#palette), 0) |> Render.rounded(12.0);
        let item =
            if (f#variant == Ui.Variant.Custom("foe")) card |> Render.outline(Color.rgb8(214, 82, 74), 2.0)
            else card;
        { at = f#rect#position, item = item } :: Nil

    def rules(cost: Int32): TurnGauge.Rules[Actor] = {
        cost = cost, id = a -> a#id, rate = a -> a#speed,
        charge = a -> a#gauge, update = (a, n) -> { gauge = n | a }
    }

    pub def previewIds(cost: Int32, count: Int32, actors: List[Actor]): List[Int32] =
        List.map(a -> a#id, TurnGauge.preview(rules(cost), count, actors))

    pub def update(msg: Msg, s: State): State = match msg {
        case Msg.Act =>
            let r = rules(cost());
            match TurnGauge.next(r, s#actors) {
                case None => s
                case Some(actor) =>
                    let dt = TurnGauge.ticks(r, actor);
                    let step = u -> TurnGauge.advance(r, dt, if (u#id == actor#id) TurnGauge.spend(r, u) else u);
                    { actors = List.map(step, s#actors) }
            }
    }

    pub def view(s: State): Ui.Node[Msg] =
        let order = previewIds(cost(), 6, s#actors)
            |> List.filterMap(id -> List.find(a -> a#id == id, s#actors));
        let now = match order {
            case actor :: _ => current(actor)
            case Nil => Ui.none()
        };
        let later = List.zipWithIndex(List.drop(1, order)) |> List.map(p -> { let (i, actor) = p; upcoming(i + 2, actor) });
        Ui.panel(Ui.Surface.Window, Ui.column(
            Ui.text(Ui.Role.Heading, "行動順") ::
            (Ui.row(now :: later) |> Ui.align(Ui.Align.Start)) :: Nil))

    def current(actor: Actor): Ui.Node[Msg] =
        Ui.card(frameOf(actor), Ui.column(
            slot(Ui.text(Ui.Role.Caption, "今")) ::
            portrait(actor, 96.0) ::
            slot(Ui.text(Ui.Role.Heading, actor#name)) ::
            side(actor) ::
            (Ui.button("${actor#name}が行動", Msg.Act) |> Ui.variant(Ui.Variant.Primary) |> Ui.key(Ui.Key.Name("act"))) :: Nil)
            |> Ui.align(Ui.Align.Center) |> Ui.justify(Ui.Justify.Center))
            |> Ui.width(Ui.Size.Px(220.0))
            |> Ui.height(Ui.Size.Px(cardHeight()))
            |> Ui.selected(true)

    def upcoming(place: Int32, actor: Actor): Ui.Node[Msg] =
        Ui.card(frameOf(actor), Ui.column(
            slot(Ui.text(Ui.Role.Caption, if (place == 2) "次" else "${place}")) ::
            portrait(actor, 56.0) ::
            slot(Ui.text(Ui.Role.Body, actor#name)) ::
            side(actor) :: Nil)
            |> Ui.align(Ui.Align.Center) |> Ui.justify(Ui.Justify.Center))
            |> Ui.width(Ui.Size.Px(108.0))
            |> Ui.height(Ui.Size.Px(cardHeight()))
            |> Ui.key(Ui.Key.Item("turn", place))

    def frameOf(actor: Actor): String = if (actor#isFoe) "foe" else "turn"

    def cardHeight(): Float64 = 324.0

    // WhyNot: 字の高さに任せない — 字の形で枠ごとに 1〜3px ずれる。
    def slot(child: Ui.Node[Msg]): Ui.Node[Msg] =
        Ui.column(child :: Nil) |> Ui.align(Ui.Align.Center) |> Ui.justify(Ui.Justify.Center) |> Ui.height(Ui.Size.Px(32.0))

    // WhyNot: 敵味方を色だけで分けない — 色の見分けにくい人にも、絵の形と字で分かるようにする。
    def side(actor: Actor): Ui.Node[Msg] =
        let mark = if (actor#isFoe) "turn_foemark" else "turn_allymark";
        slot(Ui.row(Ui.image(mark, { x = 15.0, y = 15.0 }) :: Ui.text(Ui.Role.Caption, if (actor#isFoe) "敵" else "味方") :: Nil)
            |> Ui.align(Ui.Align.Center))

    def portrait(actor: Actor, side: Float64): Ui.Node[Msg] =
        Ui.image(actor#picture, { x = side, y = side })

    def cost(): Int32 = 6

    // ── ドット絵。自分のテクスチャ名に替えれば、ここから下と app() の withGeneratedTextures は消せる ──

    def pictures(): List[App.GeneratedTexture] =
        picture("turn_foemark",
            "....r...." ::
            "...rrr..." ::
            "..rrrrr.." ::
            ".rrrrrrr." ::
            "rrrrrrrrr" ::
            ".rrrrrrr." ::
            "..rrrrr.." ::
            "...rrr..." ::
            "....r...." :: Nil) ::
        picture("turn_allymark",
            "...bbb..." ::
            ".bbbbbbb." ::
            ".bbbbbbb." ::
            "bbbbbbbbb" ::
            "bbbbbbbbb" ::
            "bbbbbbbbb" ::
            ".bbbbbbb." ::
            ".bbbbbbb." ::
            "...bbb..." :: Nil) ::
        picture("turn_ally1",
            "....kkkk...." ::
            "...knnnnk..." ::
            "..knnnnnnk.." ::
            "..kpkppkpk.." ::
            "..kppppppk.." ::
            "...kppppk..." ::
            "..kkbbbbkk.." ::
            ".kbkbbbbkbk." ::
            ".kpkbbbbkpk." ::
            "..kkbbbbkk.." ::
            "...knkknk..." ::
            "...kk..kk..." :: Nil) ::
        picture("turn_ally2",
            "....kkkk...." ::
            "...kyyyyk..." ::
            "..kyyyyyyk.." ::
            ".kypkppkpyk." ::
            ".kyppppppyk." ::
            ".kyykppkyyk." ::
            "..kkggggkk.." ::
            ".kgkggggkgk." ::
            ".kpkggggkpk." ::
            "..kkggggkk.." ::
            "...knkknk..." ::
            "...kk..kk..." :: Nil) ::
        picture("turn_enemy",
            "k..........k" ::
            "kk........kk" ::
            "krk.kkkk.krk" ::
            ".krkrrrrkrk." ::
            "..krrrrrrk.." ::
            ".krrrrrrrrk." ::
            ".krywrrywrk." ::
            ".krrrrrrrrk." ::
            ".krrkwkwrrk." ::
            "..krrrrrrk.." ::
            "...krkkrk..." ::
            "...kk..kk..." :: Nil) :: Nil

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
            case 'y' => of(236, 190, 80)
            case 'b' => of(92, 142, 214)
            case 'g' => of(108, 176, 92)
            case 'n' => of(150, 100, 62)
            case 'p' => of(232, 186, 150)
            case _ => 0
        }
}
