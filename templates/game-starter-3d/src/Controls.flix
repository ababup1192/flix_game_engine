// Controls — キーとマウスを入力へ写し、World.step で 1 歩進める（Controls.update は毎フレームの入口）。
// どのキーがどの操作かは KeysDoc（player.keys.json）が決める。Doc の読み込み（loadDocs）と、
// 保存即反映（watchFile）・F1 一括リロードの表は Res.docRows から作る。
mod Controls {

    use fge::{App, GameEngine, LoadProgress, SortingLayer, Vec2}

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

    // ── Doc の読み込み ──

    /// 起動時と描き出しが同じ形で読む描く元（Res.docRows の全行を既定値の上に順に読む。hero は表に載せず既定値の引数）。
    pub def loadDocs(): Res.Res \ Fs.FileRead + IO + LoadProgress =
        DocRow.loadAll(Res.docRows(), Res.defaults(Hero.loadOrBug()))
}
