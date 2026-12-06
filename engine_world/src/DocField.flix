// DocField — Doc の欄 1 つの宣言（JSON の鍵・JSON の形・範囲・見出し）。DocSpec.make に並べると、
// 読む・schema・schema の既定値がこの宣言からだけ作られる。
//
//   DocField.float("topDeg", r -> r#topDeg, (v, r) -> { topDeg = v | r })
//       |> DocField.range(0.0, 60.0) |> DocField.label("画面の上の端で見下ろす角度（度）") |> DocField.group("カメラ")
//
// JSON の形は欄の型ごとに 1 つ: float・int・bool はそのまま・hex は "#rrggbb"・rgb は [r, g, b]（{r, g, b} も読む）・
// vec2 は {"x", "y"}（[x, y] も読む）・text は字・keyList は キー名の配列・choice は名前の字・record は入れ子 1 段の object。書く形はいつも前の方。
pub mod DocField {
    use Util.Json.Json
    use Util.Json.Json.{JObject, JString, JArray}
    use DocField.Internal.Access
    import java.lang.Object

    /// 欄 1 つ（外からは作れない。作るのは float・int などの部品）。
    enum Field[r](DocField.Internal.Row[r])

    /// Doc の欄 1 つ。r は Doc 全体の record。
    pub type alias DocField[r] = Field[r]

    // ── 部品 ──
    // WhyNot: 部品と「足す」を呼ぶ所へインラインさせない（@DontInline）— 欄の数だけ組み立てが写され、ブラウザ版の wasm が増える。

    /// 実数（JSON の数）。
    @DontInline
    pub def float(key: String, get: r -> Float64, set: (Float64, r) -> r): DocField[r] = fieldOf(key, "float", Access.Number(get, set))

    /// 整数（小数の付かない JSON の数）。
    @DontInline
    pub def int(key: String, get: r -> Int32, set: (Int32, r) -> r): DocField[r] = fieldOf(key, "int", Access.Whole(get, set))

    /// 字（JSON の文字列）。
    @DontInline
    pub def text(key: String, get: r -> String, set: (String, r) -> r): DocField[r] = fieldOf(key, "text", Access.Text(get, set))

    /// 字の並び（JSON の文字列の配列。空の配列もそのまま読む）。
    @DontInline
    pub def textList(key: String, get: r -> List[String], set: (List[String], r) -> r): DocField[r] =
        Field.Field({ key = key, access = Access.TextList(get, set), meta = DocField.Internal.metaOf(listOf("text")) })

    /// キー割り当ての列（JSON は "left": ["Left", "A"]・名前は GameEngine.Key の綴り）。知らない名前はその 1 個だけ落として 1 行言う。
    /// 全部落ちて空になる形（空の配列・全部知らない名前）は get(r) のまま 1 行言う。schema は widget "key"（Studio の押して割り当て）。
    @DontInline
    pub def keyList(key: String, get: r -> List[GameEngine.Key], set: (List[GameEngine.Key], r) -> r): DocField[r] =
        Field.Field({ key = key, access = Access.Keys(get, set), meta = DocField.Internal.keysMeta() })

    /// true か false。
    @DontInline
    pub def bool(key: String, get: r -> Bool, set: (Bool, r) -> r): DocField[r] = fieldOf(key, "bool", Access.Flag(get, set))

    /// sRGB の色（"#rrggbb"）。
    @DontInline
    pub def hex(key: String, get: r -> Color, set: (Color, r) -> r): DocField[r] = fieldOf(key, "color", Access.Hex(get, set))

    /// 掛け目・線形の量の色（1 を超えてよい）。range は 3 つのどれにも当たる。
    @DontInline
    pub def rgb(key: String, get: r -> Color, set: (Color, r) -> r): DocField[r] =
        Field.Field({ key = key, access = Access.Rgb(get, set), meta = DocField.Internal.metaOf(listOf("float")) })

    /// 2 つの数。range は x と y のどちらにも当たる。
    @DontInline
    pub def vec2(key: String, get: r -> Vec2.Vec2, set: (Vec2.Vec2, r) -> r): DocField[r] = fieldOf(key, "vec2", Access.Pair(get, set))

    /// values のどれか 1 つを nameOf の字で書く。values に無い値は nameOf の字で書くが、読むと values のどれかになる。
    // WhyNot: Eq[t] を求めない — payload に record を持つ enum（PostStack.ViewTransform）は Eq を導けない。
    @DontInline
    pub def choice(key: String, get: r -> t, set: (t, r) -> r, nameOf: t -> String, values: List[t]): DocField[r] =
        let byName = values |> List.map(v -> (nameOf(v), v)) |> List.toMap;
        let names = values |> List.map(nameOf);
        Field.Field({
            key = key, access = Access.Named(r -> nameOf(get(r)), (n, r) -> Map.get(n, byName) |> Option.map(v -> set(v, r)), names),
            meta = DocField.Internal.metaOf(JObject(Map#{ "enum" => JArray(names |> List.map(JString) |> List.toVector) }))
        })

    /// 入れ子 1 段の欄（{ ... } の object）。fields は中の欄の宣言で、書いていない欄は get(r) の値のまま。
    /// 中の欄が読めない・範囲の外・知らない鍵なら、この欄ぜんぶを r のまま 1 行言う（中の欄ごとには倒さない）。range・label・group は record 自身に付ける。
    @DontInline
    pub def record(key: String, get: r -> s, set: (s, r) -> r, fields: List[DocField[s]]): DocField[r] =
        let rows = DocField.Internal.eraseRows(fields |> List.map(DocField.Internal.rowOf));
        Field.Field({
            key = key,
            access = Access.Nested({ get = unchecked_cast(get as r -> Object), set = unchecked_cast(set as (Object, r) -> r),
                                     rows = rows, known = rows |> List.map(row -> row#key) |> List.toSet }),
            meta = DocField.Internal.metaOf(JString("record"))
        })

    // ── 足す ──

    /// 両端を含む範囲。外の値は読まずに既定値のまま 1 行言う。数の無い欄（bool・hex・choice）には効かない。
    @DontInline
    pub def range(min: Float64, max: Float64, f: DocField[r]): DocField[r] =
        let Field.Field(row) = f;
        Field.Field({ meta = { range = Some((min, max)) | row#meta } | row })

    /// schema の見出し。
    @DontInline
    pub def label(text: String, f: DocField[r]): DocField[r] =
        let Field.Field(row) = f;
        Field.Field({ meta = { label = Some(text) | row#meta } | row })

    /// schema のタブ（同じ group の欄が 1 枚のタブに並ぶ）。
    @DontInline
    pub def group(name: String, f: DocField[r]): DocField[r] =
        let Field.Field(row) = f;
        Field.Field({ meta = { group = Some(name) | row#meta } | row })

    def fieldOf(key: String, typeName: String, access: Access[r]): DocField[r] =
        Field.Field({ key = key, access = access, meta = DocField.Internal.metaOf(JString(typeName)) })

    def listOf(typeName: String): Json = JObject(Map#{ "list" => JString(typeName) })
}
