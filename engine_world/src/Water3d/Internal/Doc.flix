// Water3d.Internal.Doc — *.water.json を Water3d.Settings に読む欄の宣言（schema は docs/water.schema.json。spec() から書く）。
// ゲームからは呼ばない（入口は Water3d.loadOr）。
//
// 欄が無ければ欄ごとに fallback の値で読む（古い Doc を、欄の増えた版でも読み続けるため）。flowA・flowB は中の欄も欄ごとに混ぜる。
// 型の違う欄・範囲の外の値（tiling が 0 以下・absorption が負・unitsPerMeter が 0 以下など）はその欄だけ fallback のまま 1 行言う。
pub mod Water3d.Internal.Doc {

    use Scene3d.NormalLayer
    use Water3d.Settings

    /// path の Doc を読む。無ければ黙って fallback・読めなければ 1 行言って fallback。
    pub def loadOr(fallback: Settings, path: String): Settings \ Fs.FileRead =
        DocSpec.loadOr(spec(), fallback, path)

    /// 欄の宣言（schema の並びもこの順）。
    pub def spec(): DocSpec.Spec[Settings] =
        DocSpec.make("water", List#{
            DocField.text("normalTexture", r -> r#normalTexture, (v, r) -> { normalTexture = v | r })
                |> DocField.label("法線マップの絵（project.json の textures に登録した名前。1 枚を flowA と flowB で違う倍率・向きに流す）"),
            DocField.record("flowA", r -> r#flowA, (v, r) -> { flowA = v | r }, layerFields())
                |> DocField.label("流れ A"),
            DocField.record("flowB", r -> r#flowB, (v, r) -> { flowB = v | r }, layerFields())
                |> DocField.label("流れ B（A と倍率を整数比にしないと繰り返しが縞に見える）"),
            DocField.rgb("shallowColor", r -> r#shallowColor, (v, r) -> { shallowColor = v | r }) |> DocField.range(0.0, 1.0)
                |> DocField.label("浅い所の色（sRGB・透けた底に掛かる色。暗いと夜は底が潰れる）"),
            DocField.rgb("deepColor", r -> r#deepColor, (v, r) -> { deepColor = v | r }) |> DocField.range(0.0, 1.0)
                |> DocField.label("深い所の色（sRGB・水面そのもの（光を当てる側）の色）"),
            DocField.rgb("absorption", r -> r#absorption, (v, r) -> { absorption = v | r }) |> DocField.range(0.0, 100.0)
                |> DocField.label("吸収（色ごと・1 m あたり・線形の量。深さ d の透過は e^(−absorption × d)。水は赤を先に吸うので r > g > b）"),
            DocField.float("refraction", r -> r#refraction, (v, r) -> { refraction = v | r }) |> DocField.range(0.0, 10.0)
                |> DocField.label("屈折（底の絵をずらす強さ。0 でずらさない）"),
            DocField.float("roughness", r -> r#roughness, (v, r) -> { roughness = v | r }) |> DocField.range(0.0, 1.0)
                |> DocField.label("粗さ（小さいほど映り込みが鋭い）"),
            DocField.float("foamWidth", r -> r#foamWidth, (v, r) -> { foamWidth = v | r }) |> DocField.range(0.0, 100.0)
                |> DocField.label("岸の泡の幅（m・水深がこの値より浅い所に泡が出る）"),
            DocField.rgb("foamColor", r -> r#foamColor, (v, r) -> { foamColor = v | r }) |> DocField.range(0.0, 1.0)
                |> DocField.label("泡の色（sRGB）"),
            DocField.float("unitsPerMeter", r -> r#unitsPerMeter, (v, r) -> { unitsPerMeter = v | r }) |> DocField.range(0.001, 100000.0)
                |> DocField.label("1 m の長さ（1 m にあたる場面の長さ。0 以下は読めない）")
        })

    def layerFields(): List[DocField.DocField[NormalLayer]] = List#{
        DocField.float("strength", r -> r#strength, (v, r) -> { strength = v | r }) |> DocField.range(0.0, 10.0)
            |> DocField.label("でこぼこの強さ（法線マップと同じ意味）"),
        DocField.float("tiling", r -> r#tiling, (v, r) -> { tiling = v | r }) |> DocField.range(0.001, 1000.0)
            |> DocField.label("uv の倍率（大きいほど波が細かい。0 以下は読めない）"),
        DocField.vec2("scroll", r -> r#scroll, (v, r) -> { scroll = v | r })
            |> DocField.label("流れ（uv / 秒。[x, y]。uv × tiling の後に足す）")
    }
}
