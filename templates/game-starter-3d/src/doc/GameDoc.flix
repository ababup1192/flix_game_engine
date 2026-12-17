mod GameDoc {
    use fge::{DocField, DocSpec}

    // WhyNot: record のまま外へ出さない。型検査が record を展開しないため enum で包む。
    pub type alias Rec = {
        title = String,
        hint = String,
        controls = String,
        quitPrompt = String
    }
    pub enum Doc(Rec)
    pub def rec(d: Doc): Rec = match d { case Doc.Doc(r) => r }

    pub def file(): DocRow.DocFile[Doc] =
        DocRow.docFile(spec(), defaultRec(), Doc.Doc, { doc = "assets/mygame.game.json", schema = "assets/game.schema.json" })

    // WhyNot: assets/mygame.game.json と別の値にしない（同じ値から出発する）。
    pub def defaults(): Doc = Doc.Doc(defaultRec())

    def defaultRec(): Rec =
        { title = "My Game", hint = "Press Enter or click", controls = "WASD move   Space jump   Mouse look   Esc quit",
          quitPrompt = "Quit?  Enter: yes  /  Esc: no" }

    def spec(): DocSpec.Spec[Rec] =
        DocSpec.make("game", List#{
            DocField.text("title", r -> r#title, (v, r) -> { title = v | r }) |> DocField.label("表紙の題"),
            DocField.text("hint", r -> r#hint, (v, r) -> { hint = v | r }) |> DocField.label("表紙の案内"),
            DocField.text("controls", r -> r#controls, (v, r) -> { controls = v | r }) |> DocField.label("遊んでいる間の操作の案内"),
            DocField.text("quitPrompt", r -> r#quitPrompt, (v, r) -> { quitPrompt = v | r }) |> DocField.label("終了の確認の文言")
        })
}
