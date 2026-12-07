// Res — 描く元の束: Doc と、Doc から作る物（仕上げを掛けたドット絵・アトラス）。読むだけで、Doc の読み直しの時だけ替わる。
// Res は World を使わない（使う向きは World → Res だけ。lint/rules.flix の module-cycle）。
mod Res {

    use fge::{PxSpriteAtlas, PxSpriteDoc, ShaderDoc, ShaderJson}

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

    /// Doc が 1 つも読めない時の描く元（テストもこれを使う）。
    pub def defaults(): Res =
        let (baked, key) = bakeAtlas(ThemeDoc.defaults(), PxSpriteDoc.empty());
        { game = GameDoc.defaults(), keys = KeysDoc.defaults(), theme = ThemeDoc.defaults(), sprites = PxSpriteDoc.empty(),
          atlas = baked, atlasKey = key, shader = ShaderDoc.demoSurface() }

    /// Doc の表。起動時の読み込み・保存即反映・F1・Studio の「表示中」・schema の照らしは、どれもこの 1 枚から作る。
    /// docId は project.json の editor.resources[] の id。起動時は上から順に 1 回ずつ読む。
    /// Doc を足すときは、Res の欄・defaults の値・ここの 1 行を足す。
    /// アトラスを作り直す行（theme・sprite）は、元が全部そろう行（sprite）を最後に置く（重い作り直しを 1 回で済ませる）。
    pub def docRows(): List[DocRow.DocRow[Res]] = List#{
        DocRow.docFileRow("game", GameDoc.file(), (d, r) -> { game = d | r }),
        DocRow.docFileRow("keys", KeysDoc.file(), (d, r) -> { keys = d | r }),
        DocRow.docFileRow("theme", ThemeDoc.file(), withTheme),
        DocRow.docRow("sprite", spritePath(), PxSpriteDoc.load, withSprites),
        DocRow.docRow("shader", shaderPath(), p -> ShaderJson.loadOr(ShaderDoc.demoSurface(), p), (d, r) -> { shader = d | r })
    }

    def spritePath(): String = "assets/mygame.sprite.json"

    def shaderPath(): String = "assets/mygame.shader.json"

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

    // ── Doc の差し替え（保存即反映。docRows の set） ──

    /// 絵の色は legend の意味色キーをテーマで解いて作るので、色を変えたらアトラスも作り直す。
    def withTheme(theme: ThemeDoc.Doc, res: Res): Res = withBaked(theme, res#sprites, res)

    pub def withSprites(sprites: PxSpriteDoc.Doc, res: Res): Res = withBaked(res#theme, sprites, res)

    /// WhyNot: 位置や時刻の更新ではここを通らない（作り直すのは Doc を読み直した時だけ）。
    def withBaked(theme: ThemeDoc.Doc, sprites: PxSpriteDoc.Doc, res: Res): Res =
        let (baked, key) = bakeAtlas(theme, sprites);
        { theme = theme, sprites = sprites, atlas = baked, atlasKey = key | res }
}
