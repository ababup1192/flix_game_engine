pub mod Plugin.JointBuilder3d {
    use fge::{Joint3d, PhysicsWorld3d}

    /// 連続 ID の剛体 count + 1 個を結ぶ count 本のリンクを、先頭から順に作る。
    pub def chain(firstBody: Int32, count: Int32, make: (Int32, Int32) -> a): List[a] =
        if (count <= 0 or firstBody > 2147483647 - count) Nil
        else List.map(i -> make(firstBody + i, firstBody + i + 1), List.range(0, count))

    /// ジョイントに先頭から連続 ID を割り当てる。同じ ID は置き換える。
    pub def insert(firstJoint: Int32, joints: List[Joint3d.Joint3d], w: PhysicsWorld3d.PhysicsWorld3d): PhysicsWorld3d.PhysicsWorld3d =
        let n = List.length(joints);
        if (n == 0 or firstJoint > 2147483647 - (n - 1)) w
        else {
            let (_, next) = List.foldLeft((state, joint) -> {
                let (i, world) = state;
                (i + 1, PhysicsWorld3d.insertJoint(firstJoint + i, joint, world))
            }, (0, w), joints);
            next
        }
}
