// Collider3d — 3D の当たりの形（Rapier の ColliderBuilder）。RigidBody3d.dynamic・fixed へ渡す。最小版は箱と球だけ（質量は体積 × 密度 1）。
pub mod Collider3d {

    /// 当たりの形。作るのは box・sphere。
    pub type alias Collider3d = PhysicsWorld3d.Internal.Shape.Shape

    /// 箱（中心から各軸の面までの長さ・m。体の向きに沿う）。
    pub def box(halfX: Float64, halfY: Float64, halfZ: Float64): Collider3d = PhysicsWorld3d.Internal.Shape.Shape.Box(halfX, halfY, halfZ)

    /// 球（半径・m）。
    pub def sphere(radius: Float64): Collider3d = PhysicsWorld3d.Internal.Shape.Shape.Sphere(radius)
}
