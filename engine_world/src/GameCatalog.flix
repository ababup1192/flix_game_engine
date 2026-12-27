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
        case FileText(String, String, String)
    }

    /// 項目に載せる値か、直す所 1 つ（docFact・codeFact・computedFact・fileTextFact で作る）。
    pub type alias Fact = FactData

    /// Doc（JSON）の欄。場所だけを書き、見出しと値は bin/fge catalog が schema と Doc から読む。key の入れ子は a.b。
    pub def docFact(path: String, key: String): Fact = FactData.Doc(path, key)

    /// Flix に書いた値。name はその数が書いてある関数（"Court.dashTicks"）で、直す時に開く所。
    /// 受け取った値を返すだけの関数や、既定値を引き継ぐだけの関数を指さない。value は同じ関数を呼んで作る。
    pub def codeFact(name: String, label: String, value: String): Fact = FactData.Code(name, label, value)

    /// 計算や、動きを進めて測って出た値。直す所が 1 つに決まらない物。
    pub def computedFact(label: String, value: String): Fact = FactData.Computed(label, value)

    /// Flix と Doc 以外の直す所（素材を作るスクリプトなど）。text はその行を見つけるための、ファイルの中の字。
    pub def fileTextFact(label: String, path: String, text: String): Fact = FactData.FileText(label, path, text)

    pub enum PictureData {
        case Drawing(Vec2.Vec2, App.ViewCtx -> List[Render.PlacedItem])
        case Model(ModelParts)
        case GlbNode(String, String)
        case ImageFile(String)
        case Shot(String, Option[Rect2.Rect2])
        case Clip(String, Option[Rect2.Rect2])
        case OnScreen
    }

    /// 項目に付ける絵 1 枚か、動く説明 1 本。下の関数で作る。
    // WhyNot: 「絵なし」を作れるようにしない — 後で付けるつもりの項目が、絵なしのまま残る。
    pub type alias Picture = PictureData

    /// コードで作る立体。textures は材質が名前で引く絵、yaw は見る向き（ラジアン。0 で +z の向きに見る）、
    /// shaderParams は材質が場面から受け取る値（Scene3d.withShaderParams と同じ。カメラの場所から作る）。
    pub type alias ModelParts = { parts = List[(Mesh3d.Mesh3d, Option[Scene3d.Material3d])], textures = List[Texture3d.Texture3d], yaw = Float64,
                                  shaderParams = Vec3.Vec3 -> Map[String, Float64] }

    /// 形の無い ModelParts。`{ parts = …, textures = … | GameCatalog.modelParts() }` のように書く。
    pub def modelParts(): ModelParts = { parts = Nil, textures = Nil, yaw = 0.6, shaderParams = _ -> Map.empty() }

    /// コードで描く 2D の絵（アイコン・図）。左上が (0, 0) で、size の外は写らない。
    /// size は画面の設計の大きさまで。ゲームの字と絵が使え、後がけは掛からない。
    pub def drawing(size: Vec2.Vec2, draw: App.ViewCtx -> List[Render.PlacedItem]): Picture = PictureData.Drawing(size, draw)

    /// コードで作った立体。全体が入る距離から斜めに見る。
    pub def model(m: ModelParts): Picture = PictureData.Model(m)

    /// glb（path）の node。その node と子孫だけを、全体が入る距離から斜めに見る。
    pub def glbNode(path: String, node: String): Picture = PictureData.GlbNode(path, node)

    /// 絵のファイル。
    pub def imageFile(path: String): Picture = PictureData.ImageFile(path)

    /// App.withShots で繋いだ場面の絵。
    pub def shot(name: String): Picture = PictureData.Shot(name, None)

    /// 場面の絵の、area（design の座標）だけ。
    pub def shotPart(name: String, area: Rect2.Rect2): Picture = PictureData.Shot(name, Some(area))

    /// 動く説明。name は Book の clips に書いた名前。
    pub def clip(name: String): Picture = PictureData.Clip(name, None)

    /// 動く説明の、area（design の座標）だけ。
    pub def clipPart(name: String, area: Rect2.Rect2): Picture = PictureData.Clip(name, Some(area))

    /// 画面の部品（NamedItems.named で描く物）。その部品が出ている最初の画面の絵から、まわりを少し付けて切り出す。
    pub def onScreen(): Picture = PictureData.OnScreen

    pub enum ClipData[w] {
        case Steps({ name = String, seconds = Float64, first = Unit -> w, next = (Int32, w) -> w })
        case FlowFile(String, String)
    }

    /// 動く説明 1 本の中身。stepClip か flowClip で作る。長さは maxClipSeconds まで。
    pub type alias Clip[w] = ClipData[w]

    /// 1 秒のコマの数。60 を割り切るので、動きが等間隔に写る。
    pub def clipFps(): Int32 = 20

    /// ページが重くならず、1 つの事だけを見せる長さ。
    pub def maxClipSeconds(): Float64 = 4.0

    /// first から、1/60 秒ごとに next(何回目か, 前の World) で進める。回数は 0 から数える。
    pub def stepClip(c: { name = String, seconds = Float64, first = Unit -> w, next = (Int32, w) -> w }): Clip[w] = ClipData.Steps(c)

    /// flow の台本（path）を、flow run と同じ動かし方で流す。mark in_<名前>・out_<名前> があれば、その間だけ。
    pub def flowClip(name: String, path: String): Clip[w] = ClipData.FlowFile(name, path)

    pub def clipName(c: Clip[w]): String = match c {
        case ClipData.Steps(r)          => r#name
        case ClipData.FlowFile(name, _) => name
    }

    enum LinkData(String)

    /// ほかの項目か画面へのつながり。片方に書けば、相手のページにも逆向きで出る。
    pub type alias Link = LinkData

    pub def link(k: k): Link with Entry[k] = LinkData.LinkData(idOf(k))

    /// 画面へのつながり。shot は Screen の shot。
    pub def screenLink(shot: String): Link = LinkData.LinkData(screenId(shot))

    /// 項目の絵・説明・値・つながり。picture は一覧と見出しに出る絵、more は見出しを付けて足す絵。
    pub type alias Detail = { picture = Picture, more = List[(String, Picture)], text = String, facts = List[Fact], links = List[Link] }

    /// 絵と説明の Detail。ほかは withPictures・withFacts・withLinks で足す。
    pub def detail(picture: Picture, text: String): Detail = { picture = picture, more = Nil, text = text, facts = Nil, links = Nil }

    /// (見出し, 絵) を、今ある絵の後ろに足す。
    pub def withPictures(more: List[(String, Picture)], d: Detail): Detail = { more = d#more ::: more | d }

    /// 値を、今ある値の後ろに足す。
    pub def withFacts(facts: List[Fact], d: Detail): Detail = { facts = d#facts ::: facts | d }

    /// つながりを、今あるつながりの後ろに足す。
    pub def withLinks(links: List[Link], d: Detail): Detail = { links = d#links ::: links | d }

    enum SectionData({ title = String, rows = List[Row] })

    type alias Row = { id = String, label = Label, detail = Detail }

    /// 一覧の 1 つのセクション（ページのタブ 1 つ）。
    pub type alias Section = SectionData

    /// Entry を持つ enum の全部の項目を、all の順に並べたセクション。項目の ID は「セクションの題/case」。
    pub def section(detail: k -> Detail): Section with Entry[k] =
        let all = Entry.all();
        let title = match all {
            case k :: _ => Entry.section(k)
            case Nil    => ""
        };
        SectionData.SectionData({ title = title, rows = all |> List.map(k -> { id = idOf(k), label = Entry.label(k), detail = detail(k) }) })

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

    /// clips は動く説明の中身。項目からは clip(名前) で指す。
    pub type alias Book[w] = { title = String, overview = Overview, sections = List[Section], screens = List[Screen], clips = List[Clip[w]] }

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

    /// 一覧に載せた全部の項目の ID。
    pub def idsOf(book: Book[w]): List[String] =
        book#sections |> List.flatMap(s -> { let SectionData.SectionData(d) = s; d#rows |> List.map(r -> r#id) })

    /// 項目の ID（「セクションの題/case」）。
    pub def idOf(k: k): String with Entry[k] = "${Entry.section(k)}/${k}"

    /// 書き出す絵 1 枚。file は置き場の下の名前（動く説明はコマを入れるフォルダ）。
    pub type alias PictureFile = { file = String, picture = Picture }

    /// 書き出す絵の全部。ファイルと画面の部品は、元の絵があるので入らない。
    pub def pictureFilesOf(book: Book[w]): List[PictureFile] =
        rowsOfBook(book) |> List.flatMap(numbered) |> List.filter(p -> fileOf(p) != "") |> List.map(p -> { file = fileOf(p), picture = p#picture })

    /// 項目の絵 1 枚と、ファイルの名前（拡張子なし）。
    type alias Numbered = { name = String, caption = String, picture = Picture }

    def numbered(r: Row): List[Numbered] = List.zipWithIndex(("", r#detail#picture) :: r#detail#more)
        |> List.map(match (i, (caption, p)) -> { name = "${fileName(r#id)}-${i}", caption = caption, picture = p })

    def rowsOfBook(book: Book[w]): List[Row] = overviewRows(book#overview) ::: (book#sections |> List.flatMap(rowsOf))

    /// 項目の ID を、どの OS でもファイルの名前にできる字にした物（bin/fge catalog の fileName と同じ）。
    // WhyNot: 並びの番号を名前にしない — 項目を足すと番号がずれて、一部だけ描き直せない。
    def fileName(id: String): String = id |> String.map(c -> if (List.memberOf(c, List#{'/', '\\', ':', '*', '?', '"', '<', '>', '|'})) '_' else c)

    def fileOf(p: Numbered): String = match p#picture {
        case PictureData.ImageFile(_) => ""
        case PictureData.OnScreen     => ""
        case PictureData.Clip(_, _)   => p#name
        case _                        => "${p#name}.png"
    }

    def rowsOf(s: Section): List[Row] =
        let SectionData.SectionData(r) = s;
        r#rows

    /// 項目の絵が指す場面と動く説明の、無い名前。
    def unknownPictures(book: Book[w], shots: List[String]): List[String] =
        let clips = book#clips |> List.map(clipName);
        let repeated = clips |> List.filter(name -> List.count(c -> c == name, clips) > 1) |> List.distinct
            |> List.map(name -> "[catalog] 動く説明 ${name} が clips に 2 つ以上ある（名前を変える）");
        repeated ::: (        rowsOfBook(book) |> List.flatMap(r -> List.map(p -> (r#id, p), numbered(r))) |> List.filterMap(match (id, p) -> match p#picture {
            case PictureData.Shot(name, _) if not List.memberOf(name, shots) => Some("[catalog] ${id} の絵の場面 ${name} が App.withShots に無い${Suggest.hint(name, shots)}")
            case PictureData.Clip(name, _) if not List.memberOf(name, clips) => Some("[catalog] ${id} の動く説明 ${name} が clips に無い${Suggest.hint(name, clips)}")
            case _                                                           => None
        }))

    /// 一覧の JSON。shots は App に繋いである場面の名前。画面や絵が指す場面がその中に無ければ、近い名前を添えた行を返す。
    pub def toJson(book: Book[w], shots: List[String], measured: List[Measured]): Result[List[String], Json] =
        let known = List.toSet(shots);
        let unknown = (book#screens |> List.filter(s -> not Set.memberOf(s#shot, known))
            |> List.map(s -> "[catalog] 画面「${s#name}」の場面 ${s#shot} が App.withShots に無い${Suggest.hint(s#shot, shots)}")) ::: unknownPictures(book, shots);
        if (not List.isEmpty(unknown)) Err(unknown)
        else Ok(Json.JObject(Map#{
            "version"    => JsonCodec.encodeInt(4),
            "title"      => Json.JString(book#title),
            "pitch"      => Json.JString(book#overview#pitch),
            "overview"   => Json.JArray(overviewRows(book#overview) |> List.map(itemJson(flowPathOf(book))) |> List.toVector),
            "sections"   => Json.JArray(book#sections |> List.map(s -> {
                                let SectionData.SectionData(r) = s;
                                Json.JObject(Map#{ "title" => Json.JString(r#title), "items" => Json.JArray(r#rows |> List.map(itemJson(flowPathOf(book))) |> List.toVector) })
                            }) |> List.toVector),
            "screens"    => Json.JArray(book#screens |> List.map(screenJson(measured)) |> List.toVector),
            "shots"      => texts(shots)
        }))

    def overviewRows(o: Overview): List[Row] =
        let row = (key, name, d) -> { id = "全体/${key}", label = { name = name, group = "ゲーム全体" }, detail = d };
        List#{row("camera", "視点", o#camera), row("pacing", "時間の進み方", o#pacing), row("controls", "操作", o#controls),
            row("winCondition", "勝ち", o#winCondition), row("loseCondition", "負け", o#loseCondition)}

    def screenId(shot: String): String = "画面/${shot}"

    def texts(xs: List[String]): Json = Json.JArray(xs |> List.map(x -> Json.JString(x)) |> List.toVector)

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

    /// 動く説明 name の元の flow の道。flow から作らない物は空。
    def flowPathOf(book: Book[w], name: String): String = book#clips |> List.find(c -> clipName(c) == name) |> Option.map(c -> match c {
        case ClipData.FlowFile(_, path) => path
        case ClipData.Steps(_)          => ""
    }) |> Option.getWithDefault("")

    /// flowPath は、動く説明の名前からその flow の道を引く。
    def itemJson(flowPath: String -> String, r: Row): Json = Json.JObject(Map#{
        "id"       => Json.JString(r#id),
        "name"     => Json.JString(r#label#name),
        "group"    => Json.JString(r#label#group),
        "text"     => Json.JString(r#detail#text),
        "pictures" => Json.JArray(numbered(r) |> List.map(pictureJson(flowPath)) |> List.toVector),
        "facts"    => Json.JArray(r#detail#facts |> List.map(factJson) |> List.toVector),
        "links"    => texts(r#detail#links |> List.map(l -> { let LinkData.LinkData(target) = l; target }))
    })

    def row(fields: List[(String, String)]): Json = Json.JObject(fields |> List.map(kv -> (fst(kv), Json.JString(snd(kv)))) |> List.toMap)

    def pictureJson(flowPath: String -> String, p: Numbered): Json =
        let own = match p#picture {
            case PictureData.Drawing(_, _)       => ("from", "drawing") :: Nil
            case PictureData.Model(_)            => ("from", "model") :: Nil
            case PictureData.GlbNode(path, node) => ("from", "glbNode") :: ("path", path) :: ("key", node) :: Nil
            case PictureData.ImageFile(path)     => ("from", "imageFile") :: ("path", path) :: Nil
            case PictureData.Shot(name, area)    => ("from", "shot") :: ("key", name) :: ("area", areaText(area)) :: Nil
            case PictureData.Clip(name, area)    => ("from", "clip") :: ("path", flowPath(name)) :: ("key", name) :: ("area", areaText(area)) :: Nil
            case PictureData.OnScreen            => ("from", "onScreen") :: Nil
        };
        row(("caption", p#caption) :: ("file", fileOf(p)) :: own)

    /// 画面の全部か一部か。敵や道具の絵が画面全体のままの項目を、check が見分ける。
    def areaText(area: Option[Rect2.Rect2]): String = match area {
        case Some(_) => "part"
        case None    => "whole"
    }

    def factJson(f: Fact): Json =
        match f {
            case FactData.Doc(path, key)              => row(("from", "doc") :: ("path", path) :: ("key", key) :: Nil)
            case FactData.Code(name, label, value)    => row(("from", "code") :: ("name", name) :: ("label", label) :: ("value", value) :: Nil)
            case FactData.Computed(label, value)      => row(("from", "computed") :: ("label", label) :: ("value", value) :: Nil)
            case FactData.FileText(label, path, text) => row(("from", "fileText") :: ("label", label) :: ("path", path) :: ("key", text) :: Nil)
        }
}
