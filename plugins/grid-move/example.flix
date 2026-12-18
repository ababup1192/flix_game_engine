// 初期位置を GridMove.init に渡す。毎フレーム方向入力と経過秒を渡し、返った状態を次に使う。
mod GridMoveExample {
    use Plugin.GridMove
    use fge::{Grid, Dir4}

    pub def walk(m: GridMove.Mover, input: Option[Dir4.Dir4], canEnter: Grid.Cell -> Bool, dt: Float64): GridMove.Mover =
        let next = match input {
            case None => m
            case Some(dir) => GridMove.tryStep(canEnter, dir, m)
        };
        GridMove.advance(dt, 0.2, next)
}
