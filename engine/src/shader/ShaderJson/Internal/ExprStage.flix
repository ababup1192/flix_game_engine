// ShaderJson.Internal.ExprStage — ShaderJson.parseWith が式の前段を呼ぶ 1 か所（デスクトップ版: 式を木の JSON へ開く）。
// ブラウザ版の束（make sync-engine-full-web）はこのファイルを外し、engine_web の同じ名前の素通しの版を入れる。
// 書き出し（bin/fge export-web）が束へ入れる前に式を木へ開いておくので、wasm は前段を持たない。
// WhyNot: 書き出しの付け替え（fge.teavmfix.Rewrite）で前段を外さない — Flix は小さな関数を呼ぶ所へ展開するので、
// 付け替える呼び出しの形が組むたびに変わる。ソースの 1 ファイルを替えれば、Flix が入口から辿れない前段を jar に入れない。

pub mod ShaderJson.Internal.ExprStage {
    use Util.Json.Json
    use Util.Json.JsonError

    /// 式の字と properties を木の JSON へ開く（木だけの文書は 1 字も変えない）。
    pub def expand(palette: Map[String, Color], json: Json): Result[JsonError, Json] =
        ShaderJson.Internal.ExprRead.expand(palette, json)
}
