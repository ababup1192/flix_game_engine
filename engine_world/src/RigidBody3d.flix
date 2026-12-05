// RigidBody3d — 3D の剛体の作り（Rapier の RigidBodyBuilder）。PhysicsWorld3d.insert(id, body, w) で World へ足す。
// 向きは Quat（角度から作るなら Quat.fromAxisAngle）。単位は m・秒・kg。y が上。最小版は Dynamic と Fixed だけ。
pub mod RigidBody3d {

    /// Dynamic = 重力と押し合いで動く・Fixed = 動かない（床・壁・障害物）。
    pub enum BodyType with Eq, ToString {
        case Dynamic
        case Fixed
    }

    /// 体の作り。作るのは dynamic・fixed、向きを差し替えるのは withRotation。中身は読めない（World の bodies から読む）。
    pub type alias RigidBody3d = PhysicsWorld3d.Internal.Data.BodyOf

    /// 重力と押し合いで動く体（位置は m・重心の位置）。
    pub def dynamic(position: Vec3.Vec3, collider: Collider3d.Collider3d): RigidBody3d = PhysicsWorld3d.Internal.Data.bodyOf(true, position, collider)

    /// 動かない体（床・壁）。
    pub def fixed(position: Vec3.Vec3, collider: Collider3d.Collider3d): RigidBody3d = PhysicsWorld3d.Internal.Data.bodyOf(false, position, collider)

    pub def withRotation(rotation: Quat.Quat, b: RigidBody3d): RigidBody3d = PhysicsWorld3d.Internal.Data.withRotation(rotation, b)
}
