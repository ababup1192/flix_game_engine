// LookDoc — mygame.look.json（昼の見た目: 太陽と影・空と霞・ポストプロセス）の宣言ドキュメント層。
// 画風は昼の低ポリ。太陽の影と空と霞で奥行きを出し、PS1 風（psx）は画面の粗さだけを替える切り替え。
// assets/look.schema.json は spec() から書く（TestDocs が照らす）。fail-open: 読めない欄は既定値へ落とす。
mod LookDoc {
    use fge::{Color, DocField, DocSpec, PostStack}

    pub type alias Rec = {
        sunElevation = Float64, sunAzimuth = Float64, sunIntensity = Float64, sunColor = Color,
        shadowStrength = Float64, shadowDistance = Float64, shadowMapSize = Int32,
        ambient = Color, hemisphere = Float64, fogNear = Float64, fogFar = Float64, fog = Color,
        skyTop = Color, skyHorizon = Color, skyGround = Color,
        view = PostStack.ViewTransform, exposure = Float64, saturation = Float64, gain = Color, bloom = Float64, vignette = Float64, fxaa = Bool,
        psx = Bool
    }
    pub enum Doc(Rec)
    pub def rec(d: Doc): Rec = match d { case Doc.Doc(r) => r }

    /// 置き場と schema の置き場。読むのも照らすのもここから（Res.docRows）。
    pub def file(): DocRow.DocFile[Doc] =
        DocRow.docFile(spec(), defaultRec(), Doc.Doc, { doc = "assets/mygame.look.json", schema = "assets/look.schema.json" })

    pub def defaults(): Doc = Doc.Doc(defaultRec())

    def defaultRec(): Rec =
        { sunElevation = 41.0, sunAzimuth = -50.0, sunIntensity = 1.15, sunColor = Color.rgb(1.0, 0.95, 0.84),
          shadowStrength = 0.85, shadowDistance = 60.0, shadowMapSize = 2048,
          ambient = Color.rgb(0.34, 0.38, 0.50), hemisphere = 0.25, fogNear = 16.0, fogFar = 62.0, fog = Color.rgb(0.80, 0.88, 0.97),
          skyTop = Color.rgb(0.28, 0.50, 0.86), skyHorizon = Color.rgb(0.78, 0.88, 0.98), skyGround = Color.rgb(0.55, 0.60, 0.55),
          view = PostStack.ViewTransform.AgX, exposure = -0.2, saturation = 1.05, gain = Color.rgb(1.05, 0.99, 0.9), bloom = 0.25, vignette = 0.3, fxaa = true,
          psx = false }

    /// 欄の宣言（schema の並びもこの順）。
    def spec(): DocSpec.Spec[Rec] =
        let sun = DocField.group("太陽と影");
        let air = DocField.group("空と霞");
        let post = DocField.group("ポストプロセス");
        DocSpec.make("look", List#{
            DocField.float("sunElevation", r -> r#sunElevation, (v, r) -> { sunElevation = v | r }) |> DocField.range(5.0, 89.0) |> DocField.label("太陽の高さ（度）") |> sun,
            DocField.float("sunAzimuth", r -> r#sunAzimuth, (v, r) -> { sunAzimuth = v | r }) |> DocField.range(-180.0, 180.0) |> DocField.label("太陽の方位（度・+Z 側から +X へ）") |> sun,
            DocField.float("sunIntensity", r -> r#sunIntensity, (v, r) -> { sunIntensity = v | r }) |> DocField.range(0.0, 5.0) |> DocField.label("太陽の強さ") |> sun,
            DocField.hex("sunColor", r -> r#sunColor, (v, r) -> { sunColor = v | r }) |> DocField.label("太陽の色") |> sun,
            DocField.float("shadowStrength", r -> r#shadowStrength, (v, r) -> { shadowStrength = v | r }) |> DocField.range(0.0, 1.0) |> DocField.label("影の濃さ（0〜1）") |> sun,
            DocField.float("shadowDistance", r -> r#shadowDistance, (v, r) -> { shadowDistance = v | r }) |> DocField.range(5.0, 150.0) |> DocField.label("影を描く奥行き（m）") |> sun,
            DocField.int("shadowMapSize", r -> r#shadowMapSize, (v, r) -> { shadowMapSize = v | r }) |> DocField.range(256.0, 4096.0) |> DocField.label("影の地図の一辺（画素。0 で影なし）") |> sun,
            DocField.hex("ambient", r -> r#ambient, (v, r) -> { ambient = v | r }) |> DocField.label("どこにでも当たる光") |> air,
            DocField.float("hemisphere", r -> r#hemisphere, (v, r) -> { hemisphere = v | r }) |> DocField.range(0.0, 1.0) |> DocField.label("上を向く面ほど明るくする量") |> air,
            DocField.float("fogNear", r -> r#fogNear, (v, r) -> { fogNear = v | r }) |> DocField.range(0.0, 200.0) |> DocField.label("霞の始まる距離（m）") |> air,
            DocField.float("fogFar", r -> r#fogFar, (v, r) -> { fogFar = v | r }) |> DocField.range(1.0, 300.0) |> DocField.label("霞が濃くなりきる距離（m）") |> air,
            DocField.hex("fog", r -> r#fog, (v, r) -> { fog = v | r }) |> DocField.label("霞の色") |> air,
            DocField.hex("skyTop", r -> r#skyTop, (v, r) -> { skyTop = v | r }) |> DocField.label("空の天辺の色") |> air,
            DocField.hex("skyHorizon", r -> r#skyHorizon, (v, r) -> { skyHorizon = v | r }) |> DocField.label("地平線の近くの空の色") |> air,
            DocField.hex("skyGround", r -> r#skyGround, (v, r) -> { skyGround = v | r }) |> DocField.label("地平線より下の色") |> air,
            DocField.choice("view", r -> r#view, (v, r) -> { view = v | r }, viewName, List#{ PostStack.ViewTransform.AgX, PostStack.ViewTransform.Standard }) |> DocField.label("曲線（agx = 明るい所を白飛びさせない）") |> post,
            DocField.float("exposure", r -> r#exposure, (v, r) -> { exposure = v | r }) |> DocField.range(-4.0, 4.0) |> DocField.label("露出（段）") |> post,
            DocField.float("saturation", r -> r#saturation, (v, r) -> { saturation = v | r }) |> DocField.range(0.0, 2.0) |> DocField.label("彩度") |> post,
            DocField.rgb("gain", r -> r#gain, (v, r) -> { gain = v | r }) |> DocField.range(0.0, 2.0) |> DocField.label("明るい所の掛け目") |> post,
            DocField.float("bloom", r -> r#bloom, (v, r) -> { bloom = v | r }) |> DocField.range(0.0, 2.0) |> DocField.label("明るい所のにじみ（0 でにじませない）") |> post,
            DocField.float("vignette", r -> r#vignette, (v, r) -> { vignette = v | r }) |> DocField.range(0.0, 1.0) |> DocField.label("周りを暗く") |> post,
            DocField.bool("fxaa", r -> r#fxaa, (v, r) -> { fxaa = v | r }) |> DocField.label("縁のならし（FXAA）") |> post,
            DocField.bool("psx", r -> r#psx, (v, r) -> { psx = v | r }) |> DocField.label("PS1 風（粗い画素・頂点の揺れ・色数を落とす）") |> post
        })

    // WhyNot: AgX と Standard のほかを名前に出さない — Doc で選べるのは 2 つだけで、ほかの曲線は名前の無い値として agx に読み戻る。
    def viewName(v: PostStack.ViewTransform): String = match v {
        case PostStack.ViewTransform.Standard => "standard"
        case _                                => "agx"
    }

    /// 画面全体の後がけ（曲線・露出・色の掛け目・にじみ・周りを暗く・縁のならし）。Doc を読み直した時だけ組む。
    pub def postOf(look: Doc): PostStack.Stack =
        let l = rec(look);
        PostStack.preset(PostStack.Preset.Neutral)
            |> PostStack.withViewTransform(l#view)
            |> PostStack.withExposure(l#exposure)
            |> PostStack.withColorGrade(Some({ gain = l#gain, saturation = l#saturation | PostStack.colorGrade() }))
            |> PostStack.withBloom(if (l#bloom > 0.0) Some({ threshold = 1.0, smoothness = 0.5, size = 0.04, strength = l#bloom | PostStack.bloom() }) else None)
            |> PostStack.withVignette(Some({ strength = l#vignette, inner = 0.45, outer = 1.1, center = { x = 0.5, y = 0.5 } }))
            |> PostStack.withFxaa(l#fxaa)
}
