mod Controls {

    use fge::{App, GameEngine}

    // WhyNot: Esc を割り当ての Doc に載せない。OS の決まりに合わせた固定のキー。
    // WhyNot: 決定とクリックをここで読まない。画面の UI（MenuView）が受けて World.press へ渡す。
    /// 毎フレームのシステム（入力を World.step へ渡す入口）。
    pub def update(frame: App.Frame, res: Res.Res, w: World.World): World.World =
        let asked = if (App.justPressed(GameEngine.Key.Escape, frame)) World.askQuit(w) else w;
        World.step(res, axisOf(frame, res#keys), frame#dt, asked)

    def axisOf(frame: App.Frame, keys: KeysDoc.Doc): World.Axis =
        let held = ks -> List.exists(k -> App.isDown(k, frame), ks);
        let axis = (negDown, posDown) ->
            (if (posDown) 1.0 else 0.0) - (if (negDown) 1.0 else 0.0);
        let k = KeysDoc.rec(keys);
        { x = axis(held(k#left), held(k#right)),
          y = axis(held(k#up), held(k#down)) }

    pub def loadDocs(): Res.Res \ Fs.FileRead = DocRow.loadAll(Res.docRows(), Res.defaults())
}
