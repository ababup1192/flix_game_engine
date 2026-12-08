// WhyNot: Res から World を使わない。使う向きは World → Res だけ（lint/rules.flix の module-cycle が止める）。
mod Res {

    use fge::{PxSpriteAtlas, PxSpriteDoc, ShaderDoc, ShaderJson, Yarn}
    use Plugin.SaveSlots

    /// 描く元の束。
    pub type alias Res = {
        game = GameDoc.Doc,
        keys = KeysDoc.Doc,
        theme = ThemeDoc.Doc,
        sprites = PxSpriteDoc.Doc,
        atlas = PxSpriteAtlas.Baked,
        atlasKey = String,
        shader = ShaderDoc.Spec,
        figure = ShaderDoc.Spec,
        elder = ShaderDoc.Spec,
        clerk = ShaderDoc.Spec,
        traveler = ShaderDoc.Spec,
        dialogue = Yarn.Program,
        slots = SaveSlots.State
    }

    pub def defaults(): Res =
        let (baked, key) = bakeAtlas(ThemeDoc.defaults(), PxSpriteDoc.empty());
        { game = GameDoc.defaults(), keys = KeysDoc.defaults(), theme = ThemeDoc.defaults(), sprites = PxSpriteDoc.empty(),
          atlas = baked, atlasKey = key, shader = ShaderDoc.demoSurface(), figure = ShaderDoc.demoSurface(), elder = ShaderDoc.demoSurface(), clerk = ShaderDoc.demoSurface(), traveler = ShaderDoc.demoSurface(), dialogue = Yarn.empty(),
          slots = SaveSlots.empty(6, 3) }

    // WhyNot: docId を別に付けない。project.json の editor.resources[] の id と同じにする。
    // WhyNot: sprite の行を theme より前へ動かさない。元が全部そろう行（sprite）を最後に置き、重いアトラスの作り直しを 1 回で済ませる。
    /// Doc の表。起動時の読み込み・保存即反映・F1・Studio の「表示中」・schema の照らしは、どれもこの 1 枚から作る。
    pub def docRows(): List[DocRow.DocRow[Res]] = List#{
        DocRow.docFileRow("game", GameDoc.file(), (d, r) -> { game = d | r }),
        DocRow.docFileRow("keys", KeysDoc.file(), (d, r) -> { keys = d | r }),
        DocRow.docFileRow("theme", ThemeDoc.file(), withTheme),
        DocRow.docRow("sprite", spritePath(), PxSpriteDoc.load, withSprites),
        DocRow.docRow("shader", shaderPath(), p -> ShaderJson.loadOr(ShaderDoc.demoSurface(), p), (d, r) -> { shader = d | r }),
        DocRow.docRow("figure", "assets/dialogue_sample.figure.shader.json", p -> ShaderJson.loadOr(ShaderDoc.demoSurface(), p), (d, r) -> { figure = d | r }),
        DocRow.docRow("elder", "assets/dialogue_sample.elder.shader.json", p -> ShaderJson.loadOr(ShaderDoc.demoSurface(), p), (d, r) -> { elder = d | r }),
        DocRow.docRow("clerk", "assets/dialogue_sample.clerk.shader.json", p -> ShaderJson.loadOr(ShaderDoc.demoSurface(), p), (d, r) -> { clerk = d | r }),
        DocRow.docRow("traveler", "assets/dialogue_sample.traveler.shader.json", p -> ShaderJson.loadOr(ShaderDoc.demoSurface(), p), (d, r) -> { traveler = d | r }),
        DocRow.docRow("dialogue", "assets/talk/dialogue.json", p -> Yarn.loadOr(Yarn.empty(), p), (d, r) -> { dialogue = d | r })
    }

    def spritePath(): String = "assets/dialogue_sample.sprite.json"

    def shaderPath(): String = "assets/dialogue_sample.shader.json"

    pub def atlasName(): String = "px"

    pub def atlases(res: Res): List[{ texture = String, key = String, baked = PxSpriteAtlas.Baked }] =
        { texture = atlasName(), key = res#atlasKey, baked = res#atlas } :: Nil

    // WhyNot: まとめずに PxSprite.draw で描かない。1 コマを画素ぶんの四角に開くので、マス目や群れを出した瞬間に組む数の桁が変わる。
    // WhyNot: 鍵から画素のハッシュを外さない。絵が変わっても鍵が同じだと、GPU に古いテクスチャが残って画面が更新されない。
    def bakeAtlas(theme: ThemeDoc.Doc, sprites: PxSpriteDoc.Doc): (PxSpriteAtlas.Baked, String) =
        let baked = PxSpriteAtlas.bake(sprites, key -> ThemeDoc.colorOf(theme, key));
        let h = baked#pixels |> Vector.foldLeft((acc, px) -> acc * 31 + px, 17);
        (baked, "${atlasName()}:${Int32.toString(baked#side)}:${Int32.toString(h)}")

    // WhyNot: theme だけ差し替えて済ませない。絵の色は legend の意味色キーをテーマで解いて作るので、アトラスも作り直す。
    def withTheme(theme: ThemeDoc.Doc, res: Res): Res = withBaked(theme, res#sprites, res)

    pub def withSprites(sprites: PxSpriteDoc.Doc, res: Res): Res = withBaked(res#theme, sprites, res)

    // WhyNot: 位置や時刻の更新ではここを通らない（作り直すのは Doc を読み直した時だけ）。
    def withBaked(theme: ThemeDoc.Doc, sprites: PxSpriteDoc.Doc, res: Res): Res =
        let (baked, key) = bakeAtlas(theme, sprites);
        { theme = theme, sprites = sprites, atlas = baked, atlasKey = key | res }
}
