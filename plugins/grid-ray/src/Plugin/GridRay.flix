pub mod Plugin.GridRay {
    use fge::{Grid, Dir4}

    pub enum Step { case Pass case Stop case Block }
    pub type alias Ray = { cells = List[Grid.Cell], last = Grid.Cell }

    /// 始点を除き、近い順に最大 limit マス。1マスも進めない場合の last は始点。
    /// マップ外も classify で扱う。Stop は終点を含め、Block は含めない。
    pub def trace(origin: Grid.Cell, dir: Dir4.Dir4, limit: Int32, classify: Grid.Cell -> Step): Ray =
        def walk(p: Grid.Cell, left: Int32, acc: List[Grid.Cell]): Ray =
            if (left <= 0) {cells=List.reverse(acc), last=p}
            else {
                let q = Grid.neighborOf(p, dir);
                match classify(q) {
                    case Step.Pass => walk(q, left-1, q :: acc)
                    case Step.Stop => {cells=List.reverse(q :: acc), last=q}
                    case Step.Block => {cells=List.reverse(acc), last=p}
                }
            };
        walk(origin, limit, Nil)
}
