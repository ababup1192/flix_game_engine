// GameDoc — mygame.game.json（遊びの調整値とプレイヤーに見える文言）の宣言ドキュメント層。
// assets/game.schema.json は spec() から書く（TestDocs が照らす）。
// fail-open: 読めない・壊れているときは既定値へ落とす。
mod GameDoc {
    use fge::{DocField, DocSpec}

    // 型検査が record を展開しないため enum で包む。
    pub type alias Rec = {
        heroSpeed = Float64,
        title = String,
        hint = String,
        quitPrompt = String
    }
    pub enum Doc(Rec)
    pub def rec(d: Doc): Rec = match d { case Doc.Doc(r) => r }

    pub def path(): String = "assets/mygame.game.json"

    /// コード側の既定値（assets/mygame.game.json と同じ値）。
    pub def defaults(): Doc = Doc.Doc(defaultRec())

    def defaultRec(): Rec =
        { heroSpeed = 120.0, title = "My Game", hint = "Press Enter or tap", quitPrompt = "Quit?  Enter: yes  /  Esc: no" }

    /// 欄の宣言（schema の並びもこの順）。調整値と文言は別のタブに分ける。
    pub def spec(): DocSpec.Spec[Rec] =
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

    /// path の Doc を読む。無い・壊れているときは既定値で続ける（読めない欄は 1 行言う）。
    pub def loadOr(p: String): Doc \ Fs.FileRead = Doc.Doc(DocSpec.loadOr(spec(), defaultRec(), p))
}
