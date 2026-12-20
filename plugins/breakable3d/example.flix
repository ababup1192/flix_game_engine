// 物理ステップ後、ジョイントごとに update を呼び、elapsed を次回に渡す。
// 破断したら対象のジョイントを外し、再接続時は elapsed を 0.0 に戻す。
mod Breakable3dExample {
    use Plugin.Breakable3d
    use fge.PhysicsWorld3d

    pub def update(s: Breakable3d.Settings, load: Float64, dt: Float64, elapsed: Float64,
                   id: Int32, w: PhysicsWorld3d.PhysicsWorld3d): (Breakable3d.ResultState, PhysicsWorld3d.PhysicsWorld3d) =
        let state = Breakable3d.step(s, load, dt, elapsed);
        (state, if (state#broken) PhysicsWorld3d.removeJoint(id, w) else w)
}
