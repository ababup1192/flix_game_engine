// Res — 描く元の束: Doc と、Doc・コードから作る物（広場の形と当たり・主人公の部品・後がけ）。読むだけで、Doc の読み直しの時だけ替わる。
// Res は World を使わない（使う向きは World → Res だけ。lint/rules.flix の module-cycle）。
mod Res {

    use fge::PostStack

    /// 描く元の束。level・hero・post は毎コマ組み直さない（広場の多角形と主人公の部品は 1 度だけ読む・後がけは look を読み直した時だけ）。
    pub type alias Res = {
        game = GameDoc.Doc,
        keys = KeysDoc.Doc,
        look = LookDoc.Doc,
        walk = WalkDoc.Doc,
        places = PlacesDoc.Doc,
        level = Level.Built,
        hero = List[Hero.Part],
        post = PostStack.Stack
    }

    /// Doc が 1 つも読めない時の描く元（テストもこれを使う）。hero は Doc でなく起動時に 1 度だけ読む部品なので引数で受ける。
    pub def defaults(hero: List[Hero.Part]): Res =
        { game = GameDoc.defaults(), keys = KeysDoc.defaults(), look = LookDoc.defaults(), walk = WalkDoc.defaults(),
          places = PlacesDoc.defaults(), level = Level.build(), hero = hero, post = LookDoc.postOf(LookDoc.defaults()) }

    /// Doc の表。起動時の読み込み・保存即反映・F1・Studio の「表示中」・schema の照らしは、どれもこの 1 枚から作る。
    /// docId は project.json の editor.resources[] の id。起動時は上から順に 1 回ずつ読む。
    /// Doc を足すときは、Res の欄・defaults の値・ここの 1 行を足す。
    pub def docRows(): List[DocRow.DocRow[Res]] = List#{
        DocRow.docFileRow("game", GameDoc.file(), (d, r) -> { game = d | r }),
        DocRow.docFileRow("keys", KeysDoc.file(), (d, r) -> { keys = d | r }),
        DocRow.docFileRow("look", LookDoc.file(), withLook),
        DocRow.docFileRow("walk", WalkDoc.file(), (d, r) -> { walk = d | r }),
        DocRow.docRow("places", PlacesDoc.path(), PlacesDoc.load, (d, r) -> { places = d | r })
    }

    pub def walkOf(res: Res): WalkDoc.Rec = WalkDoc.rec(res#walk)

    /// 後がけ（post）は look から作るので、look を差し替えたら作り直す。
    def withLook(look: LookDoc.Doc, res: Res): Res = { look = look, post = LookDoc.postOf(look) | res }
}
