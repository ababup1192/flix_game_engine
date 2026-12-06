// SceneRender — ゲーム画面を画面なしで PNG に描き出す（見る 1 枚・比べる全場面）。描き方はエンジンの ShotOut。
// 実行: make render SHOT=main → debug/main.png（見る 1 枚。GPU で実機と同じ道で塗る・GPU が無ければ CPU）
//       make render-all → build/shots/main.png（比べる全場面。CPU（SoftRaster）で決定的に描く）
// 場面の名前と World は Shots（Game.app の withShots）、絵は Game.app の view と静的な層から取る。
mod SceneRender {
    use fge::{Resources, ShotOut}

    pub def one(): Unit \ IO = ShotOut.oneMain(spec())

    pub def all(): Unit \ IO = ShotOut.allMain(spec())

    /// 生成した PNG のパス列を返す — 走行中のゲームへの POST /render（Main の App.onRenderRequest）もこれを呼ぶ。
    pub def allShots(): List[String] \ IO = ShotOut.writeAll(spec())

    def spec(): ShotOut.Spec[Resources.With[Res.Res, World.World]] =
        // 面の縁はならさない — 8×8 のドット絵を整数倍で置く画面なので、ならすと
        // sprite.json の legend に無い中間色が縁に湧く。字は読めないと困るので既定のまま残す。
        { loadApp = () -> Game.app(Controls.loadDocs()), scale = 2, cfg = c -> { shapeAntialias = false | c } }
}
