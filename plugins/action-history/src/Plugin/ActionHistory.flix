pub mod Plugin.ActionHistory {
    pub def push(limit: Int32, snapshot: a, history: List[a]): List[a] =
        if (limit <= 0) Nil else List.take(limit, snapshot :: history)

    pub def undo(index: Int32, history: List[a]): Option[(a, List[a])] =
        if (index < 0) None else match List.drop(index, history) {
            case Nil => None
            case snapshot :: rest => Some((snapshot, rest))
        }
}
