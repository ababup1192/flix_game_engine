// WhyNot: Res から World を使わない。使う向きは World → Res だけ（lint/rules.flix の module-cycle が止める）。
mod Res {

    use fge::PostStack

    // WhyNot: level・hero・post を毎コマ組み直さない。広場の多角形と主人公の部品は 1 度だけ読み、後がけは look を読み直した時だけ作る。
    /// 描く元の束。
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

    // WhyNot: hero を Doc の表で読まない。起動時に 1 度だけ読む部品なので引数で受ける。
    pub def defaults(hero: List[Hero.Part]): Res = withLevel(hero, Level.build())

    pub def withLevel(hero: List[Hero.Part], level: Level.Built): Res =
        { game = GameDoc.defaults(), keys = KeysDoc.defaults(), look = LookDoc.defaults(), walk = WalkDoc.defaults(),
          places = PlacesDoc.defaults(), level = level, hero = hero, post = LookDoc.postOf(LookDoc.defaults()) }

    // WhyNot: docId を別に付けない。project.json の editor.resources[] の id と同じにする。
    /// Doc の表。起動時の読み込み・保存即反映・F1・Studio の「表示中」・schema の照らしは、どれもこの 1 枚から作る。
    pub def docRows(): List[DocRow.DocRow[Res]] = List#{
        DocRow.docFileRow("game", GameDoc.file(), (d, r) -> { game = d | r }),
        DocRow.docFileRow("keys", KeysDoc.file(), (d, r) -> { keys = d | r }),
        DocRow.docFileRow("look", LookDoc.file(), withLook),
        DocRow.docFileRow("walk", WalkDoc.file(), (d, r) -> { walk = d | r }),
        DocRow.docRow("places", PlacesDoc.path(), PlacesDoc.load, (d, r) -> { places = d | r })
    }

    pub def walkOf(res: Res): WalkDoc.Rec = WalkDoc.rec(res#walk)

    // WhyNot: look だけ差し替えて済ませない。後がけ（post）は look から作るので作り直す。
    def withLook(look: LookDoc.Doc, res: Res): Res = { look = look, post = LookDoc.postOf(look) | res }
}
