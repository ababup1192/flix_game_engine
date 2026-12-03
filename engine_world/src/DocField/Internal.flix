// DocField.Internal — DocSpec が欄の宣言を読む口。ゲームは呼ばない。
pub mod DocField.Internal {
    use Util.Json.Json
    use DocField.Field

    /// 欄の宣言の中身。key = JSON の鍵・decode = 書いてあった値を r に入れる（読めなければ Err の理由）・
    /// encode = r のこの欄を JSON へ・numbers = r のこの欄の数（range で照らす。数の無い欄は Nil）・
    /// typeJson = schema の type・range = 両端を含む範囲・label・group = schema の見出しとタブ。
    pub type alias Row[r] = {
        key = String, decode = (Json, r) -> Result[String, r], encode = r -> Json, numbers = r -> List[Float64],
        typeJson = Json, range = Option[(Float64, Float64)], label = Option[String], group = Option[String]
    }

    /// 欄の宣言の中身を取り出す。
    pub def rowOf(f: DocField.DocField[r]): Row[r] =
        let Field.Field(row) = f;
        row
}
