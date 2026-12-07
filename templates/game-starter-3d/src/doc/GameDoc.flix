// GameDoc — mygame.game.json（プレイヤーに見える文言）の宣言ドキュメント層。
// assets/game.schema.json は spec() から書く（TestDocs が照らす）。
// fail-open: 読めない・壊れているときは既定値へ落とす。
mod GameDoc {
    use fge::{DocField, DocSpec}

    // 型検査が record を展開しないため enum で包む。
    pub type alias Rec = {
        title = String,
        hint = String,
        controls = String,
        quitPrompt = String
    }
    pub enum Doc(Rec)
    pub def rec(d: Doc): Rec = match d { case Doc.Doc(r) => r }

    /// 置き場と schema の置き場。読むのも照らすのもここから（Res.docRows）。
    pub def file(): DocRow.DocFile[Doc] =
        DocRow.docFile(spec(), defaultRec(), Doc.Doc, { doc = "assets/mygame.game.json", schema = "assets/game.schema.json" })

    /// コード側の既定値（assets/mygame.game.json と同じ値）。
    pub def defaults(): Doc = Doc.Doc(defaultRec())

    def defaultRec(): Rec =
        { title = "My Game", hint = "Press Enter or click", controls = "WASD: move   Mouse: look   Esc: quit",
          quitPrompt = "Quit?  Enter: yes  /  Esc: no" }

    /// 欄の宣言（schema の並びもこの順）。
    def spec(): DocSpec.Spec[Rec] =
        DocSpec.make("game", List#{
            DocField.text("title", r -> r#title, (v, r) -> { title = v | r }) |> DocField.label("表紙の題"),
            DocField.text("hint", r -> r#hint, (v, r) -> { hint = v | r }) |> DocField.label("表紙の案内"),
            DocField.text("controls", r -> r#controls, (v, r) -> { controls = v | r }) |> DocField.label("遊んでいる間の操作の案内"),
            DocField.text("quitPrompt", r -> r#quitPrompt, (v, r) -> { quitPrompt = v | r }) |> DocField.label("終了の確認の文言")
        })
}
