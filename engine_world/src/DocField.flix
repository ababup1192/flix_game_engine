// DocField — Doc の欄 1 つの宣言（JSON の鍵・JSON の形・範囲・見出し）。DocSpec.make に並べると、
// 読む・schema・schema の既定値がこの宣言からだけ作られる。
//
//   DocField.float("topDeg", r -> r#topDeg, (v, r) -> { topDeg = v | r })
//       |> DocField.range(0.0, 60.0) |> DocField.label("画面の上の端で見下ろす角度（度）") |> DocField.group("カメラ")
//
// JSON の形は欄の型ごとに 1 つ: float・int・bool はそのまま・hex は "#rrggbb"・rgb は [r, g, b]（{r, g, b} も読む）・
// vec2 は {"x", "y"}（[x, y] も読む）・text は字・choice は名前の字・record は入れ子 1 段の object。書く形はいつも前の方。
pub mod DocField {
    use Util.Json.Json
    use Util.Json.Json.{JObject, JString, JNumber, JBool, JArray}

    /// 欄 1 つ（外からは作れない。作るのは float・int などの部品）。
    enum Field[r](Row[r])

    /// Doc の欄 1 つ。r は Doc 全体の record。
    pub type alias DocField[r] = Field[r]

    type alias Row[r] = DocField.Internal.Row[r]

    // ── 部品 ──

    /// 実数（JSON の数）。
    pub def float(key: String, get: r -> Float64, set: (Float64, r) -> r): DocField[r] =
        field(key, JString("float"), json -> JsonCodec.expectFloat(json) |> Option.toOk("数でない"),
              numberJson, v -> v :: Nil, get, set)

    /// 整数（小数の付かない JSON の数）。
    pub def int(key: String, get: r -> Int32, set: (Int32, r) -> r): DocField[r] =
        field(key, JString("int"), json -> wholeOf(json) |> Option.toOk("整数でない"),
              v -> JNumber(JsonCodec.intToBd(v)), v -> Int32.toFloat64(v) :: Nil, get, set)

    /// 字（JSON の文字列）。
    pub def text(key: String, get: r -> String, set: (String, r) -> r): DocField[r] =
        field(key, JString("text"), json -> JsonCodec.expectString(json) |> Option.toOk("字でない"),
              JString, _ -> Nil, get, set)

    /// 字の並び（JSON の文字列の配列。空の配列もそのまま読む）。
    pub def textList(key: String, get: r -> List[String], set: (List[String], r) -> r): DocField[r] =
        field(key, JObject(Map#{ "list" => JString("text") }),
              json -> JsonCodec.decodeList(JsonCodec.expectString, json) |> Option.toOk("字の配列でない"),
              items -> JArray(items |> List.map(JString) |> List.toVector), _ -> Nil, get, set)

    /// true か false。
    pub def bool(key: String, get: r -> Bool, set: (Bool, r) -> r): DocField[r] =
        field(key, JString("bool"), json -> JsonCodec.expectBool(json) |> Option.toOk("true か false でない"),
              JBool, _ -> Nil, get, set)

    /// sRGB の色（"#rrggbb"）。
    pub def hex(key: String, get: r -> Color, set: (Color, r) -> r): DocField[r] =
        field(key, JString("color"),
              json -> JsonCodec.expectString(json) |> Option.flatMap(Color.hex) |> Option.toOk("\"#rrggbb\" でない"),
              c -> JString(Color.toHex(c)), _ -> Nil, get, set)

    /// 掛け目・線形の量の色（1 を超えてよい）。range は 3 つのどれにも当たる。
    pub def rgb(key: String, get: r -> Color, set: (Color, r) -> r): DocField[r] =
        field(key, JObject(Map#{ "list" => JString("float") }), rgbOf,
              c -> JArray(Vector#{ numberJson(c#r), numberJson(c#g), numberJson(c#b) }),
              c -> c#r :: c#g :: c#b :: Nil, get, set)

    /// 2 つの数。range は x と y のどちらにも当たる。
    pub def vec2(key: String, get: r -> Vec2.Vec2, set: (Vec2.Vec2, r) -> r): DocField[r] =
        field(key, JString("vec2"), vec2Of, JsonCodec.encodeVec2, v -> v#x :: v#y :: Nil, get, set)

    /// values のどれか 1 つを nameOf の字で書く。values に無い値は nameOf の字で書くが、読むと values のどれかになる。
    // WhyNot: Eq[t] を求めない — payload に record を持つ enum（PostStack.ViewTransform）は Eq を導けない。
    pub def choice(key: String, get: r -> t, set: (t, r) -> r, nameOf: t -> String, values: List[t]): DocField[r] =
        let byName = values |> List.map(v -> (nameOf(v), v)) |> List.toMap;
        let names = values |> List.map(nameOf);
        field(key, JObject(Map#{ "enum" => JArray(names |> List.map(JString) |> List.toVector) }),
              json -> JsonCodec.expectString(json) |> Option.flatMap(n -> Map.get(n, byName))
                  |> Option.toOk("${String.intercalate(" / ", names)} のどれでもない"),
              v -> JString(nameOf(v)), _ -> Nil, get, set)

    /// 入れ子 1 段の欄（{ ... } の object）。fields は中の欄の宣言で、書いていない欄は get(r) の値のまま。
    /// 中の欄が読めない・範囲の外・知らない鍵なら、この欄ぜんぶを r のまま 1 行言う（中の欄ごとには倒さない）。range・label・group は record 自身に付ける。
    pub def record(key: String, get: r -> s, set: (s, r) -> r, fields: List[DocField[s]]): DocField[r] =
        let rows = fields |> List.map(DocField.Internal.rowOf);
        let known = rows |> List.map(row -> row#key) |> List.toSet;
        Field.Field({
            key = key, decode = (json, r) -> recordOf(rows, known, json, get(r)) |> Result.map(s -> set(s, r)),
            encode = r -> JObject(rows |> List.map(row -> (row#key, row#encode(get(r)))) |> List.toMap),
            numbers = _ -> Nil, typeJson = JString("record"), range = None, label = None, group = None,
            nested = Some(r -> JObject(rows |> List.zipWithIndex
                |> List.map(match (i, row) -> (row#key, DocField.Internal.sectionOf(row, i + 1, get(r), true))) |> List.toMap))
        })

    // ── 足す ──

    /// 両端を含む範囲。外の値は読まずに既定値のまま 1 行言う。数の無い欄（bool・hex・choice）には効かない。
    pub def range(min: Float64, max: Float64, f: DocField[r]): DocField[r] = withRow(row -> { range = Some((min, max)) | row }, f)

    /// schema の見出し。
    pub def label(text: String, f: DocField[r]): DocField[r] = withRow(row -> { label = Some(text) | row }, f)

    /// schema のタブ（同じ group の欄が 1 枚のタブに並ぶ）。
    pub def group(name: String, f: DocField[r]): DocField[r] = withRow(row -> { group = Some(name) | row }, f)

    def withRow(change: Row[r] -> Row[r], f: DocField[r]): DocField[r] =
        let Field.Field(row) = f;
        Field.Field(change(row))

    def field(key: String, typeJson: Json, decode: Json -> Result[String, t], encode: t -> Json, numbers: t -> List[Float64],
              get: r -> t, set: (t, r) -> r): DocField[r] =
        Field.Field({
            key = key, decode = (json, r) -> decode(json) |> Result.map(v -> set(v, r)),
            encode = r -> encode(get(r)), numbers = r -> numbers(get(r)),
            typeJson = typeJson, range = None, label = None, group = None, nested = None
        })

    def recordOf(rows: List[DocField.Internal.Row[s]], known: Set[String], json: Json, seed: s): Result[String, s] = match json {
        case JObject(m) =>
            let unknown = Map.keysOf(m) |> Set.toList |> List.filter(k -> not Set.memberOf(k, known) and not String.startsWith(prefix = "//", k));
            if (List.isEmpty(unknown)) rows |> List.foldLeft((acc, row) -> Result.flatMap(innerOf(m, row), acc), Ok(seed))
            else Err("知らない鍵 ${String.intercalate(", ", unknown)}")
        case _          => Err("{ ... } の object でない")
    }

    def innerOf(m: Map[String, Json], row: DocField.Internal.Row[s]): s -> Result[String, s] = s -> match Map.get(row#key, m) {
        case None       => Ok(s)
        case Some(json) => DocField.Internal.decodeChecked(row, json, s) |> Result.mapErr(why -> "${row#key}: ${why}")
    }

    def numberJson(v: Float64): Json = JNumber(JsonCodec.floatToBd(v))

    // WhyNot: JsonCodec.expectInt を使わない — 2.5 を 2 に切り捨てて通すので、書き間違えた小数が黙って別の値になる。
    def wholeOf(json: Json): Option[Int32] =
        JsonCodec.expectFloat(json) |> Option.filter(v -> Float64.floor(v) == v) |> Option.flatMap(Float64.tryToInt32)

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
}
