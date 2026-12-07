mod SceneRender {
    use fge::{Color, HeadlessLoad, Resources, ShotOut}

    pub def one(): Unit \ IO = ShotOut.oneMain(spec())

    pub def all(): Unit \ IO = ShotOut.allMain(spec())

    /// 生成した PNG のパス列を返す（POST /render もこれを呼ぶ）。
    pub def allShots(): List[String] \ IO = ShotOut.writeAll(spec())

    // WhyNot: 地の色を project.json の clearColor（空色）にしない — 3D の場面が全面を覆うので画素は同じだが、PNG の鍵が変わり全場面を描き直す。
    def spec(): ShotOut.Spec[Resources.With[Res.Res, World.World]] =
        { loadApp = () -> Game.app(HeadlessLoad.handle(Controls.loadDocs)), scale = 2, cfg = c -> { background = Color.rgb(0.0, 0.0, 0.0) | c } }
}
