// TownLook — 昼の見た目の Doc（assets/town.look.json）。カメラの角度・太陽と影・空と霞・ポストプロセス。無い欄は既定値で続ける。
// 欄の鍵・JSON の形・範囲・見出しは spec() の 1 行ずつ。assets/look.schema.json は spec() から書く（TestDocs が照らす）。
mod TownLook {
    use fge::{Color, DocField, DocSpec, PostStack, Scene3d, Vec2}

    /// 見た目のつまみ。欄の意味は spec() の label。
    pub type alias Rec = { topDeg = Float64, bottomDeg = Float64, far = Float64,
                           shadowDistance = Float64, shadowStrength = Float64, shadowPcf = Int32,
                           sunElevation = Float64, sunAzimuth = Float64, sunIntensity = Float64, sunColor = Color, lightUnits = Scene3d.LightUnits,
                           ambient = Color, hemisphere = Float64, boardTint = Float64, charShadowScale = Vec2.Vec2, snapToTexels = Bool,
                           fogNear = Float64, fogFar = Float64, fog = Color, sky = Color,
                           view = PostStack.ViewTransform, exposure = Float64, fStop = Float64, saturation = Float64,
                           lift = Color, gamma = Color, gain = Color, vignette = Float64, fxaa = Bool }

    pub enum Look(Rec)

    pub def rec(l: Look): Rec = match l { case Look.Look(r) => r }

    pub def path(): String = "assets/town.look.json"

    /// 既定の値（晴れた昼: 15°→50°・太陽 40°/35°）。
    pub def defaults(): Look = Look.Look(defaultRec())

    def defaultRec(): Rec =
        { topDeg = 15.0, bottomDeg = 50.0, far = 60.0, shadowDistance = 28.0, shadowStrength = 1.0, shadowPcf = 2,
          sunElevation = 40.0, sunAzimuth = 35.0, sunIntensity = 10.367, sunColor = Color.rgb(1.0, 0.95, 0.86), lightUnits = Scene3d.LightUnits.Physical,
          ambient = Color.rgb(0.15, 0.17, 0.24), hemisphere = 0.15, boardTint = 1.0, charShadowScale = Vec2.v2(0.6, 0.8), snapToTexels = true,
          fogNear = 18.0, fogFar = 70.0, fog = Color.rgb(0.88, 0.92, 0.98), sky = Color.rgb(0.7, 0.8, 0.95),
          view = PostStack.ViewTransform.AgX, exposure = -0.3, fStop = 0.08, saturation = 1.05,
          lift = Color.rgb(1.0, 1.0, 1.0), gamma = Color.rgb(1.0, 1.0, 1.0), gain = Color.rgb(1.06, 0.99, 0.88), vignette = 0.35, fxaa = true }

    /// path の Doc を読む。無ければ黙って既定値・読めない欄は 1 行言ってその欄だけ既定値。
    pub def load(p: String): Look \ Fs.FileRead = Look.Look(DocSpec.loadOr(spec(), defaultRec(), p))

    /// 欄の宣言（schema の並びもこの順）。
    pub def spec(): DocSpec.Spec[Rec] =
        let camera = DocField.group("カメラ");
        let sun = DocField.group("太陽と影");
        let air = DocField.group("空と霞");
        let post = DocField.group("ポストプロセス");
        DocSpec.make("look", List#{
            DocField.float("topDeg", r -> r#topDeg, (v, r) -> { topDeg = v | r }) |> DocField.range(0.0, 60.0) |> DocField.label("画面の上の端で地面を見下ろす角度（度）") |> camera,
            DocField.float("bottomDeg", r -> r#bottomDeg, (v, r) -> { bottomDeg = v | r }) |> DocField.range(20.0, 85.0) |> DocField.label("画面の下の端で地面を見下ろす角度（度）") |> camera,
            DocField.float("far", r -> r#far, (v, r) -> { far = v | r }) |> DocField.range(20.0, 300.0) |> DocField.label("カメラの奥の端（m）") |> camera,
            DocField.float("sunElevation", r -> r#sunElevation, (v, r) -> { sunElevation = v | r }) |> DocField.range(5.0, 89.0) |> DocField.label("太陽の高さ（度）") |> sun,
            DocField.float("sunAzimuth", r -> r#sunAzimuth, (v, r) -> { sunAzimuth = v | r }) |> DocField.range(-180.0, 180.0) |> DocField.label("太陽の方位（度・南 = 手前から東へ）") |> sun,
            DocField.float("sunIntensity", r -> r#sunIntensity, (v, r) -> { sunIntensity = v | r }) |> DocField.range(0.0, 30.0) |> DocField.label("太陽の強さ") |> sun,
            DocField.hex("sunColor", r -> r#sunColor, (v, r) -> { sunColor = v | r }) |> DocField.label("太陽の色") |> sun,
            DocField.choice("lightUnits", r -> r#lightUnits, (v, r) -> { lightUnits = v | r }, unitsName, List#{ Scene3d.LightUnits.Physical, Scene3d.LightUnits.Legacy }) |> DocField.label("光の量の読み方（physical = 逆二乗・拡散に 1/π）") |> sun,
            DocField.float("shadowDistance", r -> r#shadowDistance, (v, r) -> { shadowDistance = v | r }) |> DocField.range(5.0, 150.0) |> DocField.label("太陽の影を描く奥行き（m）") |> sun,
            DocField.float("shadowStrength", r -> r#shadowStrength, (v, r) -> { shadowStrength = v | r }) |> DocField.range(0.0, 1.0) |> DocField.label("影の濃さ（0〜1）") |> sun,
            DocField.int("shadowPcf", r -> r#shadowPcf, (v, r) -> { shadowPcf = v | r }) |> DocField.range(0.0, 8.0) |> DocField.label("影の縁をならす幅（画素）") |> sun,
            DocField.vec2("charShadowScale", r -> r#charShadowScale, (v, r) -> { charShadowScale = v | r }) |> DocField.label("キャラの影の板の幅と高さの倍率（見えている板は変えない）") |> sun,
            DocField.hex("ambient", r -> r#ambient, (v, r) -> { ambient = v | r }) |> DocField.label("どこにでも当たる光") |> air,
            DocField.float("hemisphere", r -> r#hemisphere, (v, r) -> { hemisphere = v | r }) |> DocField.range(0.0, 1.0) |> DocField.label("上を向く面ほど明るくする量") |> air,
            DocField.float("boardTint", r -> r#boardTint, (v, r) -> { boardTint = v | r }) |> DocField.range(0.2, 2.0) |> DocField.label("板（木・街灯・キャラ）の明るさ") |> air,
            DocField.bool("snapToTexels", r -> r#snapToTexels, (v, r) -> { snapToTexels = v | r }) |> DocField.label("板とカメラを 1 テクセルに丸める（ドット絵の揺れを止める）") |> air,
            DocField.float("fogNear", r -> r#fogNear, (v, r) -> { fogNear = v | r }) |> DocField.range(0.0, 200.0) |> DocField.label("霞の始まる距離（m）") |> air,
            DocField.float("fogFar", r -> r#fogFar, (v, r) -> { fogFar = v | r }) |> DocField.range(1.0, 300.0) |> DocField.label("霞が濃くなりきる距離（m）") |> air,
            DocField.hex("fog", r -> r#fog, (v, r) -> { fog = v | r }) |> DocField.label("霞の色") |> air,
            DocField.hex("sky", r -> r#sky, (v, r) -> { sky = v | r }) |> DocField.label("空の色") |> air,
            DocField.choice("view", r -> r#view, (v, r) -> { view = v | r }, viewName, List#{ PostStack.ViewTransform.AgX, PostStack.ViewTransform.Standard }) |> DocField.label("曲線（agx = 明るい所を白飛びさせない）") |> post,
            DocField.float("exposure", r -> r#exposure, (v, r) -> { exposure = v | r }) |> DocField.range(-4.0, 4.0) |> DocField.label("露出（段）") |> post,
            DocField.float("fStop", r -> r#fStop, (v, r) -> { fStop = v | r }) |> DocField.range(0.0, 1.0) |> DocField.label("ピントのぼけの強さ（0 でぼかさない）") |> post,
            DocField.float("saturation", r -> r#saturation, (v, r) -> { saturation = v | r }) |> DocField.range(0.0, 2.0) |> DocField.label("彩度") |> post,
            DocField.float("vignette", r -> r#vignette, (v, r) -> { vignette = v | r }) |> DocField.range(0.0, 1.0) |> DocField.label("周りを暗く") |> post,
            DocField.bool("fxaa", r -> r#fxaa, (v, r) -> { fxaa = v | r }) |> DocField.label("縁のならし（FXAA）") |> post,
            DocField.rgb("lift", r -> r#lift, (v, r) -> { lift = v | r }) |> DocField.range(0.0, 2.0) |> DocField.label("暗い所の掛け目") |> post,
            DocField.rgb("gamma", r -> r#gamma, (v, r) -> { gamma = v | r }) |> DocField.range(0.0, 2.0) |> DocField.label("中間の掛け目") |> post,
            DocField.rgb("gain", r -> r#gain, (v, r) -> { gain = v | r }) |> DocField.range(0.0, 2.0) |> DocField.label("明るい所の掛け目") |> post
        })

    def unitsName(u: Scene3d.LightUnits): String = match u {
        case Scene3d.LightUnits.Legacy   => "legacy"
        case Scene3d.LightUnits.Physical => "physical"
    }

    // WhyNot: AgX と Standard のほかを名前に出さない — Doc で選べるのは 2 つだけで、ほかの曲線は名前の無い値として agx に読み戻る。
    def viewName(v: PostStack.ViewTransform): String = match v {
        case PostStack.ViewTransform.Standard => "standard"
        case _                                => "agx"
    }
}
