pub mod Plugin.PhysicsGrab3d {
    use fge::{Mat4, PhysicsWorld3d, Quat, Vec3}

    pub type alias Settings = { stiffness = Float64, damping = Float64, maxForce = Float64 }

    /// 押した位置を剛体のローカル座標で保存する。回転しても同じ点を掴める。
    pub def localPoint(point: Vec3.Vec3, body: PhysicsWorld3d.BodyState): Vec3.Vec3 =
        let q = body#rotation;
        let inv = { x = -q#x, y = -q#y, z = -q#z, w = q#w };
        Mat4.applyDir(Quat.toMat4(inv), Vec3.sub(point, body#position))

    /// 世界座標の目標に向けて掴んだ点に力を加える。毎固定ステップの updateBodies に渡す。
    pub def pull(s: Settings, target: Vec3.Vec3, anchor: Vec3.Vec3, body: PhysicsWorld3d.BodyState): PhysicsWorld3d.BodyUpdate =
        pullWithVelocity(s, target, Vec3.zero(), anchor, body)

    /// 目標の速度も指定する。剛体の角速度を含めた作用点の速度と比較する。
    pub def pullWithVelocity(s: Settings, target: Vec3.Vec3, velocity: Vec3.Vec3, anchor: Vec3.Vec3, body: PhysicsWorld3d.BodyState): PhysicsWorld3d.BodyUpdate =
        let offset = Mat4.applyDir(Quat.toMat4(body#rotation), anchor);
        let point = Vec3.add(body#position, offset);
        let speed = Vec3.add(body#linearVelocity, Vec3.cross(body#angularVelocity, offset));
        let spring = Vec3.mul(Vec3.sub(target, point), Float64.max(0.0, s#stiffness));
        let damper = Vec3.mul(Vec3.sub(velocity, speed), Float64.max(0.0, s#damping));
        let raw = Vec3.add(spring, damper);
        let size = Vec3.length(raw);
        let cap = Float64.max(0.0, s#maxForce);
        let load = if (size > cap) Vec3.mul(raw, cap / size) else raw;
        PhysicsWorld3d.BodyUpdate.ApplyForceAt(body#id, { point = point, value = load })
}
