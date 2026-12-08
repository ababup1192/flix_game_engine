mod GameDoc {
    use fge::{DocField, DocSpec}

    // WhyNot: record のまま外へ出さない。型検査が record を展開しないため enum で包む。
    pub type alias Rec = {
        heroSpeed = Float64,
        title = String,
        hint = String,
        quitPrompt = String
    }
    pub enum Doc(Rec)
    pub def rec(d: Doc): Rec = match d { case Doc.Doc(r) => r }

    pub def file(): DocRow.DocFile[Doc] =
        DocRow.docFile(spec(), defaultRec(), Doc.Doc, { doc = "assets/dialogue_sample.game.json", schema = "assets/game.schema.json" })

    // WhyNot: assets/dialogue_sample.game.json と別の値にしない（同じ値から出発する）。
    pub def defaults(): Doc = Doc.Doc(defaultRec())

    def defaultRec(): Rec =
        { heroSpeed = 120.0, title = "Dialogue Sample", hint = "Press Enter or tap", quitPrompt = "Quit?  Enter: yes  /  Esc: no" }

    def spec(): DocSpec.Spec[Rec] =
        DocSpec.make("game", List#{
            DocField.float("heroSpeed", r -> r#heroSpeed, (v, r) -> { heroSpeed = v | r })
                |> DocField.range(0.0, 600.0) |> DocField.label("主人公の速さ（px/秒）") |> DocField.group("tuning"),
            DocField.text("title", r -> r#title, (v, r) -> { title = v | r })
                |> DocField.label("表紙の題") |> DocField.group("text"),
            DocField.text("hint", r -> r#hint, (v, r) -> { hint = v | r })
                |> DocField.label("表紙の案内") |> DocField.group("text"),
            DocField.text("quitPrompt", r -> r#quitPrompt, (v, r) -> { quitPrompt = v | r })
                |> DocField.label("終了の確認の文言") |> DocField.group("text")
        })
}
