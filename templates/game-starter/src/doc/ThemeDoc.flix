mod ThemeDoc {
    use fge::{Color, DocField, DocSpec}

    // WhyNot: record のまま外へ出さない。型検査が record を展開しないため enum で包む。
    pub type alias Rec = {
        // WhyNot: 明るさの順を崩さない。bg が最も暗く（輪郭・影）、accentDark・accent・accentLight の順に明るい。
        bg = Color,
        accentDark = Color,
        accent = Color,
        accentLight = Color
    }
    pub enum Doc(Rec)
    pub def rec(d: Doc): Rec = match d { case Doc.Doc(r) => r }

    pub def file(): DocRow.DocFile[Doc] =
        DocRow.docFile(spec(), defaultRec(), Doc.Doc, { doc = "assets/mygame.theme.json", schema = "assets/theme.schema.json" })

    // WhyNot: assets/mygame.theme.json と別の値にしない（同じ値から出発する）。
    pub def defaults(): Doc = Doc.Doc(defaultRec())

    def defaultRec(): Rec =
        let hex = text -> Color.hex(text) |> Option.getWithDefault({ r = 1.0, g = 0.0, b = 1.0 });
        { bg = hex("#081820"), accentDark = hex("#346856"), accent = hex("#88c070"), accentLight = hex("#e0f8d0") }

    def spec(): DocSpec.Spec[Rec] =
        DocSpec.make("theme", List#{
            DocField.hex("bg", r -> r#bg, (v, r) -> { bg = v | r }) |> DocField.label("最も暗い色（輪郭・影・縁）"),
            DocField.hex("accentDark", r -> r#accentDark, (v, r) -> { accentDark = v | r }) |> DocField.label("暗い面"),
            DocField.hex("accent", r -> r#accent, (v, r) -> { accent = v | r }) |> DocField.label("明るい面"),
            DocField.hex("accentLight", r -> r#accentLight, (v, r) -> { accentLight = v | r }) |> DocField.label("最も明るい色")
        })

    // WhyNot: 未知のキーを黒や透明にしない。マゼンタにして描き忘れが目に見えるようにする。
    pub def colorOf(doc: Doc, key: String): Color =
        let color = if (String.startsWith(prefix = "#", key)) Color.hex(key)
                    else DocSpec.colorOf(spec(), rec(doc), key);
        color |> Option.getWithDefault({ r = 1.0, g = 0.0, b = 1.0 })
}
