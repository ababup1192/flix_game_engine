mod Controls {

    use fge::{App, GameEngine, SortingLayer, Vec2}

    // WhyNot: Esc と Enter を割り当ての Doc に載せない。OS の決まりに合わせた固定のキー。
    /// 毎フレームのシステム（入力を World.step へ渡す入口）。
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

    def axisOf(frame: App.Frame, keys: KeysDoc.Doc): World.Axis =
        let held = ks -> List.exists(k -> App.isDown(k, frame), ks);
        let axis = (negDown, posDown) ->
            (if (posDown) 1.0 else 0.0) - (if (negDown) 1.0 else 0.0);
        let k = KeysDoc.rec(keys);
        { x = axis(held(k#left), held(k#right)),
          y = axis(held(k#up), held(k#down)) }

    // WhyNot: 当たりを別に持たない。絵と同じ木（View.layers）から描く順の手前を選ぶので、窓の奥には届かない。
    pub def tapAt(res: Res.Res, cursor: Vec2.Vec2, w: World.World): World.World =
        let ctx = App.pickCtx({ x = World.width(), y = World.height() });
        match SortingLayer.pickFrom(cursor, View.layers(ctx, View.inputOf(res, w))) {
            case Some(World.Press.QuitYes) => World.answerQuit(true, w)
            case Some(World.Press.QuitNo)  => World.answerQuit(false, w)
            case None                      => w
        }

    pub def loadDocs(): Res.Res \ Fs.FileRead = DocRow.loadAll(Res.docRows(), Res.defaults())
}
