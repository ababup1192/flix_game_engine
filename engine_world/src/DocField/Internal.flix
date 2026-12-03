// DocField.Internal — DocSpec と DocField.record が欄の宣言を読む口。ゲームは呼ばない。
pub mod DocField.Internal {
    use Util.Json.Json
    use Util.Json.Json.{JObject, JString, JNumber}
    use DocField.Field

    /// 欄の宣言の中身。key = JSON の鍵・decode = 書いてあった値を r に入れる（読めなければ Err の理由）・
    /// encode = r のこの欄を JSON へ・numbers = r のこの欄の数（range で照らす。数の無い欄は Nil）・
    /// typeJson = schema の type・range = 両端を含む範囲・label・group = schema の見出しとタブ・
    /// nested = 入れ子の欄（record）の時だけ、seed を受けて中の欄の schema（fields の object）を返す。
    pub type alias Row[r] = {
        key = String, decode = (Json, r) -> Result[String, r], encode = r -> Json, numbers = r -> List[Float64],
        typeJson = Json, range = Option[(Float64, Float64)], label = Option[String], group = Option[String],
        nested = Option[r -> Json]
    }

    /// 欄の宣言の中身を取り出す。
    pub def rowOf(f: DocField.DocField[r]): Row[r] =
        let Field.Field(row) = f;
        row

    /// 読んで範囲を照らす。外れたら理由を Err に返す（r は変えない）。
    pub def decodeChecked(row: Row[r], json: Json, r: r): Result[String, r] =
        row#decode(json, r) |> Result.flatMap(next -> match row#range {
            case None           => Ok(next)
            case Some((lo, hi)) =>
                let values = row#numbers(next);
                if (List.forAll(v -> v >= lo and v <= hi, values)) Ok(next)
                else Err("範囲 ${lo}〜${hi} の外（${String.intercalate(", ", List.map(Float64.toString, values))}）")
        })

    /// schema（sections 方言）の欄 1 つ。入れ子の中（inRecord）の欄は kind を書かない。default は seed を書いた物。
    pub def sectionOf(row: Row[r], order: Int32, seed: r, inRecord: Bool): Json =
        let base = Map#{ "order" => JNumber(JsonCodec.intToBd(order)) } |> insertSome("label", Option.map(JString, row#label))
            |> insertSome("group", Option.map(JString, row#group));
        match row#nested {
            case Some(fieldsOf) => JObject(Map.insert("kind", JString("record"), Map.insert("fields", fieldsOf(seed), base)))
            case None           =>
                let typed = base |> Map.insert("type", row#typeJson) |> Map.insert("default", row#encode(seed))
                    |> insertSome("min", Option.map(match (lo, _) -> JNumber(JsonCodec.floatToBd(lo)), row#range))
                    |> insertSome("max", Option.map(match (_, hi) -> JNumber(JsonCodec.floatToBd(hi)), row#range));
                JObject(if (inRecord) typed else Map.insert("kind", JString("field"), typed))
        }

    def insertSome(key: String, value: Option[Json], m: Map[String, Json]): Map[String, Json] = match value {
        case Some(json) => Map.insert(key, json, m)
        case None       => m
    }
}
