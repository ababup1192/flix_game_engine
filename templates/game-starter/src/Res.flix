// Res — 描く元の束: Doc と、Doc から作る物（仕上げを掛けたドット絵・アトラス）。読むだけで、Doc の読み直しの時だけ替わる。
// Res は World を使わない（使う向きは World → Res だけ。lint/rules.flix の module-cycle）。
mod Res {

    use fge::{PxSpriteAtlas, PxSpriteDoc, ShaderDoc}

    /// 起動時と描き出しが同じ形で読む Doc の束（Controls.loadDocs）。
    pub type alias Docs = {
        game = GameDoc.Doc,
        keys = KeysDoc.Doc,
        theme = ThemeDoc.Doc,
        sprites = PxSpriteDoc.Doc,
        shader = ShaderDoc.Spec
    }

    /// 描く元の束。
    pub type alias Res = {
        game = GameDoc.Doc,
        keys = KeysDoc.Doc,
        theme = ThemeDoc.Doc,
        sprites = PxSpriteDoc.Doc,
        // ドット絵を 1 枚にまとめたアトラスと、その画素から導いた鍵（bakeAtlas）。
        atlas = PxSpriteAtlas.Baked,
        atlasKey = String,
        shader = ShaderDoc.Spec
    }

    /// Doc の束から描く元を組む（アトラスもここで作る）。
    pub def build(docs: Docs): Res =
        let (baked, key) = bakeAtlas(docs#theme, docs#sprites);
        { game = docs#game, keys = docs#keys, theme = docs#theme, sprites = docs#sprites, atlas = baked, atlasKey = key, shader = docs#shader }

    pub def spritePath(): String = "assets/mygame.sprite.json"

    pub def shaderPath(): String = "assets/mygame.shader.json"

    /// GPU に登録するアトラスの論理名（View の drawQuad と Game.app の withSpriteAtlases がこの名前で待ち合わせる）。
    pub def atlasName(): String = "px"

    /// GPU と描き出しへ渡すアトラスの一覧。
    pub def atlases(res: Res): List[{ texture = String, key = String, baked = PxSpriteAtlas.Baked }] =
        { texture = atlasName(), key = res#atlasKey, baked = res#atlas } :: Nil

    /// ドット絵を 1 枚のアトラスにまとめ、GPU キャッシュ用の鍵と対で返す。
    ///
    /// **なぜまとめるか**: 画面に出すとき 1 コマ = 1 クアッドで貼れる（PxSprite.drawQuad）。
    /// まとめずに描く PxSprite.draw は 1 コマを画素ぶんの四角に開くので、マス目や群れを出した瞬間に組む数の桁が変わる。
    ///
    /// **なぜ鍵に画素のハッシュを混ぜるか**: 絵が変わったとき鍵が同じままだと GPU に古いテクスチャが残って画面が更新されない。
    def bakeAtlas(theme: ThemeDoc.Doc, sprites: PxSpriteDoc.Doc): (PxSpriteAtlas.Baked, String) =
        let baked = PxSpriteAtlas.bake(sprites, key -> ThemeDoc.colorOf(theme, key));
        let h = baked#pixels |> Vector.foldLeft((acc, px) -> acc * 31 + px, 17);
        (baked, "${atlasName()}:${Int32.toString(baked#side)}:${Int32.toString(h)}")

    // ── Doc の差し替え（保存即反映。Controls.docTable の reload） ──

    pub def withGame(game: GameDoc.Doc, res: Res): Res = { game = game | res }

    pub def withKeys(keys: KeysDoc.Doc, res: Res): Res = { keys = keys | res }

    /// 絵の色は legend の意味色キーをテーマで解いて作るので、色を変えたらアトラスも作り直す。
    pub def withTheme(theme: ThemeDoc.Doc, res: Res): Res = withBaked(theme, res#sprites, res)

    pub def withSprites(sprites: PxSpriteDoc.Doc, res: Res): Res = withBaked(res#theme, sprites, res)

    pub def withShader(shader: ShaderDoc.Spec, res: Res): Res = { shader = shader | res }

    /// WhyNot: 位置や時刻の更新ではここを通らない（作り直すのは Doc を読み直した時だけ）。
    def withBaked(theme: ThemeDoc.Doc, sprites: PxSpriteDoc.Doc, res: Res): Res =
        let (baked, key) = bakeAtlas(theme, sprites);
        { theme = theme, sprites = sprites, atlas = baked, atlasKey = key | res }
}
