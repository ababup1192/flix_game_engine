mod Controls {

    use fge::{App, Clock, GameEngine, SortingLayer, Vec2}
    use Plugin.Conversation

    /// 字送りの速さ（1 秒あたりの字数）。
    def cps(): Float64 = 40.0

    /// 毎フレームのシステム。入力は上の層（履歴の窓）から順に取り合い、食われたら下へ渡さない。
    pub def update(frame: App.Frame, res: Res.Res, w: World.World): World.World =
        let pressed = key -> App.justPressed(key, frame);
        let now = Clock.after(frame#dt, w#now);
        let w0 = if (w#begun) { t = w#t + frame#dt, now = now | w } else World.begin(res, { t = w#t + frame#dt, now = now | w });
        let tapped = if (frame#mouseClicked) tapAt(res, frame#cursor, w0) else None;
        let confirmed = pressed(GameEngine.Key.Enter) or pressed(GameEngine.Key.Space) or tapped == Some(View.Press.Advance);
        let input = { key = if (pressed(GameEngine.Key.Up)) Conversation.Key.Up else if (pressed(GameEngine.Key.Down)) Conversation.Key.Down
                            else if (confirmed) Conversation.Key.Confirm else Conversation.Key.Nothing,
                      pick = match tapped { case Some(View.Press.Option(i)) => Some(i) case _ => None } };
        let w1 = if (pressed(GameEngine.Key.Tab)) { backlogOpen = not w0#backlogOpen | w0 } else w0;
        let (w2, consumed) =
            if (w1#backlogOpen) (if (pressed(GameEngine.Key.Escape)) { backlogOpen = false | w1 } else w1, Conversation.Consumed.Taken)
            else Conversation.interact(res#dialogue, w1#now, World.hooks(), input, w1);
        let w3 = if (consumed == Conversation.Consumed.Ignored and pressed(GameEngine.Key.Backspace)) World.rollback(res, w2) else w2;
        let w4 = Conversation.tick(res#dialogue, cps(), frame#dt, w3#now, World.hooks(), w3);
        ScreenFx.tick(frame#dt, w4) |> World.syncLog

    // WhyNot: 当たりを別に持たない。絵と同じ木（View.layers）から描く順の手前を選ぶ。
    pub def tapAt(res: Res.Res, cursor: Vec2.Vec2, w: World.World): Option[View.Press] =
        let ctx = App.pickCtx({ x = World.width(), y = World.height() });
        SortingLayer.pickFrom(cursor, View.layers(ctx, View.inputOf(res, w)))

    pub def loadDocs(): Res.Res \ Fs.FileRead = DocRow.loadAll(Res.docRows(), Res.defaults())
}
