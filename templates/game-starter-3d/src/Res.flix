// Res — 描く元の束: Doc と、Doc・コードから作る物（広場の形と当たり・主人公の部品・後がけ）。読むだけで、Doc の読み直しの時だけ替わる。
// Res は World を使わない（使う向きは World → Res だけ。lint/rules.flix の module-cycle）。
mod Res {

    use fge::PostStack

    /// 起動時と描き出しが同じ形で読む Doc の束（Controls.loadDocs）。
    pub type alias Docs = {
        game = GameDoc.Doc,
        keys = KeysDoc.Doc,
        look = LookDoc.Doc,
        walk = WalkDoc.Doc,
        places = PlacesDoc.Doc,
        hero = List[Hero.Part]
    }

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

    /// Doc の束から描く元を組む。
    pub def build(docs: Docs): Res =
        { game = docs#game, keys = docs#keys, look = docs#look, walk = docs#walk, places = docs#places,
          level = Level.build(), hero = docs#hero, post = LookDoc.postOf(docs#look) }

    pub def walkOf(res: Res): WalkDoc.Rec = WalkDoc.rec(res#walk)

    // ── Doc の差し替え（保存即反映。Controls.docTable の reload） ──

    pub def withGame(game: GameDoc.Doc, res: Res): Res = { game = game | res }

    pub def withKeys(keys: KeysDoc.Doc, res: Res): Res = { keys = keys | res }

    pub def withLook(look: LookDoc.Doc, res: Res): Res = { look = look, post = LookDoc.postOf(look) | res }

    pub def withWalk(walk: WalkDoc.Doc, res: Res): Res = { walk = walk | res }

    pub def withPlaces(places: PlacesDoc.Doc, res: Res): Res = { places = places | res }
}
