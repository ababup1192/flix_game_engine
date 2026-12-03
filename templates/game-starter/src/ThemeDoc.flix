// ThemeDoc — __NAME__.theme.json（絵の見え方）の宣言ドキュメント層と、スプライトの
// 意味色キーを実色に解決する resolver。持つのは 2 つ: 基準の色と、ドット絵の塗りの
// 仕上げ方（PxShade）。どちらも「保存して見ながら決める」物なので同じ Doc に置く。
// 派生色（ハイライト・影）は基準色から導く（導出できる値は Doc に置かない）。
// 欄の鍵・JSON の形・範囲・見出しは spec() の 1 行ずつ。assets/theme.schema.json は spec() から書く（TestDocs が照らす）。
// fail-open: 読めない・壊れているときは既定値へ落とす。
mod ThemeDoc {
    use fge::{Color, DocField, DocJson, DocSpec, PxShade}

    // World が持つ record は enum で包む（型検査が record を展開しないため）。
    pub type alias Rec = {
        bg = Color,
        accent = Color,
        shade = PxShade.Spec
    }
    pub enum Doc(Rec)
    pub def rec(d: Doc): Rec = match d { case Doc.Doc(r) => r }

    pub def path(): String = "assets/__NAME__.theme.json"

    /// コード側の既定値（assets/__NAME__.theme.json と同じ値から出発する）。
    /// 仕上げは「光は左上から・ふち光と接地影は全部・ディザは半分・粒は無し」。
    pub def defaults(): Doc = Doc.Doc(defaultRec())

    def defaultRec(): Rec =
        { bg     = Color.rgb(0.066667, 0.066667, 0.101961),
          accent = Color.rgb(0.388235, 0.690196, 1.0),
          shade  = { rim = 1.0, contact = 1.0, dither = 0.5, grain = 0.0, grainScale = 1, lightX = -1, lightY = -1 } }

    /// 欄の宣言（schema の並びもこの順）。
    pub def spec(): DocSpec.Spec[Rec] =
        DocSpec.make("theme", List#{
            DocField.hex("bg", r -> r#bg, (v, r) -> { bg = v | r }) |> DocField.label("背景"),
            DocField.hex("accent", r -> r#accent, (v, r) -> { accent = v | r }) |> DocField.label("差し色"),
            DocField.record("shade", r -> r#shade, (v, r) -> { shade = v | r }, shadeFields()) |> DocField.label("ドット絵の仕上げ")
        })

    def shadeFields(): List[DocField.DocField[PxShade.Spec]] = List#{
        DocField.float("rim", r -> r#rim, (v, r) -> { rim = v | r }) |> DocField.range(0.0, 1.0) |> DocField.label("ふち光（光の側の縁を明るく）"),
        DocField.float("contact", r -> r#contact, (v, r) -> { contact = v | r }) |> DocField.range(0.0, 1.0) |> DocField.label("接地影（影の側の縁を暗く）"),
        DocField.float("dither", r -> r#dither, (v, r) -> { dither = v | r }) |> DocField.range(0.0, 1.0) |> DocField.label("ディザ（明暗の境を市松に散らす）"),
        DocField.float("grain", r -> r#grain, (v, r) -> { grain = v | r }) |> DocField.range(0.0, 1.0) |> DocField.label("粒（面の内側に明暗の点）"),
        DocField.int("grainScale", r -> r#grainScale, (v, r) -> { grainScale = v | r }) |> DocField.range(1.0, 4.0) |> DocField.label("粒の粗さ（大きいほど塊になる）"),
        DocField.int("lightX", r -> r#lightX, (v, r) -> { lightX = v | r }) |> DocField.range(-1.0, 1.0) |> DocField.label("光の向き・横（-1 左 / 0 なし / +1 右）"),
        DocField.int("lightY", r -> r#lightY, (v, r) -> { lightY = v | r }) |> DocField.range(-1.0, 1.0) |> DocField.label("光の向き・縦（-1 上 / 0 なし / +1 下）")
    }

    /// テキストから Doc へ。JSON でなければ None・読めない欄はその欄だけ既定値。
    pub def fromJson(text: String): Option[Doc] =
        DocJson.parse(String.trim(text)) |> Option.map(json -> Doc.Doc(fst(DocSpec.read(spec(), defaultRec(), json))))

    /// path の Doc を読む。無い・壊れているときは既定値で続ける（読めない欄は 1 行言う）。
    pub def load(p: String): Doc \ Fs.FileRead = Doc.Doc(DocSpec.loadOr(spec(), defaultRec(), p))

    // ── 派生色と resolver ──

    /// 白に近づける（ハイライト）。
    pub def lighten(c: Color, k: Float64): Color =
        Color.lighten(c, k)

    /// スプライトの意味色キー → 実色。未知のキーはマゼンタ（描き忘れが目に見える）。
    /// accentLight / accentDark は PxShade のふち光・接地影が使う 3 段階の明暗
    /// （絵は accent 1 色で平らに塗り、明暗はここから導く）。
    pub def resolver(doc: Doc, key: String): Color =
        let accent = rec(doc)#accent;
        match key {
            case "accent"      => accent
            case "accentLight" => Color.warm(lighten(accent, 0.5), 0.15)
            case "accentDark"  => Color.cool(Color.darken(accent, 0.45), 0.15)
            case _             => { r = 1.0, g = 0.0, b = 1.0 }
        }
}
