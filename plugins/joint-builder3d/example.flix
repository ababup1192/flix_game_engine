// 初期化で firstBody から連続する count + 1 個の剛体を登録し、chain を呼ぶ。
// firstJoint から連続する count 個のジョイント ID を空けておく。
mod JointBuilder3dExample {
    use Plugin.JointBuilder3d
    use fge::{Joint3d, PhysicsWorld3d}

    pub def chain(firstBody: Int32, firstJoint: Int32, count: Int32, length: Float64,
                  w: PhysicsWorld3d.PhysicsWorld3d): PhysicsWorld3d.PhysicsWorld3d =
        let joints = JointBuilder3d.chain(firstBody, count, (a, b) -> Joint3d.rope(a, b, length));
        JointBuilder3d.insert(firstJoint, joints, w)
}
