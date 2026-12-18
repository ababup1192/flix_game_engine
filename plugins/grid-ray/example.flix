// 攻撃予測で使う。壁と盤外を blocked で除き、最初の標的までのマスを表示する。
mod GridRayExample {
    use Plugin.GridRay
    use fge::{Grid, Dir4}

    pub def aim(start: Grid.Cell, dir: Dir4.Dir4, reach: Int32, blocked: Grid.Cell -> Bool, target: Grid.Cell -> Bool): List[Grid.Cell] =
        let ray = GridRay.trace(start, dir, reach, c ->
            if (blocked(c)) GridRay.Step.Block
            else if (target(c)) GridRay.Step.Stop
            else GridRay.Step.Pass);
        ray#cells
}
