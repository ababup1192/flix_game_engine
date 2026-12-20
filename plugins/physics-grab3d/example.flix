// 掴んだ瞬間に begin で位置を記録し、毎固定ステップで drag の結果を updateBodies のリストに加える。
// 離したら drag を呼ばず、直前の速度をそのまま使う。
mod PhysicsGrab3dExample {
    use Plugin.PhysicsGrab3d
    use fge::{PhysicsWorld3d, Vec3}

    pub def begin(point: Vec3.Vec3, body: PhysicsWorld3d.BodyState): Vec3.Vec3 =
        PhysicsGrab3d.localPoint(point, body)

    pub def drag(s: PhysicsGrab3d.Settings, target: Vec3.Vec3, anchor: Vec3.Vec3,
                 id: Int32, w: PhysicsWorld3d.PhysicsWorld3d): List[PhysicsWorld3d.BodyUpdate] =
        match PhysicsWorld3d.bodyOf(id, w) {
            case None => Nil
            case Some(body) => PhysicsGrab3d.pull(s, target, anchor, body) :: Nil
        }
}
