// Controls — キーとマウスを入力へ写し、World.step で 1 歩進める（Controls.update は毎フレームの入口）。
// どのキーがどの操作かは KeysDoc（player.keys.json）が決める。Doc の読み込み（loadDocs）と、
// 保存即反映（watchFile）・F1 一括リロードの読み直しもここに置く。
mod Controls {

    use fge::{App, DocTable, GameEngine, LoadProgress, Resources, SortingLayer, Vec2}

    /// 毎フレームのシステム。表紙では Enter かクリックで遊びへ進む（クリックはマウスも取り込む）。
    /// 取り込み中の Esc は放すだけ・放している間の Esc は終了の確認を出す。確認の窓が出ている間は Enter で終わる・Esc で戻る。
    /// Esc と Enter は OS の決まりに合わせた固定のキー（割り当ての Doc には載せない）。
    pub def update(frame: App.Frame, res: Res.Res, w: World.World): World.World =
        let pressed = key -> App.justPressed(key, frame);
        let w1 =
            if (World.isAskingQuit(w))
                (if (pressed(GameEngine.Key.Enter)) World.answerQuit(true, w)
                 else if (pressed(GameEngine.Key.Escape)) World.answerQuit(false, w)
                 else w)
            else if (pressed(GameEngine.Key.Escape) and World.isCaptured(w)) World.releaseMouse(w)
            else if (pressed(GameEngine.Key.Escape)) World.askQuit(w)
            else if (pressed(GameEngine.Key.Enter) or frame#mouseClicked) World.begin(res, w)
            else w;
        let w2 = if (frame#mouseClicked) tapAt(res, frame#cursor, w1) else w1;
        let next = World.step(res, inputOf(frame, res#keys, World.wantsMouseCapture(w2)), frame#dt, w2);
        // WhyNot: 取り込みを World.step の前に始めない — クリックしたコマの mouseDelta は取り込む前に自由に動いた量で、視点が跳ねる。
        if (frame#mouseClicked and not World.isAskingQuit(w) and not World.isAskingQuit(w1)) World.captureMouse(next) else next

    /// このフレームのキーとマウスを入力へ（逆向きが同時なら打ち消して 0）。マウスは取り込み中だけ見る。
    def inputOf(frame: App.Frame, keys: KeysDoc.Doc, captured: Bool): World.Input =
        let held = ks -> List.exists(k -> App.isDown(k, frame), ks);
        let axis = (negDown, posDown) ->
            (if (posDown) 1.0 else 0.0) - (if (negDown) 1.0 else 0.0);
        let k = KeysDoc.rec(keys);
        { forward = axis(held(k#back), held(k#forward)),
          strafe = axis(held(k#left), held(k#right)),
          turn = axis(held(k#turnLeft), held(k#turnRight)),
          look = if (captured) frame#mouseDelta else Vec2.zero() }

    /// cursor を押した。押した物は絵と同じ木（View.hudLayers）から描く順の手前で選ぶ —— 窓の奥には届かない。
    pub def tapAt(res: Res.Res, cursor: Vec2.Vec2, w: World.World): World.World =
        let ctx = App.pickCtx({ x = World.width(), y = World.height() });
        match SortingLayer.pickFrom(cursor, View.hudLayers(ctx, View.inputOf(res, w))) {
            case Some(World.Press.QuitYes) => World.answerQuit(true, w)
            case Some(World.Press.QuitNo)  => World.answerQuit(false, w)
            case None                      => w
        }

    // ── Doc の読み込み・読み直し（watchFile / F1） ──

    /// 起動時と描き出しが同じ形で読む Doc の束。
    pub def loadDocs(): Res.Docs \ Fs.FileRead + IO + LoadProgress =
        { game = GameDoc.loadOr(GameDoc.path()), keys = KeysDoc.loadOr(KeysDoc.path()), look = LookDoc.loadOr(LookDoc.path()),
          walk = WalkDoc.loadOr(WalkDoc.path()), places = PlacesDoc.load(PlacesDoc.path()), hero = Hero.loadOrBug() }

    /// Doc の一覧表(DocTable)。watchFile・F1 の一括リロード・Studio へ名乗る「表示中」の 3 つは、どれもこの 1 枚から導出する。
    /// docId は project.json の editor.resources[] の id と同じ物。
    /// Doc を足すときは Res に欄と with* を足し、ここに Resources.reloadRow を 1 行足す。
    /// 読み直しで替わるのは Res だけで、World に収め直す物が無いので settle は (_, w) -> w。
    pub def docTable(): List[DocTable.Entry[Resources.With[Res.Res, World.World]]] =
        let unchanged = (_, w) -> w;
        Resources.reloadRow("game", GameDoc.path(), res -> Res.withGame(GameDoc.loadOr(GameDoc.path()), res), unchanged)
            :: Resources.reloadRow("keys", KeysDoc.path(), res -> Res.withKeys(KeysDoc.loadOr(KeysDoc.path()), res), unchanged)
            :: Resources.reloadRow("look", LookDoc.path(), res -> Res.withLook(LookDoc.loadOr(LookDoc.path()), res), unchanged)
            :: Resources.reloadRow("walk", WalkDoc.path(), res -> Res.withWalk(WalkDoc.loadOr(WalkDoc.path()), res), unchanged)
            :: Resources.reloadRow("places", PlacesDoc.path(), res -> Res.withPlaces(PlacesDoc.load(PlacesDoc.path()), res), unchanged)
            :: Nil
}
