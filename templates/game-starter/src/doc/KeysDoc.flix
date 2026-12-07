// WhyNot: 軸の合成や動きを Doc に出さない。外に出すのは「どのキーがどの操作か」だけ。
// WhyNot: 欄が空・知らない名前だけの時に空のまま使わない。その操作だけ既定へ落とし、書き間違いで操作不能を作らない。
mod KeysDoc {
    use fge::{DocField, DocSpec}
    use fge::GameEngine.Key

    // WhyNot: record のまま外へ出さない。型検査が record を展開しないため enum で包む。
    pub type alias Rec = {
        left = List[Key],
        right = List[Key],
        up = List[Key],
        down = List[Key]
    }
    pub enum Doc(Rec)
    pub def rec(d: Doc): Rec = match d { case Doc.Doc(r) => r }

    pub def file(): DocRow.DocFile[Doc] =
        DocRow.docFile(spec(), defaultRec(), Doc.Doc, { doc = "assets/player.keys.json", schema = "assets/keys.schema.json" })

    // WhyNot: assets/player.keys.json と別の割り当てにしない（同じ割り当てから出発する）。
    pub def defaults(): Doc = Doc.Doc(defaultRec())

    def defaultRec(): Rec =
        { left  = Key.Left :: Key.A :: Nil,
          right = Key.Right :: Key.D :: Nil,
          up    = Key.Up :: Key.W :: Nil,
          down  = Key.Down :: Key.S :: Nil }

    def spec(): DocSpec.Spec[Rec] =
        DocSpec.make("keys", List#{
            DocField.keyList("left", r -> r#left, (v, r) -> { left = v | r }) |> DocField.label("左へ動く"),
            DocField.keyList("right", r -> r#right, (v, r) -> { right = v | r }) |> DocField.label("右へ動く"),
            DocField.keyList("up", r -> r#up, (v, r) -> { up = v | r }) |> DocField.label("上へ動く"),
            DocField.keyList("down", r -> r#down, (v, r) -> { down = v | r }) |> DocField.label("下へ動く")
        })
}
