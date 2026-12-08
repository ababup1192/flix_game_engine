mod Controls {

    use fge::{App, Clock, GameEngine, SortingLayer, Vec2}
    use Plugin.Conversation
    use Plugin.SaveSlots
    use World.Screen

    /// 字送りの速さ（1 秒あたりの字数）。
    def cps(): Float64 = 40.0

    /// 毎フレームのシステム。入力は前面の画面（履歴・セーブ）から順に取り合い、食われたら会話へ渡さない。
    pub def update(frame: App.Frame, res: Res.Res, w: World.World): World.World =
        let pressed = key -> App.justPressed(key, frame);
        let now = Clock.after(frame#dt, w#now);
        let w0 = if (w#begun) { t = w#t + frame#dt, now = now | w } else World.begin(res, { t = w#t + frame#dt, now = now | w });
        let tapped = if (frame#mouseClicked) tapAt(res, frame#cursor, w0) else None;
        let confirmed = pressed(GameEngine.Key.Enter) or pressed(GameEngine.Key.Space) or tapped == Some(View.Press.Advance);
        let input = { key = if (pressed(GameEngine.Key.Up)) Conversation.Key.Up else if (pressed(GameEngine.Key.Down)) Conversation.Key.Down
                            else if (confirmed) Conversation.Key.Confirm else Conversation.Key.Nothing,
                      point = None,
                      pick = match tapped { case Some(View.Press.Option(i)) => Some(i) case _ => None } };
        let w1 = shortcuts(res, pressed, w0);
        let (w2, consumed) = match w1#screen {
            case Screen.Talk => Conversation.interact(res#dialogue, w1#now, World.hooks(), input, w1)
            case Screen.Log  => (if (pressed(GameEngine.Key.Escape)) { screen = Screen.Talk | w1 } else w1, Conversation.Consumed.Taken)
            case Screen.Saves(cursor) => (savesKeys(res, pressed, cursor, w1), Conversation.Consumed.Taken)
        };
        let w3 = if (consumed == Conversation.Consumed.Ignored and pressed(GameEngine.Key.Backspace)) World.rollback(res, w2) else w2;
        let w4 = Conversation.tick(res#dialogue, cps(), frame#dt, w3#now, World.hooks(), w3);
        ScreenFx.tick(frame#dt, w4)

    /// どの画面でも効くキー: Tab = 履歴・F2 = セーブの画面・F5 = クイックセーブ・F9 = クイックロード。
    def shortcuts(res: Res.Res, pressed: GameEngine.Key -> Bool, w: World.World): World.World =
        if (pressed(GameEngine.Key.Tab)) { screen = if (w#screen == Screen.Log) Screen.Talk else Screen.Log | w }
        else if (pressed(GameEngine.Key.F2)) { screen = if (w#screen == Screen.Talk) Screen.Saves(0) else Screen.Talk | w }
        else if (pressed(GameEngine.Key.F5)) World.quickSave(w)
        else if (pressed(GameEngine.Key.F9)) World.loadFrom(res, SaveSlots.quickSlot(), w)
        else w

    /// セーブの画面: 上下で枠・左右でページ・Enter で保存（埋まっていれば Enter でもう 1 度が上書き・Esc でやめる）・L でロード・Esc で閉じる。
    def savesKeys(res: Res.Res, pressed: GameEngine.Key -> Bool, cursor: Int32, w: World.World): World.World =
        let cells = SaveSlots.view(w)#cells;
        let slotAt = List.nth(cursor, cells) |> Option.map(c -> c#slot);
        let go = c -> { screen = Screen.Saves(c) | w };
        if (Option.nonEmpty(SaveSlots.asking(w)))
            (if (pressed(GameEngine.Key.Enter)) SaveSlots.confirm(w) else if (pressed(GameEngine.Key.Escape)) SaveSlots.cancel(w) else w)
        else if (pressed(GameEngine.Key.Escape)) { screen = Screen.Talk | w }
        else if (pressed(GameEngine.Key.Up)) go(Int32.max(0, cursor - 1))
        else if (pressed(GameEngine.Key.Down)) go(Int32.min(List.length(cells) - 1, cursor + 1))
        else if (pressed(GameEngine.Key.Left)) { screen = Screen.Saves(0) | SaveSlots.prevPage(w) }
        else if (pressed(GameEngine.Key.Right)) { screen = Screen.Saves(0) | SaveSlots.nextPage(w) }
        else if (pressed(GameEngine.Key.Enter)) Option.map(slot -> World.saveTo(slot, w), slotAt) |> Option.getWithDefault(w)
        else if (pressed(GameEngine.Key.L)) Option.map(slot -> World.loadFrom(res, slot, w), slotAt) |> Option.getWithDefault(w)
        else w

    // WhyNot: 当たりを別に持たない。絵と同じ木（View.layers）から描く順の手前を選ぶ。
    pub def tapAt(res: Res.Res, cursor: Vec2.Vec2, w: World.World): Option[View.Press] =
        let ctx = App.pickCtx({ x = World.width(), y = World.height() });
        SortingLayer.pickFrom(cursor, View.layers(ctx, View.inputOf(res, w)))

    pub def loadDocs(): Res.Res \ Fs.FileRead =
        { slots = SaveSlots.loadAll(SaveSlots.codec(), 6, 3) | DocRow.loadAll(Res.docRows(), Res.defaults()) }
}
