// Plugin.GridPick — 升の選択カーソル・動ける範囲・経路。純粋な関数と record（World も Doc も引かない）。
// 升は Grid.Cell で受け渡す。engine の GridSearch は tuple (Int32, Int32) で答えるので、変換はこの中だけで済ませる。
//
// 例:
//   World の欄に cursor = GridPick.init({ x = 0, y = 0 })・range = List[Grid.Cell]
//   Controls: 矢印は GridPick.move(dir, cols, rows, w#cursor)・クリックは GridPick.cellUnder(tileSize, origin, cols, rows, mouse) が Some(c) の時だけ { cell = c }
//   選んだ時: range = GridPick.range(World.canEnter(w), 駒の升, 歩数)・移動先の確認は GridPick.inRange(c, w#range)
//   動かす時: GridPick.pathTo(World.canEnter(w), 駒の升, 行き先, 歩数) の升を 1 つずつ歩かせる（Nil は着けない）
//   View:     range の升を塗り、w#cursor#cell に枠を描く
pub mod Plugin.GridPick {

    use fge::{Dir4, Grid, GridSearch, Vec2}

    pub type alias Cursor = { cell = Grid.Cell }

    pub def init(cell: Grid.Cell): Cursor = { cell = cell }

    /// 盤（cols × rows）の外へは出ない。
    pub def move(dir: Dir4.Dir4, cols: Int32, rows: Int32, c: Cursor): Cursor =
        let next = Grid.neighborOf(c#cell, dir);
        if (Grid.isInRect(next, cols, rows)) { cell = next } else c

    /// マウスの位置の下の升（origin は盤の左上の座標）。盤の外は None。
    pub def cellUnder(tileSize: Float64, origin: Vec2.Vec2, cols: Int32, rows: Int32, mouse: Vec2.Vec2): Option[Grid.Cell] =
        let c = Grid.cellAt(tileSize, { x = mouse#x - origin#x, y = mouse#y - origin#y });
        if (Grid.isInRect(c, cols, rows)) Some(c) else None

    def asTuple(c: Grid.Cell): (Int32, Int32) = (c#x, c#y)

    def asCell(t: (Int32, Int32)): Grid.Cell = { x = fst(t), y = snd(t) }

    /// WhyNot: == と Set を使わない。Grid.Cell は record の別名で Eq・Order を持たない。
    def isSame(a: Grid.Cell, b: Grid.Cell): Bool = a#x == b#x and a#y == b#y

    /// cells に c があるか。
    pub def inRange(c: Grid.Cell, cells: List[Grid.Cell]): Bool = List.exists(x -> isSame(x, c), cells)

    /// start から steps 歩以内に着ける升（start 自身を含む・近い順）。canEnter が壁や他の駒を避ける注入点。
    pub def range(canEnter: Grid.Cell -> Bool, start: Grid.Cell, steps: Int32): List[Grid.Cell] =
        GridSearch.reachable(t -> canEnter(asCell(t)), asTuple(start), steps) |> List.map(asCell)

    /// start から goal までの最短の経路（start と goal を含む）。steps 歩で着けなければ Nil。
    /// start は canEnter に関わらず出発できる（自分の升は他の駒として数えられやすいため）。
    pub def pathTo(canEnter: Grid.Cell -> Bool, start: Grid.Cell, goal: Grid.Cell, steps: Int32): List[Grid.Cell] =
        let enter = c -> isSame(c, start) or canEnter(c);
        let field = GridSearch.distances(t -> enter(asCell(t)), asTuple(goal) :: Nil, steps);
        match Map.get(asTuple(start), field) {
            case Some(d) => start :: descend(field, start, d)
            case None    => Nil
        }

    /// 距離場を 1 つずつ小さい方へ下る（距離 0 = goal で終わる）。上・下・左・右の順で先に見つかった隣へ。
    def descend(field: Map[(Int32, Int32), Int32], at: Grid.Cell, d: Int32): List[Grid.Cell] =
        if (d <= 0) Nil
        else {
            let next = Dir4.all() |> List.map(dir -> Grid.neighborOf(at, dir))
                |> List.find(n -> Map.get(asTuple(n), field) == Some(d - 1));
            match next {
                case Some(n) => n :: descend(field, n, d - 1)
                case None    => Nil
            }
        }
}
