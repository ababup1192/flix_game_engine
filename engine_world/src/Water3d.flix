// Water3d — 池・運河の水の板の見た目を決める値（Settings）と、その Doc（*.water.json）の読み込み。
pub mod Water3d {

    use Scene3d.NormalLayer

    /// 水の見た目の値。Doc（docs/water.schema.json）と同じ欄。コードで替えるときは `{ roughness = 0.1 | Water3d.defaults() }` と書く（欄を足しても壊れない）。
    /// 色は sRGB の 0..1。absorption は線形の量で 1 m あたり（色ごと）。unitsPerMeter は 1 m にあたる場面の長さ。
    /// waves = 板の頂点を揺らす Gerstner 波（Scene3d.Waves の欄・wavelength と amplitude は m。amplitude が 0 以下なら揺らさない）・
    /// crestFoam = 波の頂の泡の濃さ（0..1。0 で出さない・波を揺らさない水には出ない）・crestStart = 泡が立ち始める高さ（amplitude に対する割合）。
    pub type alias Settings = {
        normalTexture = String,
        flowA = NormalLayer,
        flowB = NormalLayer,
        shallowColor = Color,
        deepColor = Color,
        absorption = Color,
        refraction = Float64,
        roughness = Float64,
        foamWidth = Float64,
        foamColor = Color,
        unitsPerMeter = Float64,
        waves = Scene3d.Waves,
        crestFoam = Float64,
        crestStart = Float64
    }

    /// 夜の運河向けの既定値。
    /// WhyNot: absorption を赤 > 緑 > 青にして 1 m で赤 0.64・青 0.94 だけ残す — 水は赤から先に吸うので深さで青緑に寄り、1〜2 m の底が灯りの下で少し見える強さ。
    /// 強くすると夜は底が真っ黒になり、弱いと水に見えない。
    /// shallowColor を明るい青緑にするのは、透けた底に掛かる色で、暗い色だと夜の運河が潰れるため。deepColor は光を当てる側なので暗い藍にし、灯りの映りが主役になる。
    /// flowA と flowB の tiling を整数比にしないのは、2 通りの繰り返しが揃って縞に見えるのを避けるため。向きも逆にする。
    /// unitsPerMeter 1.0 は場面の長さ 1 を 1 m とする。
    /// waves は高さ 0（池・運河の板は揺らさない。高さを入れれば波長 18 m・+x と少し +z へ進む海の波）。crestStart 0.6 は 4 本の波が重なって高くなった山だけに泡が乗る高さ。
    pub def defaults(): Settings = {
        normalTexture = "water_normal",
        flowA = { strength = 0.6, tiling = 4.0, scroll = Vec2.v2(0.02, 0.01) },
        flowB = { strength = 0.4, tiling = 6.7, scroll = Vec2.v2(-0.015, 0.025) },
        shallowColor = { r = 0.55, g = 0.80, b = 0.85 },
        deepColor = { r = 0.04, g = 0.14, b = 0.20 },
        absorption = { r = 0.45, g = 0.12, b = 0.06 },
        refraction = 0.04,
        roughness = 0.08,
        foamWidth = 0.25,
        foamColor = { r = 0.85, g = 0.92, b = 0.95 },
        unitsPerMeter = 1.0,
        waves = Scene3d.waves(18.0, 0.0),
        crestFoam = 0.0,
        crestStart = 0.6
    }

    /// path の *.water.json を読む。ファイルが無いのは正常系で黙って defaults()。
    /// 有るのに読めない・壊れている時は defaults() で続けて 1 行知らせる。Doc に無い欄は欄ごとに defaults() の値で読む。
    pub def loadOr(path: String): Settings \ Fs.FileRead =
        Water3d.Internal.Doc.loadOr(defaults(), path)

    /// 水の板に付ける材質。底が透けて見え（屈折・深さで色が抜ける）、岸に泡が立ち、灯りと岸が画面の上の映り込みで映る。
    /// 読み込みで 1 回作って Resources に持つ（毎コマ作らない。流れは場面の time だけで進む）。置いた物は staticGroup に入れてよい。
    /// 不透明の材質で、写しを読むので影の地図には入らない。waves の amplitude が 0 より大きいなら板の頂点を Gerstner 波で揺らす（Scene3d.withWaves。板は細かい格子にする）。
    pub def material(settings: Settings): Scene3d.Material3d =
        let s = match Water3d.Internal.Spec.validLength(settings) {
            case (v, None)       => v
            case (v, Some(line)) => Log.warnThen(line, v)
        };
        Scene3d.material(Water3d.Internal.Spec.spec(s))
            |> Scene3d.withEmission(Water3d.Internal.Spec.emission(s))
            |> Scene3d.withMetallicRoughness(0.0, s#roughness)
            |> Scene3d.withNormalLayers(s#normalTexture, s#flowA, Some(s#flowB))
            |> Scene3d.withReflections(Scene3d.Reflections.ScreenSpace)
            |> Scene3d.Internal.MaterialFlags.withTransmissionFresnel
            |> withWavesOf(s)

    /// waves の amplitude が 0 より大きいなら、長さを m から場面の長さへ直して材質に付ける。
    // WhyNot: waves を Option にしない — Doc の欄の宣言（DocField）は無い欄を表せず、書き戻した Doc を読み直すと揺れる水に変わる。
    // WhyNot: speed をそのまま渡さない — Scene3d.Waves の速さは長さ 1 を 1 m とした重力の式で、場面の長さが m でない時に波が遅く（速く）見える。√unitsPerMeter を掛けると本物の速さ。
    def withWavesOf(s: Settings, m: Scene3d.Material3d): Scene3d.Material3d =
        if (Water3d.Internal.Spec.isWavy(s)) Scene3d.withWaves(Water3d.Internal.Spec.wavesInScene(s, s#waves), m) else m
}
