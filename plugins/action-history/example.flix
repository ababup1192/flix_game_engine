// パズルの手を確定したときだけ呼び、戻すときは Plugin.ActionHistory.undo(0, history) を使う。
mod ActionHistoryExample {
    pub def record(before: List[Int32], history: List[List[Int32]]): List[List[Int32]] =
        Plugin.ActionHistory.push(10, before, history)
}
