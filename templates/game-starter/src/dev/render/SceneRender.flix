mod SceneRender {
    use fge::{Resources, ShotOut}

    pub def one(): Unit \ IO = ShotOut.oneMain(spec())

    pub def all(): Unit \ IO = ShotOut.allMain(spec())

    /// 生成した PNG のパス列を返す（POST /render もこれを呼ぶ）。
    pub def allShots(): List[String] \ IO = ShotOut.writeAll(spec())

    def spec(): ShotOut.Spec[Resources.With[Res.Res, World.World]] =
        // WhyNot: 面の縁をならさない。8×8 のドット絵を整数倍で置く画面で、ならすと sprite.json の legend に無い中間色が縁に湧く。字は読めないと困るので既定のまま。
        { loadApp = () -> Game.app(Controls.loadDocs()), scale = 2, cfg = c -> { shapeAntialias = false | c } }
}
