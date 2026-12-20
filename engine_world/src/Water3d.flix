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

    /// 画風と描画負荷を別々に指定する。既存の Settings の保存形式は変えない。
    pub enum Style with Eq, ToString {
        case Photoreal case Cinematic case Stylized case Toon case Pixel case LowPoly case Fantasy
        case Lava case Mist
    }

    /// High は反射と透過の深度パス、Medium は格子、Low は通常の波だけを使う。
    pub enum Quality with Eq, ToString { case High case Medium case Low }

    /// 速度は m/s。clarity は吸収距離の倍率、whitewater・ripples・glints は各成分の倍率。
    pub type alias Profile = { style = Style, quality = Quality, speed = Float64, clarity = Float64,
        whitewater = Float64, ripples = Float64, glints = Float64, underwater = Bool,
        shallow = Color, deep = Color }

    pub def profile(): Profile =
        {style=Style.Photoreal,quality=Quality.High,speed=1.32,clarity=1.0,whitewater=1.0,
         ripples=1.0,glints=1.0,underwater=true,shallow=Color.rgb(0.91,0.965,0.948),deep=Color.rgb(0.032,0.188,0.202)}

    /// ゲームの DocRow にも単独の設定ファイルにも同じスキーマを使う。
    pub def profileSpec(): DocSpec.Spec[Profile] =
        DocSpec.make("water-profile",List#{
            DocField.choice("style",p -> p#style,(v,p) -> {style=v | p},s -> "${s}",
                List#{Style.Photoreal,Style.Cinematic,Style.Stylized,Style.Toon,Style.Pixel,Style.LowPoly,Style.Fantasy,Style.Lava,Style.Mist})
                |> DocField.label("画風") |> DocField.group("描画"),
            DocField.choice("quality",p -> p#quality,(v,p) -> {quality=v | p},q -> "${q}",List#{Quality.High,Quality.Medium,Quality.Low})
                |> DocField.label("品質") |> DocField.group("描画"),
            DocField.bool("underwater",p -> p#underwater,(v,p) -> {underwater=v | p}) |> DocField.label("水中のポストエフェクト") |> DocField.group("描画"),
            DocField.float("speed",p -> p#speed,(v,p) -> {speed=v | p}) |> DocField.range(0.0,3.0) |> DocField.label("流速（m/s）") |> DocField.group("流れ"),
            DocField.float("whitewater",p -> p#whitewater,(v,p) -> {whitewater=v | p}) |> DocField.range(0.0,2.0) |> DocField.label("白波") |> DocField.group("流れ"),
            DocField.float("ripples",p -> p#ripples,(v,p) -> {ripples=v | p}) |> DocField.range(0.0,2.0) |> DocField.label("さざ波") |> DocField.group("流れ"),
            DocField.float("glints",p -> p#glints,(v,p) -> {glints=v | p}) |> DocField.range(0.0,3.0) |> DocField.label("反射光") |> DocField.group("光と色"),
            DocField.float("clarity",p -> p#clarity,(v,p) -> {clarity=v | p}) |> DocField.range(0.1,5.0) |> DocField.label("透明度") |> DocField.group("光と色"),
            DocField.rgb("shallow",p -> p#shallow,(v,p) -> {shallow=v | p}) |> DocField.range(0.0,1.0) |> DocField.label("浅い水") |> DocField.group("光と色"),
            DocField.rgb("deep",p -> p#deep,(v,p) -> {deep=v | p}) |> DocField.range(0.0,1.0) |> DocField.label("深い水") |> DocField.group("光と色")
        })

    pub def loadProfile(path: String): Profile \ Fs.FileRead = DocSpec.loadOr(profileSpec(),profile(),path)

    /// 1 単位を 1 m とする渓流の設定。法線マップは呼び手のテクスチャを使う。
    pub def riverSettings(p: Profile, normal: String): Settings =
        let cinema = p#style == Style.Cinematic;
        let k = (if (cinema) 1.55 else 1.0)/Float64.max(0.1,p#clarity);
        {normalTexture=normal,flowA={strength=0.52,tiling=26.24,scroll=Vec2.v2(0.017,-0.56)},
         flowB={strength=0.41,tiling=74.88,scroll=Vec2.v2(-0.08,-1.55)},
         crestFoam=0.09,crestStart=0.46,waves={direction=Vec2.v2(0.14,1.0) | Scene3d.waves(1.35,0.016)},
         roughness=if (cinema) 0.045 else 0.098,refraction=0.018,shallowColor=p#shallow,
         deepColor=if (cinema) Color.rgb(0.008,0.075,0.15) else p#deep,
         absorption=Color.rgb(1.55*k,0.87*k,1.06*k),foamWidth=0.003,foamColor=Color.rgb(0.48,0.61,0.6) | defaults()}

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
