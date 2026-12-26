// GameCatalog — ゲームに出てくる物（ルール・画面の部品・素材）の一覧。人と AI が同じ名前で話すために、名前をゲームの enum に持たせる。
// 項目・分類・説明・載せる値はゲームが決め、engine は集めて JSON にするだけ（書き出しは CatalogOut・ページは bin/fge catalog build）。
// Doc の schema の "kind": "catalog"（同じ種類の行を並べたファイル）とは別の物。書き方の見本は docs/game-catalog.md。
pub mod GameCatalog {
    use Util.Json.Json

    /// 画面に出す名前と、一覧で並べる時の分類。
    pub type alias Label = { name = String, group = String }

    /// 一覧に載る enum。
    // WhyNot: label を Map で持たない — case を足した時の書き忘れを、match の網羅の検査で止めるため。
    // all は Flix の derive に全部の case を返す物が無いので手で並べる。抜けは bin/fge catalog check が止める。
    pub trait Entry[k] with ToString[k] {
        /// 載せるセクションの題（ページのタブ）。k の値で変えない。引数は型を決めるため。
        pub def section(k: k): String
        pub def all(): List[k]
        pub def label(k: k): Label
    }

    enum FactData {
        case Doc(String, String)
        case Code(String, String, String)
        case Computed(String, String)
        case ModelNode(String, String)
        case Image(String)
        case FileText(String, String, String)
    }

    /// 項目に載せる値か、直す所 1 つ（docFact・codeFact・computedFact・modelNodeFact・imageFact・fileTextFact で作る）。
    pub type alias Fact = FactData

    /// Doc（JSON）の欄。場所だけを書き、見出しと値は bin/fge catalog が schema と Doc から読む。key の入れ子は a.b。
    pub def docFact(path: String, key: String): Fact = FactData.Doc(path, key)

    /// Flix に書いた値。name はその数が書いてある関数（"Court.dashTicks"）で、直す時に開く所。
    /// 受け取った値を返すだけの関数や、既定値を引き継ぐだけの関数を指さない。value は同じ関数を呼んで作る。
    pub def codeFact(name: String, label: String, value: String): Fact = FactData.Code(name, label, value)

    /// 計算や、動きを進めて測って出た値。直す所が 1 つに決まらない物。
    pub def computedFact(label: String, value: String): Fact = FactData.Computed(label, value)

    /// glb（path）の node。ページに、その node だけを描いた見本の絵が出る。
    pub def modelNodeFact(path: String, node: String): Fact = FactData.ModelNode(path, node)

    /// 絵のファイル。
    pub def imageFact(path: String): Fact = FactData.Image(path)

    /// Flix と Doc 以外の直す所（素材を作るスクリプトなど）。text はその行を見つけるための、ファイルの中の字。
    pub def fileTextFact(label: String, path: String, text: String): Fact = FactData.FileText(label, path, text)

    enum LinkData(String)

    /// ほかの項目か画面へのつながり。片方に書けば、相手のページにも逆向きで出る。
    pub type alias Link = LinkData

    pub def link(k: k): Link with Entry[k] = LinkData.LinkData(idOf(k))

    /// 画面へのつながり。shot は Screen の shot。
    pub def screenLink(shot: String): Link = LinkData.LinkData(screenId(shot))

    /// 項目の説明・値・つながり。
    pub type alias Detail = { text = String, facts = List[Fact], links = List[Link] }

    /// 説明だけの Detail。値とつながりは withFacts・withLinks で足す。
    pub def detail(text: String): Detail = { text = text, facts = Nil, links = Nil }

    /// 値を、今ある値の後ろに足す。
    pub def withFacts(facts: List[Fact], d: Detail): Detail = { facts = d#facts ::: facts | d }

    /// つながりを、今あるつながりの後ろに足す。
    pub def withLinks(links: List[Link], d: Detail): Detail = { links = d#links ::: links | d }

    enum SectionData({ json = Json, nodes = List[(String, String)] })

    /// 一覧の 1 つのセクション（ページのタブ 1 つ）。
    pub type alias Section = SectionData

    /// Entry を持つ enum の全部の項目を、all の順に並べたセクション。項目の ID は「セクションの題/case」。
    pub def section(detail: k -> Detail): Section with Entry[k] =
        let rows = Entry.all() |> List.map(k -> (k, detail(k)));
        let title = match rows {
            case (k, _) :: _ => Entry.section(k)
            case Nil         => ""
        };
        let items = rows |> List.map(match (k, d) -> itemJson(idOf(k), Entry.label(k), d)) |> List.toVector;
        SectionData.SectionData({
            json = Json.JObject(Map#{ "title" => Json.JString(title), "items" => Json.JArray(items) }),
            nodes = rows |> List.flatMap(match (_, d) -> nodesOf(d))
        })

    /// どのゲームでも最初に聞かれる事。当てはまらない欄にも「勝ち負けは無い」のように書く。
    // WhyNot: 自由な項目の列にしない — 書いていない事に、書いた人も読む人も気付けない。
    pub type alias Overview = {
        pitch = String,          // どんなゲームかの 1 文
        camera = Detail,         // 視点（見下ろし・横から・主人公の目）
        pacing = Detail,         // 時間の進み方（リアルタイム・ターン・手番の決まり方）
        controls = Detail,       // 遊ぶ人がする事
        winCondition = Detail,
        loseCondition = Detail
    }

    /// 画面 1 つ。shot は App.withShots で繋いだ場面の名前（bin/fge render が描く絵の名前）。
    pub type alias Screen = { name = String, howToOpen = String, shot = String }

    pub type alias Book = { title = String, overview = Overview, sections = List[Section], screens = List[Screen] }

    /// 画面に出ている名前つきの描画物の範囲（design の座標）。id は項目の ID。
    pub type alias PartBounds = { id = String, rects = List[Rect2.Rect2] }

    /// 場面 1 つを測った物。
    pub type alias Measured = {
        shot = String,
        parts = List[PartBounds],
        unnamed = List[(String, Int32)], // NamedItems.unnamed で包んだ描画物の、何かと数
        outside = Int32,                 // view が描くのに、名前つきの列に入っていない描画物の数
        misplaced = List[String]         // 測った場所に描かれていない部品の ID
    }

    /// 項目の ID（「セクションの題/case」）。
    pub def idOf(k: k): String with Entry[k] = "${Entry.section(k)}/${k}"

    /// 一覧に出てくる (glb の道, node の名前)。重なりは 1 つにする。
    pub def modelNodesOf(book: Book): List[(String, String)] =
        (overviewRows(book#overview) |> List.flatMap(match (_, _, d) -> nodesOf(d)))
            ::: (book#sections |> List.flatMap(s -> { let SectionData.SectionData(r) = s; r#nodes }))
            |> List.distinct

    /// 一覧の JSON。shots は App に繋いである場面の名前。画面の shot がその中に無ければ、近い名前を添えた行を返す。
    pub def toJson(book: Book, shots: List[String], measured: List[Measured]): Result[List[String], Json] =
        let known = List.toSet(shots);
        let unknown = book#screens |> List.filter(s -> not Set.memberOf(s#shot, known));
        if (not List.isEmpty(unknown))
            Err(unknown |> List.map(s -> "[catalog] 画面「${s#name}」の場面 ${s#shot} が App.withShots に無い${Suggest.hint(s#shot, shots)}"))
        else Ok(Json.JObject(Map#{
            "version"    => JsonCodec.encodeInt(3),
            "title"      => Json.JString(book#title),
            "pitch"      => Json.JString(book#overview#pitch),
            "overview"   => Json.JArray(overviewRows(book#overview) |> List.map(match (key, name, d) ->
                                itemJson("全体/${key}", { name = name, group = "ゲーム全体" }, d)) |> List.toVector),
            "sections"   => Json.JArray(book#sections |> List.map(s -> { let SectionData.SectionData(r) = s; r#json }) |> List.toVector),
            "screens"    => Json.JArray(book#screens |> List.map(screenJson(measured)) |> List.toVector),
            "shots"      => texts(shots),
            "modelNodes" => Json.JArray(modelNodesOf(book) |> List.map(match (path, node) -> texts(path :: node :: Nil)) |> List.toVector)
        }))

    def overviewRows(o: Overview): List[(String, String, Detail)] =
        ("camera", "視点", o#camera) :: ("pacing", "時間の進み方", o#pacing) :: ("controls", "操作", o#controls)
            :: ("winCondition", "勝ち", o#winCondition) :: ("loseCondition", "負け", o#loseCondition) :: Nil

    def screenId(shot: String): String = "画面/${shot}"

    def texts(xs: List[String]): Json = Json.JArray(xs |> List.map(x -> Json.JString(x)) |> List.toVector)

    def nodesOf(d: Detail): List[(String, String)] = d#facts |> List.filterMap(f -> match f {
        case FactData.ModelNode(path, node) => Some((path, node))
        case _                              => None
    })

    def screenJson(measured: List[Measured], s: Screen): Json =
        let seen = List.find(m -> m#shot == s#shot, measured);
        let parts = seen |> Option.map(m -> m#parts) |> Option.getWithDefault(Nil);
        Json.JObject(Map#{
            "id"        => Json.JString(screenId(s#shot)),
            "name"      => Json.JString(s#name),
            "howToOpen" => Json.JString(s#howToOpen),
            "shot"      => Json.JString(s#shot),
            "unnamed"   => Json.JArray(seen |> Option.map(m -> m#unnamed) |> Option.getWithDefault(Nil) |> List.map(match (what, count) ->
                               Json.JObject(Map#{ "what" => Json.JString(what), "count" => JsonCodec.encodeInt(count) })) |> List.toVector),
            "misplaced" => texts(seen |> Option.map(m -> m#misplaced) |> Option.getWithDefault(Nil)),
            "outside"   => JsonCodec.encodeInt(seen |> Option.map(m -> m#outside) |> Option.getWithDefault(0)),
            "parts"     => Json.JArray(parts |> List.map(p -> Json.JObject(Map#{
                "id"    => Json.JString(p#id),
                "rects" => Json.JArray(p#rects |> List.map(rectJson) |> List.toVector)
            })) |> List.toVector)
        })

    def rectJson(r: Rect2.Rect2): Json =
        Json.JArray(Vector.map(JsonCodec.encodeFloat, Vector#{r#position#x, r#position#y, r#size#x, r#size#y}))

    def itemJson(id: String, label: Label, detail: Detail): Json = Json.JObject(Map#{
        "id"    => Json.JString(id),
        "name"  => Json.JString(label#name),
        "group" => Json.JString(label#group),
        "text"  => Json.JString(detail#text),
        "facts" => Json.JArray(detail#facts |> List.map(factJson) |> List.toVector),
        "links" => texts(detail#links |> List.map(l -> { let LinkData.LinkData(target) = l; target }))
    })

    def factJson(f: Fact): Json =
        let row = fields -> Json.JObject(fields |> List.map(kv -> (fst(kv), Json.JString(snd(kv)))) |> List.toMap);
        match f {
            case FactData.Doc(path, key)              => row(("from", "doc") :: ("path", path) :: ("key", key) :: Nil)
            case FactData.Code(name, label, value)    => row(("from", "code") :: ("name", name) :: ("label", label) :: ("value", value) :: Nil)
            case FactData.Computed(label, value)      => row(("from", "computed") :: ("label", label) :: ("value", value) :: Nil)
            case FactData.ModelNode(path, node)       => row(("from", "modelNode") :: ("path", path) :: ("key", node) :: Nil)
            case FactData.Image(path)                 => row(("from", "image") :: ("path", path) :: Nil)
            case FactData.FileText(label, path, text) => row(("from", "fileText") :: ("label", label) :: ("path", path) :: ("key", text) :: Nil)
        }
}
