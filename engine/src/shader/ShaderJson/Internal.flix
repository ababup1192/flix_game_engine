// ShaderJson.Internal — ShaderJson の中身を置く子のモジュールの親（式の前段 Expr*）。ゲームからは呼ばない。
// WhyNot: 子の関数を非 pub にしない — Flix では親から子の関数を呼ぶには pub が要り、パッケージの中だけで見える pub が無い。

pub mod ShaderJson.Internal {
    use Util.Json.Json
    use Util.Json.JsonError

    /// 式の前段を通さずに木の JSON だけを読む（`_s数字` の shared も通す）。式の前段の出力と、往復のテストが使う。
    pub def parseTreeWith(palette: Map[String, Color], json: Json): Result[JsonError, ShaderDoc.Spec] =
        ShaderJson.parseTreeWith(palette, json)
}
