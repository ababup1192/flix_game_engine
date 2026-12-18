// 髪のボーンを Rig2d.springZero() で初期化。毎フレーム、目標角度と経過秒を渡し、次の状態と回転を受け取る。
mod Rig2dExample {
    use Plugin.Rig2d

    pub def sway(targetDegrees: Float64, dt: Float64, spring: Rig2d.Spring): (Rig2d.Spring, Rig2d.BonePose) =
        let next = Rig2d.stepSpring(spring, targetDegrees, 80.0, 12.0, dt);
        (next, Rig2d.rotPose(next#pos))
}
