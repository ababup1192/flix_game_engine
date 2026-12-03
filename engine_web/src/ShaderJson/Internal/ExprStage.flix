// ShaderJson.Internal.ExprStage のブラウザ版（make sync-engine-full-web が engine の同じ名前のファイルと入れ替える）。
// 書き出し（bin/fge export-web）が束へ入れる前に、式で書いた shader.json を木の JSON に開いてある。なので受けた JSON をそのまま返し、
// 式の前段（ShaderJson.Internal.Expr*）を wasm に入れない（門は bin/web-shader-expr-check.sh）。

pub mod ShaderJson.Internal.ExprStage {
    use Util.Json.Json
    use Util.Json.JsonError

    /// 受けた JSON をそのまま返す。
    pub def expand(_palette: Map[String, Color], json: Json): Result[JsonError, Json] = Ok(json)
}
