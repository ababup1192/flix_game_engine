// KeysDoc — player.keys.json（キー割り当て）の宣言ドキュメント層。
// 「どのキーがどの操作か」だけを外に出す — 動きはコード（Controls / World）のまま。
// 1 つの操作に複数キーを並べられる（矢印と WASD の両対応のような形）。
// assets/keys.schema.json は spec() から書く（TestDocs が照らす）。
// fail-open — 読めない・壊れているときは既定値へ落とす。操作の欄が空・全部知らない名前のときも、
// その操作だけ既定へ落ちる — 書き間違いで操作不能を作らない。
mod KeysDoc {
    use fge::{DocField, DocSpec}
    use fge::GameEngine.Key

    /// 操作ごとのキーの列。同じ操作に複数キーを割り当ててよい。
    // World が持つ record は enum で包む（型検査が record を展開しないため）。
    pub type alias Rec = {
        forward = List[Key],    // カメラの向きへ歩く
        back = List[Key],       // カメラと逆へ歩く
        left = List[Key],       // 左へ歩く
        right = List[Key],      // 右へ歩く
        turnLeft = List[Key],   // カメラを左へ回す
        turnRight = List[Key]   // カメラを右へ回す
    }
    pub enum Doc(Rec)
    pub def rec(d: Doc): Rec = match d { case Doc.Doc(r) => r }

    /// 置き場と schema の置き場。読むのも照らすのもここから（Res.docRows）。
    pub def file(): DocRow.DocFile[Doc] =
        DocRow.docFile(spec(), defaultRec(), Doc.Doc, { doc = "assets/player.keys.json", schema = "assets/keys.schema.json" })

    /// コード側の既定（assets/player.keys.json と同じ割り当てから出発する）。
    pub def defaults(): Doc = Doc.Doc(defaultRec())

    def defaultRec(): Rec =
        { forward = Key.W :: Key.Up :: Nil, back = Key.S :: Key.Down :: Nil, left = Key.A :: Nil, right = Key.D :: Nil,
          turnLeft = Key.Q :: Key.Left :: Nil, turnRight = Key.E :: Key.Right :: Nil }

    /// 欄の宣言（schema の並びもこの順）。
    def spec(): DocSpec.Spec[Rec] =
        DocSpec.make("keys", List#{
            DocField.keyList("forward", r -> r#forward, (v, r) -> { forward = v | r }) |> DocField.label("前へ歩く"),
            DocField.keyList("back", r -> r#back, (v, r) -> { back = v | r }) |> DocField.label("後ろへ歩く"),
            DocField.keyList("left", r -> r#left, (v, r) -> { left = v | r }) |> DocField.label("左へ歩く"),
            DocField.keyList("right", r -> r#right, (v, r) -> { right = v | r }) |> DocField.label("右へ歩く"),
            DocField.keyList("turnLeft", r -> r#turnLeft, (v, r) -> { turnLeft = v | r }) |> DocField.label("カメラを左へ回す"),
            DocField.keyList("turnRight", r -> r#turnRight, (v, r) -> { turnRight = v | r }) |> DocField.label("カメラを右へ回す")
        })
}
