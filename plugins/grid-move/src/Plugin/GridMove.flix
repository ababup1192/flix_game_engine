// Plugin.GridMove — 升から升へ 1 歩ずつ進む移動と箱押し。純粋な関数と record（World も Doc も引かない）。
// 升は Grid.Cell で受け渡す。歩く間の位置は posOf が 2 つの升の中心をなめらかにつなぐ（絵を動かすのは呼び手）。
//
// 例:
//   World の欄に mover = GridMove.init({ x = 2, y = 3 })（箱押しなら boxes = List[Grid.Cell] も）
//   step:     let m1 = GridMove.advance(dt, Doc の stepSeconds, w#mover);
//             let m2 = match 押した向き { case Some(dir) => GridMove.tryStep(World.canEnter(level), dir, m1) case None => m1 };
//             箱押しは (m2, boxes2, pushed) = GridMove.push(solid, w#boxes, dir, m1)（pushed の before・after で箱の絵を遅れて動かす）
//   View:     GridMove.posOf(tileSize, Curve.Ease.…, w#mover) の位置へ絵を置く。歩き終わり（isMoving が false）で到着の判定
pub mod Plugin.GridMove {

    use fge::{Curve, Dir4, Grid, Vec2}

    /// cell は目的の升（歩き始めた瞬間に先へ進む）・prev は出発の升・progress は 0 から 1（1 で着いた）。
    pub type alias Mover = { cell = Grid.Cell, prev = Grid.Cell, dir = Dir4.Dir4, progress = Float64, moving = Bool }

    /// 押した箱の前後の升（呼び手が箱の絵を少し遅れて動かすのに使う）。
    pub type alias Pushed = { before = Grid.Cell, after = Grid.Cell }

    /// cell に立って止まっている（向きは下）。
    pub def init(cell: Grid.Cell): Mover =
        { cell = cell, prev = cell, dir = Dir4.Dir4.Down, progress = 1.0, moving = false }

    /// 歩いている途中か。
    pub def isMoving(m: Mover): Bool = m#moving

    /// 止まっている時だけ dir へ 1 歩始める。入れない升なら向きだけ変える。
    pub def tryStep(canEnter: Grid.Cell -> Bool, dir: Dir4.Dir4, m: Mover): Mover =
        if (m#moving) m
        else {
            let target = Grid.neighborOf(m#cell, dir);
            if (canEnter(target)) { cell = target, prev = m#cell, dir = dir, progress = 0.0, moving = true | m }
            else { dir = dir | m }
        }

    /// 歩きを dt 秒進める（1 歩は stepSeconds 秒）。
    /// WhyNot: 1 歩を超えた余りは持ち越さない。次の 1 歩は呼び手が入力を見て改めて始めるので、余りを使うと 1 フレームで 2 升進めてしまう。
    pub def advance(dt: Float64, stepSeconds: Float64, m: Mover): Mover =
        if (not m#moving) m
        else {
            let p = m#progress + dt / stepSeconds;
            if (p >= 1.0) { progress = 1.0, moving = false | m } else { progress = p | m }
        }

    /// 絵を置く中心（歩く間は出発の升と目的の升の中心を ease でつなぐ）。
    pub def posOf(tileSize: Float64, ease: Curve.Ease, m: Mover): Vec2.Vec2 =
        Vec2.lerp(Grid.cellCenterOf(tileSize, m#prev), Grid.cellCenterOf(tileSize, m#cell), Curve.ease(ease, m#progress))

    /// WhyNot: == と Set を使わない。Grid.Cell は record の別名で Eq・Order を持たず、箱の集まりは List になる。
    def isSame(a: Grid.Cell, b: Grid.Cell): Bool = a#x == b#x and a#y == b#y

    /// 箱の集まりに c があるか。
    pub def hasCell(c: Grid.Cell, cells: List[Grid.Cell]): Bool = List.exists(x -> isSame(x, c), cells)

    /// 箱押し。前の升に箱があり、その先が空いていれば箱を 1 升動かして 1 歩進む。
    /// 押せない時（先が壁か別の箱）は向きだけ変える。箱が無ければ solid でない升へ普通に歩く。
    pub def push(solid: Grid.Cell -> Bool, boxes: List[Grid.Cell], dir: Dir4.Dir4, m: Mover): (Mover, List[Grid.Cell], Option[Pushed]) =
        if (m#moving) (m, boxes, None)
        else {
            let target = Grid.neighborOf(m#cell, dir);
            let beyond = Grid.neighborOf(target, dir);
            if (not hasCell(target, boxes)) (tryStep(c -> not solid(c), dir, m), boxes, None)
            else if (solid(beyond) or hasCell(beyond, boxes)) ({ dir = dir | m }, boxes, None)
            else (tryStep(_ -> true, dir, m), beyond :: List.filter(c -> not isSame(c, target), boxes), Some({ before = target, after = beyond }))
        }
}
