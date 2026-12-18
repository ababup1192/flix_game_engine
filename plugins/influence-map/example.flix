// 移動先の評価時に、敵の一覧と攻撃範囲の判定関数、候補のマスを渡します。
// 値が大きいほど多くの敵から攻撃されます。
pub mod InfluenceMapExample {
    pub def danger(enemies: List[a], inRange: (a, p) -> Bool, cell: p): Float64 =
        Plugin.InfluenceMap.sample(enemies, (enemy, pos) -> if (inRange(enemy, pos)) 1.0 else 0.0, cell)
}
