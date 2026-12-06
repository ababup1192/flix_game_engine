// ThemeDoc — mygame.theme.json（絵の見え方）の宣言ドキュメント層と、スプライトの意味色キーを実色に解決する resolver。
// assets/theme.schema.json は spec() から書く（TestDocs が照らす）。
// fail-open: 読めない・壊れているときは既定値へ落とす。
mod ThemeDoc {
    use fge::{Color, DocField, DocSpec, PxShade}

    /// ドット絵の塗りの仕上げの強さ（0..1）。光の向きと粒は PxShade の既定（pxShade）。
    pub type alias Shade = { rim = Float64, contact = Float64, dither = Float64 }

    // 型検査が record を展開しないため enum で包む。
    pub type alias Rec = {
        bg = Color,
        accent = Color,
        // ドット絵の明るい面と暗い面（legend の A・d。PxShade のふち光・接地影が使う）。
        accentLight = Color,
        accentDark = Color,
        shade = Shade
    }
    pub enum Doc(Rec)
    pub def rec(d: Doc): Rec = match d { case Doc.Doc(r) => r }

    pub def path(): String = "assets/mygame.theme.json"

    /// コード側の既定値（assets/mygame.theme.json と同じ値から出発する）。
    pub def defaults(): Doc = Doc.Doc(defaultRec())

    def defaultRec(): Rec =
        { bg     = Color.rgb(0.066667, 0.066667, 0.101961),
          accent = Color.rgb(0.388235, 0.690196, 1.0),
          accentLight = Color.rgb(0.737255, 0.870588, 0.980392),
          accentDark = Color.rgb(0.188235, 0.372549, 0.572549),
          shade  = { rim = 1.0, contact = 1.0, dither = 0.5 } }

    /// PxShade へ渡す仕上げ。光は左上から・粒は無し。
    pub def pxShade(doc: Doc): PxShade.Spec =
        let s = rec(doc)#shade;
        { rim = s#rim, contact = s#contact, dither = s#dither, grain = 0.0, grainScale = 1, lightX = -1, lightY = -1 }

    /// 欄の宣言（schema の並びもこの順）。
    pub def spec(): DocSpec.Spec[Rec] =
        DocSpec.make("theme", List#{
            DocField.hex("bg", r -> r#bg, (v, r) -> { bg = v | r }) |> DocField.label("背景"),
            DocField.hex("accent", r -> r#accent, (v, r) -> { accent = v | r }) |> DocField.label("差し色"),
            DocField.hex("accentLight", r -> r#accentLight, (v, r) -> { accentLight = v | r }) |> DocField.label("差し色（明るい面）"),
            DocField.hex("accentDark", r -> r#accentDark, (v, r) -> { accentDark = v | r }) |> DocField.label("差し色（暗い面）"),
            DocField.record("shade", r -> r#shade, (v, r) -> { shade = v | r }, shadeFields()) |> DocField.label("ドット絵の仕上げ")
        })

    def shadeFields(): List[DocField.DocField[Shade]] = List#{
        DocField.float("rim", r -> r#rim, (v, r) -> { rim = v | r }) |> DocField.range(0.0, 1.0) |> DocField.label("ふち光（光の側の縁を明るく）"),
        DocField.float("contact", r -> r#contact, (v, r) -> { contact = v | r }) |> DocField.range(0.0, 1.0) |> DocField.label("接地影（影の側の縁を暗く）"),
        DocField.float("dither", r -> r#dither, (v, r) -> { dither = v | r }) |> DocField.range(0.0, 1.0) |> DocField.label("ディザ（明暗の境を市松に散らす）")
    }

    /// path の Doc を読む。無い・壊れているときは既定値で続ける（読めない欄は 1 行言う）。
    pub def load(p: String): Doc \ Fs.FileRead = Doc.Doc(DocSpec.loadOr(spec(), defaultRec(), p))

    // ── 派生色と resolver ──

    /// 白に近づける（ハイライト）。
    pub def lighten(c: Color, k: Float64): Color =
        Color.lighten(c, k)

    /// スプライトの意味色キー → 実色。未知のキーはマゼンタ（描き忘れが目に見える）。
    /// accentLight / accentDark は PxShade のふち光・接地影が使う明暗（絵は accent 1 色で平らに塗る）。
    pub def resolver(doc: Doc, key: String): Color =
        let r = rec(doc);
        match key {
            case "accent"      => r#accent
            case "accentLight" => r#accentLight
            case "accentDark"  => r#accentDark
            case _             => { r = 1.0, g = 0.0, b = 1.0 }
        }
}
