// 再接続時は watch で監視を始め直す。全ジョイントに対して update は固定ステップごとに 1 回。
mod Breakable3dExample {
    use Plugin.Breakable3d
    use fge::{PhysicsWorld3d}

    /// ロープを接続したときに一度だけ登録する。
    pub def start(id: Int32): Breakable3d.State =
        Breakable3d.empty() |> Breakable3d.watch(id, { limit = 50.0, duration = 0.1 })

    /// 固定ステップ後に呼び、world と state を保存する。broken は効果音などに使う。
    pub def update(dt: Float64, world: PhysicsWorld3d.PhysicsWorld3d, state: Breakable3d.State): Breakable3d.Update =
        Breakable3d.update(dt, world, state)
}
