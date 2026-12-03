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
                |> DocField.label("1 m の長さ（1 m にあたる場面の長さ。0 以下は読めない）"),
            DocField.record("waves", r -> r#waves, (v, r) -> { waves = v | r }, waveFields())
                |> DocField.label("波（Gerstner 波。板の頂点を揺らし、法線も波から出す。amplitude が 0 なら揺らさない。板は細かい格子にする）"),
            DocField.float("crestFoam", r -> r#crestFoam, (v, r) -> { crestFoam = v | r }) |> DocField.range(0.0, 1.0)
                |> DocField.label("波の頂の泡の濃さ（0 で出さない・波を揺らさない水には出ない）"),
            DocField.float("crestStart", r -> r#crestStart, (v, r) -> { crestStart = v | r }) |> DocField.range(0.0, 2.0)
                |> DocField.label("泡が立つ高さ（amplitude に対する割合。この高さから上の山に泡が乗る）")
        })

    /// 波の中の欄（長さは m。Water3d.material が場面の長さへ直す）。
    def waveFields(): List[DocField.DocField[Scene3d.Waves]] = List#{
        DocField.vec2("direction", r -> r#direction, (v, r) -> { direction = v | r })
            |> DocField.label("進む向き（[x, z]。一番長い波の進む向き・長さは使わない）"),
        DocField.float("wavelength", r -> r#wavelength, (v, r) -> { wavelength = v | r }) |> DocField.range(0.01, 10000.0)
            |> DocField.label("波長（m・一番長い波。一番短い波はこの 0.23 倍）"),
        DocField.float("amplitude", r -> r#amplitude, (v, r) -> { amplitude = v | r }) |> DocField.range(0.0, 100.0)
            |> DocField.label("高さ（m・揺れの基準の高さ。4 本を足した山は約 2 倍まで。0 で揺らさない）"),
        DocField.float("speed", r -> r#speed, (v, r) -> { speed = v | r }) |> DocField.range(0.0, 100.0)
            |> DocField.label("速さの倍率（1 で本物の深い海の波の速さ）"),
        DocField.float("choppiness", r -> r#choppiness, (v, r) -> { choppiness = v | r }) |> DocField.range(0.0, 2.0)
            |> DocField.label("とがり（0 で縦にだけ動く丸い波・1 で山がとがる。1 を超えると山が折り返す）"),
        DocField.bool("vertexColorWeight", r -> r#vertexColorWeight, (v, r) -> { vertexColorWeight = v | r })
            |> DocField.label("頂点の色で弱める（真なら頂点の色の R（0..1）を揺れの重みにする。岸で波を消す）")
    }

    def layerFields(): List[DocField.DocField[NormalLayer]] = List#{
        DocField.float("strength", r -> r#strength, (v, r) -> { strength = v | r }) |> DocField.range(0.0, 10.0)
            |> DocField.label("でこぼこの強さ（法線マップと同じ意味）"),
        DocField.float("tiling", r -> r#tiling, (v, r) -> { tiling = v | r }) |> DocField.range(0.001, 1000.0)
            |> DocField.label("uv の倍率（大きいほど波が細かい。0 以下は読めない）"),
        DocField.vec2("scroll", r -> r#scroll, (v, r) -> { scroll = v | r })
            |> DocField.label("流れ（uv / 秒。[x, y]。uv × tiling の後に足す）")
    }
}
