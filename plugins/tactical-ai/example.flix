// 手番の予測を近い順に ID で渡し、攻撃対象ごとに優先度を計算します。
// 移動先を決めるときは同じ陣営が予約したマスの ID を除外します。
pub mod TacticalAiExample {
    pub def priority(target: Int32, upcoming: List[Int32]): Float64 =
        Plugin.TacticalAi.urgency(id -> id == target, upcoming)

    pub def destinations(reserved: Set[Int32], reachable: List[Int32]): List[Int32] =
        Plugin.TacticalAi.available(cell -> cell, reserved, reachable)
}
