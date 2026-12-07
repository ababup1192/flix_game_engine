// Controls — キーを軸へ写し、World.step で 1 歩進める（Controls.update は毎フレームの入口）。
// どのキーがどの操作かは KeysDoc（player.keys.json）が決める。Doc の読み込み（loadDocs）と、
// 保存即反映（watchFile）・F1 一括リロードの表は Res.docRows から作る。
mod Controls {

    use fge::{App, GameEngine, SortingLayer, Vec2}

    /// 毎フレームのシステム。表紙では Enter かクリックで遊びへ進む。終了の確認の窓が出ている間は Enter で終わる・Esc で戻る。
    /// Esc と Enter は OS の決まりに合わせた固定のキー（割り当ての Doc には載せない）。
    pub def update(frame: App.Frame, res: Res.Res, w: World.World): World.World =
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

    // ── Doc の読み込み ──

    /// 起動時と描き出しが同じ形で読む描く元（Res.docRows の全行を既定値の上に順に読む）。
    pub def loadDocs(): Res.Res \ Fs.FileRead = DocRow.loadAll(Res.docRows(), Res.defaults())
}
