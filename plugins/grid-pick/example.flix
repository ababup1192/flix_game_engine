// ユニット選択時に呼ぶ。移動可能なマスだけをハイライトし、出発点は除く。canEnter で盤外も除外する。
mod GridPickExample {
    use Plugin.GridPick
    use fge::{Grid}

    pub def destinations(start: Grid.Cell, steps: Int32, canEnter: Grid.Cell -> Bool): List[Grid.Cell] =
        List.filter(c -> c#x != start#x or c#y != start#y, GridPick.range(canEnter, start, steps))
}
