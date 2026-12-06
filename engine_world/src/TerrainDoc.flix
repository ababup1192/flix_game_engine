// TerrainDoc — セル文字→質感の表の宣言(*.terrain.json)を読む codec 層。
// 色は「#rrggbb リテラル」か「@キー(テーマ色参照)」の文字列で持ち、実色への解決は
// 呼び側 resolver に委ねる — テーマを差し替えると地形の色も追随する
// (PxSprite / ThemeDoc.resolver と同じ流儀)。
// fail-open — 読めない・壊れているときは defaults() へ落とし、ゲームは必ず起動する。
// decode の契約: entries の char 重複は先勝ち・surface の未知 preset 名は除去・
// edge は uniform 先勝ち(いずれも壊れ扱いにせず静かに受け入れる)。

pub mod TerrainDoc {
    use Util.Json.Json

    /// 縁の色の決め方(Material.EdgeKind の色を文字列参照にした Doc 形)。
    /// Uniform = 全周同じ色。ByNormal = 外向き法線で選ぶ(上=top、横=side、下=shade)。
    pub enum EdgeRef {
        case Uniform(String)
        case ByNormal({ top = String, side = String, shade = String })
    }

    /// 表の1行の宣言。char = rows の文字、name = パレットに出る名前(Studio の1ボタン)、
    /// fill = 塗り("#rrggbb" | "@wall")、edge / edgeWidth = 輪郭フチ、
    /// style = 角の形("round"|"square"|"diamond"|"mix")、jitter = 対角辺の岩肌の揺らぎ、
    /// surface = 表面の粒(preset 名+1色。preset は "grain"|"sparkle"|"scales"|"bubble"|"glow")、
    /// mottle = セル別の明度ゆらぎの最大量(0 = なし)、
    /// height = 持ち上げ(None = 平ら)。
    pub type alias EntryDoc = {
        char = Char, name = String,
        fill = String,
        edge = EdgeRef,
        edgeWidth = Float64,
        style = String,
        jitter = Float64,
        surface = List[{ preset = String, color = String }],
        mottle = Float64,
        height = Option[{ lift = Float64, front = String, shade = String, clipToFloor = Bool }]
    }

    /// 表全体。styleMix = 角の形(丸/四角)の混ぜ具合、entries = セル文字→質感の表
    /// (char は一意が契約 — 重複は fromJson が先勝ちでまとめる)。
    pub type alias Doc = { version = Int32, styleMix = DualGrid.StyleMix,
                           entries = List[EntryDoc] }

    /// コード側の既定値。石垣('#')と畑(',')の2行 — Doc が読めなくても地形は描ける。
    /// 初期値は dungeon の実績値(styleMix 0.4/0.4・jitter 0)から出発。色は @キーで持ち、
    /// 実色は呼び側テーマの resolver が決める。
    pub def defaults(): Doc =
        { version = 1,
          styleMix = { round = 0.4, square = 0.4 },
          entries =
              { char = '#', name = "石垣",
                fill = "@wall",
                edge = EdgeRef.ByNormal({ top = "@wallTop", side = "@wallSide",
                                          shade = "@wallShade" }),
                edgeWidth = 2.5, style = "mix", jitter = 0.0,
                surface = Nil, mottle = 0.0,
                height = Some({ lift = 6.0, front = "@wallFront", shade = "@wallShade",
                                clipToFloor = true }) }
           :: { char = ',', name = "畑",
                fill = "@field",
                edge = EdgeRef.Uniform("@fieldShade"),
                edgeWidth = 1.5, style = "round", jitter = 0.0,
                surface = Nil, mottle = 0.0, height = None }
           :: Nil }

    /// テキストから Doc へ(fail-open)。entries の char 重複は先勝ちでまとめ(Studio 契約)、
    /// surface の未知 preset 名は decode 時に捨てる。
    pub def fromJson(text: String): Option[Doc] =
        DocJson.parse(String.trim(text))
            |> Option.flatMap(JsonCodec.expectObject)
            |> Option.map(fromRoot)

    /// Studio パレット供給口: entries の {char, name} だけを並べる(1エントリ=1ボタン)。
    pub def palette(doc: Doc): List[{ char = Char, name = String }] =
        doc#entries |> List.map(e -> { char = e#char, name = e#name })

    // ════════════════════════════════════════════════════════
    // decode(JSON → Doc。欠け・壊れはフィールド単位で既定へ)
    // ════════════════════════════════════════════════════════

    /// トップレベルの読み。欠けたフィールドは defaults の値のまま。
    def fromRoot(root: Map[String, Json]): Doc =
        let d = defaults();
        { version = JsonCodec.intOr("version", d#version, root),
          styleMix = styleMixOr(d#styleMix, root),
          entries = Map.get("entries", root)
              |> Option.flatMap(JsonCodec.decodeList(json -> Some(entryOf(json))))
              |> Option.map(entries -> entries |> List.filterMap(x -> x) |> dedupeByChar)
              |> Option.getWithDefault(d#entries) }

    /// styleMix(record)の読み。欠け・オブジェクトでないときは既定へ。
    def styleMixOr(fallback: DualGrid.StyleMix, root: Map[String, Json]): DualGrid.StyleMix =
        Map.get("styleMix", root)
            |> Option.flatMap(JsonCodec.expectObject)
            |> Option.map(obj -> { round = JsonCodec.floatOr("round", fallback#round, obj),
                                   square = JsonCodec.floatOr("square", fallback#square, obj) })
            |> Option.getWithDefault(fallback)

    /// 1エントリの読み。オブジェクトでない・char が読めない(空文字)ものだけ None =
    /// そのエントリを静かに捨てる(fail-open — 1行の壊れが表全体を壊さない)。
    /// 塗りの書き忘れはマゼンタ = 描き忘れが目に見える(resolver の未知キー既定と同じ流儀)。
    def entryOf(json: Json): Option[EntryDoc] =
        JsonCodec.expectObject(json) |> Option.flatMap(obj -> {
            let fill = JsonCodec.stringOr("fill", "#ff00ff", obj);
            JsonCodec.stringOr("char", "", obj) |> String.toList |> List.head
                |> Option.map(ch ->
                    { char = ch,
                      name = JsonCodec.stringOr("name", "", obj),
                      fill = fill,
                      edge = edgeOf(fill, obj),
                      edgeWidth = JsonCodec.floatOr("edgeWidth", 1.5, obj),
                      style = JsonCodec.stringOr("style", "mix", obj),
                      jitter = JsonCodec.floatOr("jitter", 0.0, obj),
                      surface = surfaceOf(obj),
                      mottle = JsonCodec.floatOr("mottle", 0.0, obj),
                      height = heightDocOf(fill, obj) })
        })

    /// 縁の読み。優先順(この順で判定): (1) "uniform" キーがあれば Uniform — top 等が
    /// 混在していても uniform 先勝ちで ByNormal 側は読まない。(2) "uniform" が無く
    /// top / side / shade のいずれかがあれば ByNormal(欠けたキーは既定色=塗り色で埋める)。
    /// (3) どちらとも読めない(edge 欠落・オブジェクトでない等)は既定の縁 =
    /// 塗りと同色の Uniform(実質フチ無しに近い)へ落とす — fail-open。
    def edgeOf(fill: String, obj: Map[String, Json]): EdgeRef =
        match Map.get("edge", obj) |> Option.flatMap(JsonCodec.expectObject) {
            case None => EdgeRef.Uniform(fill)
            case Some(edgeObj) =>
                match Map.get("uniform", edgeObj) |> Option.flatMap(JsonCodec.expectString) {
                    case Some(u) => EdgeRef.Uniform(u)
                    case None =>
                        if (Map.memberOf("top", edgeObj) or Map.memberOf("side", edgeObj)
                                or Map.memberOf("shade", edgeObj))
                            EdgeRef.ByNormal({ top = JsonCodec.stringOr("top", fill, edgeObj),
                                               side = JsonCodec.stringOr("side", fill, edgeObj),
                                               shade = JsonCodec.stringOr("shade", fill, edgeObj) })
                        else EdgeRef.Uniform(fill)
                }
        }

    /// 表面の粒の読み。未知の preset 名はここで捨てる(fail-open で演出なし)。
    def surfaceOf(obj: Map[String, Json]): List[{ preset = String, color = String }] =
        Map.get("surface", obj)
            |> Option.flatMap(JsonCodec.decodeList(fxOf))
            |> Option.getWithDefault(Nil)
            |> List.filter(fx -> isKnownPreset(fx#preset))

    /// 粒1件の読み(preset 名+1色)。
    def fxOf(json: Json): Option[{ preset = String, color = String }] =
        JsonCodec.expectObject(json) |> Option.map(fxObj ->
            { preset = JsonCodec.stringOr("preset", "", fxObj),
              color = JsonCodec.stringOr("color", "#ff00ff", fxObj) })

    /// 描き側が受け取れる preset 名だけを通す。名前を増やすときは描き側も足す —
    /// 片方だけ増やすと、その preset は絵が出ないまま捨てられる。
    def isKnownPreset(name: String): Bool =
        name == "grain" or name == "sparkle" or name == "scales"
            or name == "bubble" or name == "glow"

    /// 持ち上げの読み。height が無い・オブジェクトでないときは None = 平ら。
    def heightDocOf(fill: String, obj: Map[String, Json]):
            Option[{ lift = Float64, front = String, shade = String, clipToFloor = Bool }] =
        Map.get("height", obj)
            |> Option.flatMap(JsonCodec.expectObject)
            |> Option.map(h -> { lift = JsonCodec.floatOr("lift", 6.0, h),
                                 front = JsonCodec.stringOr("front", fill, h),
                                 shade = JsonCodec.stringOr("shade", fill, h),
                                 clipToFloor = JsonCodec.boolOr("clipToFloor", true, h) })

    /// char の二重宣言を先勝ちでまとめる(壊れ扱いにしない = fail-open。Studio 契約: 先の宣言が有効)。
    def dedupeByChar(entries: List[EntryDoc]): List[EntryDoc] =
        entries |> List.foldLeft((acc, e) ->
            if (List.exists(seen -> seen#char == e#char, acc)) acc else e :: acc, Nil)
            |> List.reverse
}
