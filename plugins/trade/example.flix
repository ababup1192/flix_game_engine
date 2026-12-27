// app() をそのまま起動するか、ゲームの App へ足す。State を World の欄 shop に持つ形（base はゲームのテーマ）:
//   let look = TradeExample.theme(base);
//   app |> App.withUi({ view = w -> TradeExample.view(w#shop), update = (m, w) -> { shop = TradeExample.update(m, w#shop) | w } })
//       |> App.withUiTheme(_ -> look)
// 品・所持金はゲームの値に置き換え、取引ごとに最新の残高と在庫を渡す。
mod TradeExample {
    use fge::{App, Color, PxSpriteAtlas, Ui, UiTheme}

    pub enum Msg with Eq {
        case Choose(Int32)
        case Buy
        case Sell
    }

    pub type alias Goods = { name = String, note = String, picture = String, price = Int32, sellPrice = Int32, owned = Int32, stock = Int32 }

    pub type alias State = { gold = Int32, goods = List[Goods], chosen = Int32 }

    pub def initial(): State =
        let goods = (name, note, picture, price, sellPrice, owned, stock) ->
            { name = name, note = note, picture = picture, price = price, sellPrice = sellPrice, owned = owned, stock = stock };
        { gold = 20, chosen = 0, goods =
            goods("りんご", "少しだけ元気が出る。", "shop_apple", 6, 3, 0, 5) ::
            goods("パン", "腹持ちがいい。", "shop_bread", 8, 4, 2, 3) ::
            goods("ランプ", "暗い道を照らす。", "shop_lamp", 12, 6, 0, 1) ::
            goods("地図", "町の外まで載っている。", "shop_map", 30, 15, 0, 1) ::
            goods("鍵", "どこかの扉の鍵。", "shop_key", 10, 5, 0, 0) :: Nil }

    pub def app(): App.App[State, {}] =
        let art = pictures();
        // WhyNot: withUiTheme の関数の中でテーマを組まない — 毎コマ組み直す。
        let look = theme(UiTheme.development());
        App.make(initial())
            |> App.withUi({ view = view, update = update })
            |> App.withUiTheme(_ -> look)
            |> App.withGeneratedTextures(_ -> art)

    pub def theme(base: UiTheme.Theme): UiTheme.Theme = base |> UiTheme.withBox("detail", UiTheme.box()) |> UiTheme.withBox("icon", { padding = Ui.Gap.Small | UiTheme.box() })

    pub def chosenOf(s: State): Option[Goods] =
        List.drop(s#chosen, s#goods) |> List.head

    def marketOf(s: State, g: Goods): Plugin.Trade.Market = { gold = s#gold, owned = g#owned, stock = g#stock }

    def trade(deal: (Int32, Plugin.Trade.Market) -> Plugin.Trade.Market, priceOf: Goods -> Int32, s: State): State =
        match chosenOf(s) {
            case None => s
            case Some(g) =>
                let after = deal(priceOf(g), marketOf(s, g));
                let goods = s#goods |> List.map(x -> if (x#name == g#name) { owned = after#owned, stock = after#stock | x } else x);
                { gold = after#gold, goods = goods | s }
        }

    pub def update(msg: Msg, s: State): State = match msg {
        case Msg.Choose(i) => { chosen = i | s }
        case Msg.Buy => trade(Plugin.Trade.buy, g -> g#price, s)
        case Msg.Sell => trade(Plugin.Trade.sell, g -> g#sellPrice, s)
    }

    pub def view(s: State): Ui.Node[Msg] =
        let header = Ui.row(
            Ui.text(Ui.Role.Heading, "店") :: Ui.spacer() ::
            Ui.image("shop_coin", { x = 28.0, y = 28.0 }) ::
            Ui.text(Ui.Role.Numeric, "${s#gold}") :: Nil);
        let lines = List.zipWithIndex(s#goods) |> List.map(p -> { let (i, g) = p; line(s, i, g) });
        let shelf = Ui.column(lines) |> Ui.width(Ui.Size.Grow(1.0));
        let detail = chosenOf(s) |> Option.map(g -> card(s, g)) |> Option.getWithDefault(Ui.none());
        Ui.panel(Ui.Surface.Window, Ui.column(header :: (Ui.row(shelf :: detail :: Nil) |> Ui.align(Ui.Align.Stretch)) :: Nil))
            |> Ui.width(Ui.Size.Percent(1.0))
            |> Ui.maxWidth(860.0)

    def line(s: State, i: Int32, g: Goods): Ui.Node[Msg] =
        let price =
            if (g#stock == 0)
                Ui.row(Ui.text(Ui.Role.Caption, "売り切れ") :: Nil) |> Ui.justify(Ui.Justify.End)
            else Ui.row(
                    Ui.image("shop_coin", { x = 20.0, y = 20.0 }) ::
                    (Ui.text(Ui.Role.Numeric, "${g#price}") |> Ui.textAlign(Ui.TextAlign.End) |> Ui.width(Ui.Size.Px(32.0))) :: Nil)
                |> Ui.justify(Ui.Justify.End)
                |> Ui.enabled(s#gold >= g#price);
        Ui.panel(Ui.Surface.Item, Ui.row(
            Ui.card("icon", Ui.image(g#picture, { x = 36.0, y = 36.0 })) ::
            (Ui.text(Ui.Role.Body, g#name) |> Ui.width(Ui.Size.Grow(1.0))) ::
            (price |> Ui.width(Ui.Size.Px(100.0))) ::
            (Ui.text(Ui.Role.Caption, "所持 ${g#owned}") |> Ui.textAlign(Ui.TextAlign.End) |> Ui.width(Ui.Size.Px(104.0))) :: Nil))
            |> Ui.onPress(Msg.Choose(i))
            |> Ui.selected(i == s#chosen)
            |> Ui.key(Ui.Key.Item("goods", i))

    def card(s: State, g: Goods): Ui.Node[Msg] =
        let m = marketOf(s, g);
        let buy = Ui.button("買う", Msg.Buy)
            |> Ui.enabled(Plugin.Trade.buy(g#price, m)#owned != m#owned)
            |> Ui.width(Ui.Size.Grow(1.0))
            |> Ui.key(Ui.Key.Name("buy"));
        let sell = Ui.button("売る +${g#sellPrice}", Msg.Sell)
            |> Ui.enabled(Plugin.Trade.sell(g#sellPrice, m)#owned != m#owned)
            |> Ui.width(Ui.Size.Grow(1.0))
            |> Ui.key(Ui.Key.Name("sell"));
        let reason =
            if (g#stock == 0) "売り切れです"
            else if (s#gold < g#price) "所持金が足りません"
            else "";
        Ui.card("detail", Ui.column(
            Ui.spacer() ::
            (Ui.image(g#picture, { x = 144.0, y = 144.0 }) |> Ui.alignSelf(Ui.Align.Center)) ::
            Ui.text(Ui.Role.Heading, g#name) ::
            Ui.text(Ui.Role.Body, g#note) ::
            Ui.text(Ui.Role.Caption, "在庫 ${g#stock}") ::
            Ui.spacer() ::
            (if (reason == "") Ui.none() else Ui.text(Ui.Role.Caption, reason)) ::
            Ui.row(buy :: sell :: Nil) :: Nil))
            |> Ui.textAlign(Ui.TextAlign.Center)
            |> Ui.width(Ui.Size.Px(320.0))

    pub def visitShop(): Plugin.Trade.Market =
        let market = { gold = 10, owned = 0, stock = 2 };
        let bought = Plugin.Trade.buy(6, market);
        Plugin.Trade.sell(3, bought)

    // ── ドット絵。自分のテクスチャ名に替えれば、ここから下と app() の withGeneratedTextures は消せる ──

    def pictures(): List[App.GeneratedTexture] =
        picture("shop_apple",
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
        picture("shop_bread",
            "............" ::
            "............" ::
            "...kkkkkk..." ::
            "..ksssssskk." ::
            ".kssyssyssk." ::
            "kssyssyssssk" ::
            "ksssssssssnk" ::
            "knssssssnnk." ::
            "knnnnnnnnnk." ::
            ".knnnnnnnk.." ::
            "..kkkkkkk..." ::
            "............" :: Nil) ::
        picture("shop_lamp",
            "...kkkkkk..." ::
            "..k......k.." ::
            "..kkkkkkkk.." ::
            ".kaaaaaaaak." ::
            "..kyyyyyyk.." ::
            "..kyywwyyk.." ::
            ".kyywwwwyyk." ::
            ".kyyywwyyyk." ::
            "..kyyyyyyk.." ::
            "...kyyyyk..." ::
            ".kaaaaaaaak." ::
            ".kkkkkkkkkk." :: Nil) ::
        picture("shop_map",
            "............" ::
            "kkk....kkk.." ::
            "kwwkkkkwwwk." ::
            "kwwkwwkwwwk." ::
            "kwbkwwkwrwk." ::
            "kbbkwwkrwrk." ::
            "kwbkbwkwrwk." ::
            "kwwkwbkwwwk." ::
            "kggkwwkbbwk." ::
            "kgwkwwkwwwk." ::
            ".kk.kkkk.kk." ::
            "............" :: Nil) ::
        picture("shop_key",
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
            "............" :: Nil) ::
        picture("shop_coin",
            "....kkkk...." ::
            "..kkyyyykk.." ::
            ".kyywwyyyyk." ::
            ".kywyyyyyyk." ::
            "kyyyyksyyyyk" ::
            "kyyyyksyyyyk" ::
            "kyyyyksyyyyk" ::
            "kyyyyksyyyyk" ::
            ".kyyyyyyysk." ::
            ".kyyyyyysyk." ::
            "..kkyyyykk.." ::
            "....kkkk...." :: Nil) :: Nil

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
            case 'b' => of(92, 142, 214)
            case 'n' => of(150, 100, 62)
            case 's' => of(196, 140, 86)
            case 'a' => of(148, 156, 170)
            case _ => 0
        }
}
