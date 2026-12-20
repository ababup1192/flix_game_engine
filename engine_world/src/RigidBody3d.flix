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

    /// 摩擦係数と反発係数を指定する。両方の体が指定した場合は摩擦は幾何平均、反発は大きい方。
    pub def withMaterial(m: {friction = Float64, restitution = Float64}, b: RigidBody3d): RigidBody3d =
        PhysicsWorld3d.Internal.Data.setMaterial(m, b)

    /// 線速度と角速度の減衰率（毎秒）。
    pub def withDamping(m: {linear = Float64, angular = Float64}, b: RigidBody3d): RigidBody3d =
        PhysicsWorld3d.Internal.Data.setDamping(m, b)

    /// 動体の質量を kg で指定する。慣性も質量に比例する。固定体には影響しない。
    pub def withMass(kg: Float64, b: RigidBody3d): RigidBody3d =
        PhysicsWorld3d.Internal.Data.withMass(kg, b)

    /// 密度 (kg/m³) と体積から質量を求める。withMass と併用した場合は後の指定が優先。
    pub def withDensity(density: Float64, b: RigidBody3d): RigidBody3d =
        let shape = PhysicsWorld3d.Internal.Data.bodyFields(b)#shape;
        let (x, y, z) = PhysicsWorld3d.Internal.Shape.halfOf(shape);
        withMass(density * PhysicsWorld3d.Internal.Shape.massOfParts(PhysicsWorld3d.Internal.Shape.isSphere(shape), x, y, z), b)

    pub def withRotation(rotation: Quat.Quat, b: RigidBody3d): RigidBody3d = PhysicsWorld3d.Internal.Data.withRotation(rotation, b)
}
