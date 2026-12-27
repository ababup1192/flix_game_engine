mod GameDoc {
    use fge::{DocField, DocSpec}

    // WhyNot: record のまま外へ出さない。型検査が record を展開しないため enum で包む。
    pub type alias Rec = {
        title = String,
        startLabel = String,
        moveLabel = String,
        jumpLabel = String,
        lookLabel = String,
        quitPrompt = String,
        quitYes = String,
        quitNo = String
    }
    pub enum Doc(Rec)
    pub def rec(d: Doc): Rec = match d { case Doc.Doc(r) => r }

    pub def file(): DocRow.DocFile[Doc] =
        DocRow.docFile(spec(), defaultRec(), Doc.Doc, { doc = "assets/mygame.game.json", schema = "assets/game.schema.json" })

    // WhyNot: assets/mygame.game.json と別の値にしない（同じ値から出発する）。
    pub def defaults(): Doc = Doc.Doc(defaultRec())

    def defaultRec(): Rec =
        { title = "My Game", startLabel = "Start", moveLabel = "Move", jumpLabel = "Jump", lookLabel = "Look",
          quitPrompt = "Quit the game?", quitYes = "Quit", quitNo = "Back" }

    def spec(): DocSpec.Spec[Rec] =
        DocSpec.make("game", List#{
            DocField.text("title", r -> r#title, (v, r) -> { title = v | r }) |> DocField.label("表紙の題"),
            DocField.text("startLabel", r -> r#startLabel, (v, r) -> { startLabel = v | r }) |> DocField.label("始めるボタン"),
            DocField.text("moveLabel", r -> r#moveLabel, (v, r) -> { moveLabel = v | r }) |> DocField.label("操作の案内: 歩く"),
            DocField.text("jumpLabel", r -> r#jumpLabel, (v, r) -> { jumpLabel = v | r }) |> DocField.label("操作の案内: 跳ぶ"),
            DocField.text("lookLabel", r -> r#lookLabel, (v, r) -> { lookLabel = v | r }) |> DocField.label("操作の案内: 見回す"),
            DocField.text("quitPrompt", r -> r#quitPrompt, (v, r) -> { quitPrompt = v | r }) |> DocField.label("終了の確認の文言"),
            DocField.text("quitYes", r -> r#quitYes, (v, r) -> { quitYes = v | r }) |> DocField.label("終了するボタン"),
            DocField.text("quitNo", r -> r#quitNo, (v, r) -> { quitNo = v | r }) |> DocField.label("遊びへ戻るボタン")
        })
}
