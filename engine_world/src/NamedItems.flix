// NamedItems — 描画物（Render.PlacedItem）に、ゲームの一覧（GameCatalog）の名前を付ける。
// 描く時も一覧の枠を測る時も同じ列を使うので、名前と絵がずれない。書き方の見本は docs/game-catalog.md。
pub mod NamedItems {
    // WhyNot: 名前を字で持たない — view は毎コマ呼ばれるので、一覧を書く時だけ字にする。
    enum GroupData({ owner = Owner, items = List[Render.PlacedItem] })

    enum Owner {
        case Named(Unit -> String)
        case Unnamed(String)
    }

    /// 描画物のまとまり 1 つ。named か unnamed でしか作れない。
    pub type alias Group = GroupData

    /// 名前の付いた部品。items が空なら、その画面には出ていない事になる。
    pub def named(k: k, items: List[Render.PlacedItem]): Group with GameCatalog.Entry[k] =
        GroupData.GroupData({ owner = Owner.Named(() -> GameCatalog.idOf(k)), items = items })

    /// App.withUi の画面の部品に、一覧の名前を付ける。枠は並べた結果から測るので、named の列には入れない。
    // WhyNot: Ui.key(Name("…")) に字で書かせない — case の名前を変えた時に、一覧とつながらなくなっても型で止まらない。
    pub def withUiName(k: k, node: Ui.Node[msg]): Ui.Node[msg] with GameCatalog.Entry[k] =
        Ui.key(Ui.Key.Name(GameCatalog.idOf(k)), node)

    /// 画面を暗くする幕のように、名前で呼ぶ事の無い物。what は何かの 1 語（"画面を暗くする幕"）で、一覧に数と一緒に出る。
    pub def unnamed(what: String, items: List[Render.PlacedItem]): Group = GroupData.GroupData({ owner = Owner.Unnamed(what), items = items })

    /// 並べた順のままの描画物（App.withView が返す物）。
    pub def itemsOf(groups: List[Group]): List[Render.PlacedItem] =
        groups |> List.flatMap(g -> { let GroupData.GroupData(r) = g; r#items })

    /// 名前ごとの範囲。named 1 回が 1 つの範囲になる。sizeOf は絵の名前から寸法を引く。
    // WhyNot: 同じ名前の物を全部 1 つの範囲にしない — 離れた 2 か所に出る物（HP バーなど）の間まで囲む。
    pub def boundsOf(sizeOf: String -> Option[GameEngine.TextureInfo], groups: List[Group]): List[GameCatalog.PartBounds] =
        let measured = groups |> List.filterMap(g -> {
            let GroupData.GroupData(r) = g;
            forM (
                id   <- nameOf(r#owner);
                rect <- rectsOf(sizeOf, r#items) |> List.reduceLeft(union)
            ) yield (id, rect)
        });
        measured |> List.map(fst) |> List.distinct |> List.map(id ->
            { id = id, rects = measured |> List.filterMap(match (key, rect) -> if (key == id) Some(rect) else None) })

    /// 名前を付けていない描画物の、what ごとの数。
    pub def unnamedCountsOf(groups: List[Group]): List[(String, Int32)] =
        let rows = groups |> List.filterMap(g -> {
            let GroupData.GroupData(r) = g;
            match r#owner {
                case Owner.Unnamed(what) => if (List.isEmpty(r#items)) None else Some((what, List.length(r#items)))
                case Owner.Named(_)      => None
            }
        });
        rows |> List.map(fst) |> List.distinct |> List.map(what ->
            (what, rows |> List.sumWith(match (w, n) -> if (w == what) n else 0)))

    /// 画面に描いた物（drawn）の中に、同じ場所の物が 1 つも無い名前。カメラで動く層に置いた部品や、描いていない部品。
    pub def misplacedIn(drawn: List[Render.PlacedItem], sizeOf: String -> Option[GameEngine.TextureInfo], groups: List[Group]): List[String] =
        let places = rectsOf(sizeOf, drawn) |> List.map(keyOf) |> List.toSet;
        groups |> List.filterMap(g -> {
            let GroupData.GroupData(r) = g;
            let own = rectsOf(sizeOf, r#items) |> List.map(keyOf) |> List.toSet;
            if (Set.isEmpty(own) or not Set.isEmpty(Set.intersection(own, places))) None else nameOf(r#owner)
        }) |> List.distinct

    def keyOf(a: Rect2.Rect2): (Float64, Float64, Float64, Float64) = (a#position#x, a#position#y, a#size#x, a#size#y)

    def nameOf(owner: Owner): Option[String] = match owner {
        case Owner.Named(id)  => Some(id())
        case Owner.Unnamed(_) => None
    }

    /// 見えている描画物の範囲。
    def rectsOf(sizeOf: String -> Option[GameEngine.TextureInfo], items: List[Render.PlacedItem]): List[Rect2.Rect2] =
        items |> List.filter(p -> alphaOf(p#item) > 0.0) |> List.map(Annotate.itemAabb(sizeOf)) |> List.filter(a -> a#size#x > 0.0 and a#size#y > 0.0)

    def alphaOf(item: Render.Item): Float64 = match item {
        case Render.Item.Sprite(x)      => x#alpha
        case Render.Item.Text(x)        => x#alpha
        case Render.Item.Box(x)         => x#alpha
        case Render.Item.Poly(x)        => x#alpha
        case Render.Item.Shader(x)      => x#alpha
        case Render.Item.MultiMesh2d(x) => x#alpha
        case Render.Item.Styled(x)      => x#alpha
        case Render.Item.Clipped(x)     => alphaOf(x#inner)
        case Render.Item.Scene3d(_)     => 1.0
    }

    def union(a: Rect2.Rect2, b: Rect2.Rect2): Rect2.Rect2 =
        let x = Float64.min(a#position#x, b#position#x);
        let y = Float64.min(a#position#y, b#position#y);
        { position = { x = x, y = y }, size = {
            x = Float64.max(a#position#x + a#size#x, b#position#x + b#size#x) - x,
            y = Float64.max(a#position#y + a#size#y, b#position#y + b#size#y) - y } }
}
