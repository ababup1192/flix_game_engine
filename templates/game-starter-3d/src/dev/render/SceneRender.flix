// SceneRender — ゲーム画面を画面なしで PNG に描き出す（見る 1 枚・比べる全場面）。描き方はエンジンの ShotOut。
// 実行: make render SHOT=main → debug/main.png（見る 1 枚。GPU で実機と同じ道で塗る・GPU が無ければ CPU）
//       make render-all → build/shots/main.png（比べる全場面。CPU（SoftRaster）で決定的に描く）
// 場面の名前と World は Shots（Game.app の withShots）、絵は Game.app の view・HUD・後がけ（res#post）から取る。
mod SceneRender {
    use fge::{Color, HeadlessLoad, Resources, ShotOut}

    pub def one(): Unit \ IO = ShotOut.oneMain(spec())

    pub def all(): Unit \ IO = ShotOut.allMain(spec())

    /// 生成した PNG のパス列を返す — 走行中のゲームへの POST /render（Main の App.onRenderRequest）もこれを呼ぶ。
    pub def allShots(): List[String] \ IO = ShotOut.writeAll(spec())

    // WhyNot: 地の色を project.json の clearColor（空色）にしない — 3D の場面が全面を覆うので画素は同じだが、PNG の鍵が変わり全場面を描き直す。
    def spec(): ShotOut.Spec[Resources.With[Res.Res, World.World]] =
        { loadApp = () -> Game.app(HeadlessLoad.handle(Controls.loadDocs)), scale = 2, cfg = c -> { background = Color.rgb(0.0, 0.0, 0.0) | c } }
}
