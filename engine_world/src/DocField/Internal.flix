// DocField.Internal — DocSpec と DocField.record が欄の宣言を読む口。ゲームは呼ばない。
// 読む・書く・schema の本文は Doc の型を Object に消した形（Row[Object]）で 1 つだけ持ち、型のある口（DocSpec.read など）は消して渡して戻すだけ。
// WhyNot: 本文を Doc の型 r の多相な関数にしない — Flix は r ごとに本文を写すので、Doc の種類の数だけブラウザ版の wasm が増える
//   （retro3d-horror-starter で 9 種・欄の型ごとの set を合わせて数百の関数）。r は record（参照の型）なので、Object に見なしても中身は同じ。
pub mod DocField.Internal {
    use Util.Json.Json
    use Util.Json.Json.{JObject, JString, JNumber, JBool, JArray}
    use DocField.Field
    import java.lang.Object

    /// 欄の宣言の中身。key = JSON の鍵・access = 欄の型ごとの get と set・meta = schema に書く物。
    pub type alias Row[r] = { key = String, access = Access[r], meta = Meta }

    /// typeJson = schema の type・range = 両端を含む範囲（数の無い欄では照らさない）・label・group = schema の見出しとタブ・widget = Studio の入力部品の名前。
    pub type alias Meta = { typeJson = Json, range = Option[(Float64, Float64)], label = Option[String], group = Option[String], widget = Option[String] }

    /// 欄の型ごとの get と set。Named = 名前の字で読み書きする欄（set は知らない名前で None）・
    /// Nested = 入れ子の欄（get・set = 中の record の出し入れ・rows = 中の欄・known = rows の鍵。中の record の型は Object に消してある）。
    // WhyNot: 欄ごとに decode・encode のラムダを組み立てて持たない — 欄の型と Doc の型の組ごとにラムダの class が増え、ブラウザ版の wasm が欄 1 つにつき数 KB 増える。
    pub enum Access[r] {
        case Number(r -> Float64, (Float64, r) -> r)
        case Whole(r -> Int32, (Int32, r) -> r)
        case Text(r -> String, (String, r) -> r)
        case TextList(r -> List[String], (List[String], r) -> r)
        case Keys(r -> List[GameEngine.Key], (List[GameEngine.Key], r) -> r)
        case Flag(r -> Bool, (Bool, r) -> r)
        case Hex(r -> Color, (Color, r) -> r)
        case Rgb(r -> Color, (Color, r) -> r)
        case Pair(r -> Vec2.Vec2, (Vec2.Vec2, r) -> r)
        case Named(r -> String, (String, r) -> Option[r], List[String])
        case Nested({ get = r -> Object, set = (Object, r) -> r, rows = List[Row[Object]], known = Set[String] })
    }

    /// 欄の宣言の中身を取り出す。
    pub def rowOf(f: DocField.DocField[r]): Row[r] =
        let Field.Field(row) = f;
        row

    /// 欄の並びの Doc の型を消す（r は record）。
    pub def eraseRows(rows: List[Row[r]]): List[Row[Object]] = unchecked_cast(rows as List[Row[Object]])

    /// Doc の値の型を消す（r は record）。
    pub def erase(r: r): Object = unchecked_cast(r as Object)

    /// erase で消した値を戻す。
    pub def restore(o: Object): r = unchecked_cast(o as r)

    /// schema の type だけ決めた Meta。
    pub def metaOf(typeJson: Json): Meta = { typeJson = typeJson, range = None, label = None, group = None, widget = None }

    /// キーの列の欄の Meta（type は GameEngine.Key の名前の enum の配列・widget "key" は「押して割り当て」）。
    pub def keysMeta(): Meta =
        let names = GameEngine.allKeys() |> List.map(k -> JString("${k}")) |> List.toVector;
        { widget = Some("key") | metaOf(JObject(Map#{ "list" => JObject(Map#{ "enum" => JArray(names) }) })) }

    /// 読んで範囲を照らす。読めない・外れたら理由を Err に返す（r は変えない）。
    pub def decodeAt(row: Row[Object], json: Json, r: Object): Result[String, Object] =
        let range = row#meta#range;
        match row#access {
            case Access.Number(_, set)        => setWith(set, r, decodeNumber(json, range))
            case Access.Whole(_, set)         => setWith(set, r, decodeWhole(json, range))
            case Access.Text(_, set)          => setWith(set, r, decodeText(json))
            case Access.TextList(_, set)      => setWith(set, r, decodeTextList(json))
            case Access.Keys(_, set)          => setWith(set, r, decodeKeys(json))
            case Access.Flag(_, set)          => setWith(set, r, decodeFlag(json))
            case Access.Hex(_, set)           => setWith(set, r, decodeHex(json))
            case Access.Rgb(_, set)           => setWith(set, r, decodeRgb(json, range))
            case Access.Pair(_, set)          => setWith(set, r, decodePair(json, range))
            case Access.Named(_, set, names)  => setByName(set, r, names, decodeText(json))
            case Access.Nested(n)             => setWith(n#set, r, recordOf(n#rows, n#known, json, n#get(r)))
        }

    /// schema（sections 方言）の欄 1 つ。入れ子の中（inRecord）の欄は kind を書かない。default は seed を書いた物。
    pub def sectionAt(row: Row[Object], order: Int32, seed: Object, inRecord: Bool): Json = match row#access {
        case Access.Nested(n) => recordSectionOf(row#meta, order, fieldsSchemaOf(n#rows, n#get(seed)))
        case _                => fieldSectionOf(row#meta, order, encodeAt(row, seed), inRecord)
    }

    def encodeAt(row: Row[Object], r: Object): Json = match row#access {
        case Access.Number(get, _)   => numberJson(get(r))
        case Access.Whole(get, _)    => JNumber(JsonCodec.intToBd(get(r)))
        case Access.Text(get, _)     => JString(get(r))
        case Access.TextList(get, _) => JArray(get(r) |> List.map(JString) |> List.toVector)
        case Access.Keys(get, _)     => JArray(get(r) |> List.map(k -> JString("${k}")) |> List.toVector)
        case Access.Flag(get, _)     => JBool(get(r))
        case Access.Hex(get, _)      => JString(Color.toHex(get(r)))
        case Access.Rgb(get, _)      => rgbJson(get(r))
        case Access.Pair(get, _)     => JsonCodec.encodeVec2(get(r))
        case Access.Named(get, _, _) => JString(get(r))
        case Access.Nested(n)        => encodeRows(n#rows, n#get(r))
    }

    pub def encodeRows(rows: List[Row[Object]], s: Object): Json =
        JObject(rows |> List.map(row -> (row#key, encodeAt(row, s))) |> List.toMap)

    def fieldsSchemaOf(rows: List[Row[Object]], s: Object): Json =
        JObject(rows |> List.zipWithIndex |> List.map(match (i, row) -> (row#key, sectionAt(row, i + 1, s, true))) |> List.toMap)

    /// 中の欄が 1 つでも読めない・範囲の外・知らない鍵なら Err（中の欄ごとには倒さない）。
    def recordOf(rows: List[Row[Object]], known: Set[String], json: Json, seed: Object): Result[String, Object] =
        objectOf(known, json) |> Result.flatMap(m -> rows |> List.foldLeft((acc, row) -> Result.flatMap(innerOf(m, row), acc), Ok(seed)))

    def objectOf(known: Set[String], json: Json): Result[String, Map[String, Json]] = match json {
        case JObject(m) =>
            let unknown = Map.keysOf(m) |> Set.toList |> List.filter(k -> not Set.memberOf(k, known) and not String.startsWith(prefix = "//", k));
            if (List.isEmpty(unknown)) Ok(m) else Err("知らない鍵 ${String.intercalate(", ", unknown)}")
        case _          => Err("{ ... } の object でない")
    }

    def innerOf(m: Map[String, Json], row: Row[Object]): Object -> Result[String, Object] = s -> match Map.get(row#key, m) {
        case None       => Ok(s)
        case Some(json) => decodeAt(row, json, s) |> Result.mapErr(why -> "${row#key}: ${why}")
    }

    def setWith(set: (t, Object) -> Object, r: Object, decoded: Result[String, t]): Result[String, Object] = match decoded {
        case Ok(v)    => Ok(set(v, r))
        case Err(why) => Err(why)
    }

    def setByName(set: (String, Object) -> Option[Object], r: Object, names: List[String], decoded: Result[String, String]): Result[String, Object] =
        decoded |> Result.toOption |> Option.flatMap(n -> set(n, r)) |> Option.toOk("${String.intercalate(" / ", names)} のどれでもない")

    def decodeNumber(json: Json, range: Option[(Float64, Float64)]): Result[String, Float64] =
        JsonCodec.expectFloat(json) |> Option.toOk("数でない") |> Result.flatMap(v -> inRange(range, v :: Nil, v))

    // WhyNot: JsonCodec.expectInt を使わない — 2.5 を 2 に切り捨てて通すので、書き間違えた小数が黙って別の値になる。
    def decodeWhole(json: Json, range: Option[(Float64, Float64)]): Result[String, Int32] =
        JsonCodec.expectFloat(json) |> Option.filter(v -> Float64.floor(v) == v) |> Option.flatMap(Float64.tryToInt32)
            |> Option.toOk("整数でない") |> Result.flatMap(v -> inRange(range, Int32.toFloat64(v) :: Nil, v))

    def decodeText(json: Json): Result[String, String] = JsonCodec.expectString(json) |> Option.toOk("字でない")

    def decodeTextList(json: Json): Result[String, List[String]] =
        JsonCodec.decodeList(JsonCodec.expectString, json) |> Option.toOk("字の配列でない")

    // WhyNot: 知らない名前 1 個で列ごと既定へ落とさない — 書き間違い 1 個で操作全体を殺さない。空になる形（全部知らない・空の配列）だけ Err にして seed へ落とす。
    def decodeKeys(json: Json): Result[String, List[GameEngine.Key]] =
        JsonCodec.decodeList(JsonCodec.expectString, json) |> Option.toOk("字の配列でない") |> Result.flatMap(keysFrom)

    /// キー名（大文字小文字は区別しない・綴りは Key の ToString）から Key を引く。
    /// WhyNot: InputMap.keyOf を呼ばない — DocField は framework の役で、app の役の InputMap へ向けると層が逆向きになる。
    def keyNamed(name: String): Option[GameEngine.Key] =
        GameEngine.allKeys() |> List.find(key -> String.toLowerCase("${key}") == String.toLowerCase(name))

    def keysFrom(names: List[String]): Result[String, List[GameEngine.Key]] =
        let keys = List.filterMap(keyNamed, names);
        if (List.isEmpty(keys)) Err("使えるキー名が 1 つも無い") else Ok(keys)

    /// 読めた欄 json が言うべき行（今はキーの列の、落とした知らない名前）。入れ子の中の欄の分も返す。
    pub def notesAt(row: Row[Object], json: Json): List[String] = match row#access {
        case Access.Keys(_, _) => unknownKeyNotes(row#key, json)
        case Access.Nested(n)  => nestedNotes(n#rows, json)
        case _                 => Nil
    }

    def unknownKeyNotes(key: String, json: Json): List[String] =
        let unknown = JsonCodec.decodeList(JsonCodec.expectString, json) |> Option.getWithDefault(Nil)
            |> List.filter(n -> Option.isEmpty(keyNamed(n)));
        if (List.isEmpty(unknown)) Nil
        else Log.fellBackLine("doc", "${key} のキー名 ${String.intercalate(", ", unknown)}", "無し", "GameEngine.Key に無い名前") :: Nil

    def nestedNotes(rows: List[Row[Object]], json: Json): List[String] = match JsonCodec.expectObject(json) {
        case Some(m) => rows |> List.flatMap(row -> Map.get(row#key, m) |> Option.map(j -> notesAt(row, j)) |> Option.getWithDefault(Nil))
        case None    => Nil
    }

    def decodeFlag(json: Json): Result[String, Bool] = JsonCodec.expectBool(json) |> Option.toOk("true か false でない")

    def decodeHex(json: Json): Result[String, Color] =
        JsonCodec.expectString(json) |> Option.flatMap(Color.hex) |> Option.toOk("\"#rrggbb\" でない")

    def decodeRgb(json: Json, range: Option[(Float64, Float64)]): Result[String, Color] =
        rgbOf(json) |> Result.flatMap(c -> inRange(range, c#r :: c#g :: c#b :: Nil, c))

    def decodePair(json: Json, range: Option[(Float64, Float64)]): Result[String, Vec2.Vec2] =
        vec2Of(json) |> Result.flatMap(v -> inRange(range, v#x :: v#y :: Nil, v))

    def inRange(range: Option[(Float64, Float64)], values: List[Float64], v: t): Result[String, t] = match range {
        case None           => Ok(v)
        case Some((lo, hi)) =>
            if (List.forAll(x -> x >= lo and x <= hi, values)) Ok(v)
            else Err("範囲 ${lo}〜${hi} の外（${String.intercalate(", ", List.map(Float64.toString, values))}）")
    }

    def rgbOf(json: Json): Result[String, Color] = match json {
        case JArray(items) => colorOf(Vector.toList(items) |> List.map(JsonCodec.expectFloat)) |> Option.toOk("[r, g, b] の 3 つの数でない")
        case JObject(m)    => colorOf(("r" :: "g" :: "b" :: Nil) |> List.map(k -> floatAt(k, m))) |> Option.toOk("{r, g, b} の 3 つの数でない")
        case _             => Err("[r, g, b] でない")
    }

    def colorOf(channels: List[Option[Float64]]): Option[Color] = match channels {
        case Some(r) :: Some(g) :: Some(b) :: Nil => Some(Color.rgb(r, g, b))
        case _                                    => None
    }

    def vec2Of(json: Json): Result[String, Vec2.Vec2] = match json {
        case JObject(m)    => pairOf(("x" :: "y" :: Nil) |> List.map(k -> floatAt(k, m))) |> Option.toOk("{x, y} の 2 つの数でない")
        case JArray(items) => pairOf(Vector.toList(items) |> List.map(JsonCodec.expectFloat)) |> Option.toOk("[x, y] の 2 つの数でない")
        case _             => Err("{x, y} でない")
    }

    def pairOf(xy: List[Option[Float64]]): Option[Vec2.Vec2] = match xy {
        case Some(x) :: Some(y) :: Nil => Some(Vec2.v2(x, y))
        case _                         => None
    }

    def floatAt(key: String, m: Map[String, Json]): Option[Float64] = Map.get(key, m) |> Option.flatMap(JsonCodec.expectFloat)

    def numberJson(v: Float64): Json = JNumber(JsonCodec.floatToBd(v))

    def rgbJson(c: Color): Json = JArray(Vector#{ numberJson(c#r), numberJson(c#g), numberJson(c#b) })

    def recordSectionOf(meta: Meta, order: Int32, fields: Json): Json =
        JObject(baseOf(meta, order) |> Map.insert("fields", fields) |> Map.insert("kind", JString("record")))

    def fieldSectionOf(meta: Meta, order: Int32, default: Json, inRecord: Bool): Json =
        let typed = baseOf(meta, order) |> Map.insert("type", meta#typeJson) |> Map.insert("default", default)
            |> insertSome("min", Option.map(match (lo, _) -> JNumber(JsonCodec.floatToBd(lo)), meta#range))
            |> insertSome("max", Option.map(match (_, hi) -> JNumber(JsonCodec.floatToBd(hi)), meta#range));
        JObject(if (inRecord) typed else Map.insert("kind", JString("field"), typed))

    def baseOf(meta: Meta, order: Int32): Map[String, Json] =
        Map#{ "order" => JNumber(JsonCodec.intToBd(order)) } |> insertSome("label", Option.map(JString, meta#label))
            |> insertSome("group", Option.map(JString, meta#group)) |> insertSome("widget", Option.map(JString, meta#widget))

    def insertSome(key: String, value: Option[Json], m: Map[String, Json]): Map[String, Json] = match value {
        case Some(json) => Map.insert(key, json, m)
        case None       => m
    }
}
