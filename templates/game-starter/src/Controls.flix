// Controls — キーを軸へ写し、World.step で 1 歩進める（純粋）。
// どのキーがどの操作かは KeysDoc（player.keys.json）が決める。Doc の読み込み（loadDocs）と、
// 保存即反映（watchFile）・F1 一括リロードの読み直しもここに置く。
mod Controls {

    use fge::{App, DocTable, GameEngine, PxSpriteDoc, Resources, ShaderDoc, ShaderJson, SortingLayer, Vec2}

    /// 毎フレームのシステム。表紙では Enter かクリックで遊びへ進む。終了の確認の窓が出ている間は Enter で終わる・Esc で戻る。
    /// Esc と Enter は OS の決まりに合わせた固定のキー（割り当ての Doc には載せない）。
    pub def step(frame: App.Frame, res: Res.Res, w: World.World): World.World =
        let pressed = key -> App.justPressed(key, frame);
        let w1 =
            if (World.isAskingQuit(w))
                (if (pressed(GameEngine.Key.Enter)) World.answerQuit(true, w)
                 else if (pressed(GameEngine.Key.Escape)) World.answerQuit(false, w)
                 else w)
            else if (pressed(GameEngine.Key.Escape)) World.askQuit(w)
            else if (pressed(GameEngine.Key.Enter) or frame#mouseClicked) World.begin(w)
            else w;
        let w2 = if (frame#mouseClicked) tapAt(res, frame#cursor, w1) else w1;
        World.step(res, axisOf(frame, res#keys), frame#dt, w2)

    /// このフレームのキーを軸へ。操作ごとのキーの列のどれか 1 つでも押されていれば効き、逆向きが同時なら打ち消して 0。
    def axisOf(frame: App.Frame, keys: KeysDoc.Doc): World.Axis =
        let held = ks -> List.exists(k -> App.isDown(k, frame), ks);
        let axis = (negDown, posDown) ->
            (if (posDown) 1.0 else 0.0) - (if (negDown) 1.0 else 0.0);
        let k = KeysDoc.rec(keys);
        { x = axis(held(k#left), held(k#right)),
          y = axis(held(k#up), held(k#down)) }

    /// cursor を押した。押した物は絵と同じ木（View.layers）から描く順の手前で選ぶ —— 窓の奥には届かない。
    pub def tapAt(res: Res.Res, cursor: Vec2.Vec2, w: World.World): World.World =
        let ctx = App.pickCtx({ x = World.width(), y = World.height() });
        match SortingLayer.pickFrom(cursor, View.layers(ctx, View.inputOf(res, w))) {
            case Some(World.Press.QuitYes) => World.answerQuit(true, w)
            case Some(World.Press.QuitNo)  => World.answerQuit(false, w)
            case None                      => w
        }

    // ── Doc の読み込み・読み直し（watchFile / F1） ──

    /// 起動時と描き出しが同じ形で読む Doc の束。
    pub def loadDocs(): Res.Docs \ Fs.FileRead =
        { keys = KeysDoc.load(KeysDoc.path()), theme = ThemeDoc.load(ThemeDoc.path()),
          sprites = PxSpriteDoc.load(World.spritePath()), shader = loadShader() }

    /// 空の塗り。壊れていれば engine の見本の面にする（何も出ないより気付ける）。
    def loadShader(): ShaderDoc.Spec \ Fs.FileRead =
        ShaderJson.loadOr(ShaderDoc.demoSurface(), World.shaderPath())

    def reloadKeys(res: Res.Res): Res.Res \ Fs.FileRead =
        Res.withKeys(KeysDoc.load(KeysDoc.path()), res)

    /// テーマは色に加えて仕上げの強さも持つので、絵も読み直して掛け直す。
    def reloadTheme(res: Res.Res): Res.Res \ Fs.FileRead =
        Res.withTheme(ThemeDoc.load(ThemeDoc.path()), PxSpriteDoc.load(World.spritePath()), res)

    def reloadSprites(res: Res.Res): Res.Res \ Fs.FileRead =
        Res.withSprites(PxSpriteDoc.load(World.spritePath()), res)

    def reloadShader(res: Res.Res): Res.Res \ Fs.FileRead =
        Res.withShader(loadShader(), res)

    /// Doc の一覧表(DocTable)。watchFile・F1 の一括リロード・Studio へ名乗る「表示中」の 3 つは、どれもこの 1 枚から導出する。
    /// docId は project.json の editor.resources[] の id と同じ物。
    /// Doc を足すときは Res に欄と with* を足し、ここに Resources.reloadRow を 1 行足す。
    /// 読み直しで替わるのは Res だけで、World に収め直す物が無いので settle は (_, w) -> w。
    pub def docTable(): List[DocTable.Entry[Resources.With[Res.Res, World.World]]] =
        let unchanged = (_, w) -> w;
        Resources.reloadRow("keys",   KeysDoc.path(),     reloadKeys, unchanged)
            :: Resources.reloadRow("theme",  ThemeDoc.path(),    reloadTheme, unchanged)
            :: Resources.reloadRow("sprite", World.spritePath(), reloadSprites, unchanged)
            :: Resources.reloadRow("shader", World.shaderPath(), reloadShader, unchanged)
            :: Nil
}
