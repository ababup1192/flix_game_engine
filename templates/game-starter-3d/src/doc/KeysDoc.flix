// WhyNot: 動きを Doc に出さない。外に出すのは「どのキーがどの操作か」だけ。
// WhyNot: 欄が空・知らない名前だけの時に空のまま使わない。その操作だけ既定へ落とし、書き間違いで操作不能を作らない。
mod KeysDoc {
    use fge::{DocField, DocSpec}
    use fge::GameEngine.Key

    // WhyNot: record のまま外へ出さない。型検査が record を展開しないため enum で包む。
    pub type alias Rec = {
        forward = List[Key],
        back = List[Key],
        left = List[Key],
        right = List[Key],
        turnLeft = List[Key],
        turnRight = List[Key],
        jump = List[Key]
    }
    pub enum Doc(Rec)
    pub def rec(d: Doc): Rec = match d { case Doc.Doc(r) => r }

    pub def file(): DocRow.DocFile[Doc] =
        DocRow.docFile(spec(), defaultRec(), Doc.Doc, { doc = "assets/player.keys.json", schema = "assets/keys.schema.json" })

    // WhyNot: assets/player.keys.json と別の割り当てにしない（同じ割り当てから出発する）。
    pub def defaults(): Doc = Doc.Doc(defaultRec())

    def defaultRec(): Rec =
        { forward = Key.W :: Key.Up :: Nil, back = Key.S :: Key.Down :: Nil, left = Key.A :: Nil, right = Key.D :: Nil,
          turnLeft = Key.Q :: Key.Left :: Nil, turnRight = Key.E :: Key.Right :: Nil, jump = Key.Space :: Nil }

    def spec(): DocSpec.Spec[Rec] =
        DocSpec.make("keys", List#{
            DocField.keyList("forward", r -> r#forward, (v, r) -> { forward = v | r }) |> DocField.label("前へ歩く"),
            DocField.keyList("back", r -> r#back, (v, r) -> { back = v | r }) |> DocField.label("後ろへ歩く"),
            DocField.keyList("left", r -> r#left, (v, r) -> { left = v | r }) |> DocField.label("左へ歩く"),
            DocField.keyList("right", r -> r#right, (v, r) -> { right = v | r }) |> DocField.label("右へ歩く"),
            DocField.keyList("turnLeft", r -> r#turnLeft, (v, r) -> { turnLeft = v | r }) |> DocField.label("カメラを左へ回す"),
            DocField.keyList("turnRight", r -> r#turnRight, (v, r) -> { turnRight = v | r }) |> DocField.label("カメラを右へ回す"),
            DocField.keyList("jump", r -> r#jump, (v, r) -> { jump = v | r }) |> DocField.label("ジャンプ")
        })
}
