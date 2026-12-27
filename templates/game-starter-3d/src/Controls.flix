mod Controls {

    use fge::{App, GameEngine, LoadProgress, Vec2}

    // WhyNot: Esc を割り当ての Doc に載せない。OS の決まりに合わせた固定のキー。
    // WhyNot: 決定をここで読まない。画面の UI（MenuView）が受けて World.press へ渡す。ここへ届くクリックは、部品の無い所を押した分だけ。
    /// 毎フレームのシステム（入力を World.step へ渡す入口）。
    pub def update(frame: App.Frame, res: Res.Res, w: World.World): World.World =
        let w1 =
            if (not App.justPressed(GameEngine.Key.Escape, frame)) w
            else if (World.isCaptured(w)) World.releaseMouse(w)
            else World.askQuit(w);
        let next = World.step(res, inputOf(frame, res#keys, World.wantsMouseCapture(w1)), frame#dt, w1);
        // WhyNot: 取り込みを World.step の前に始めない — クリックしたコマの mouseDelta は取り込む前に自由に動いた量で、視点が跳ねる。
        if (frame#mouseClicked and not World.isAskingQuit(w1)) World.captureMouse(next) else next

    def inputOf(frame: App.Frame, keys: KeysDoc.Doc, captured: Bool): World.Input =
        let held = ks -> List.exists(k -> App.isDown(k, frame), ks);
        let axis = (negDown, posDown) ->
            (if (posDown) 1.0 else 0.0) - (if (negDown) 1.0 else 0.0);
        let k = KeysDoc.rec(keys);
        { jump = List.exists(key -> App.justPressed(key, frame), k#jump), forward = axis(held(k#back), held(k#forward)),
          strafe = axis(held(k#left), held(k#right)),
          turn = axis(held(k#turnLeft), held(k#turnRight)),
          look = if (captured) frame#mouseDelta else Vec2.zero() }

    pub def loadDocs(): Res.Res \ Fs.FileRead + IO + LoadProgress =
        DocRow.loadAll(Res.docRows(), Res.defaults(Hero.loadOrBug()))
}
