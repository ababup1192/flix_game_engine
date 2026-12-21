// 初期化時に Plugin.GaitMotion.makeSkin() の Ok の値を保存し、毎フレーム経過秒と渡す。
pub mod GaitMotionExample {
    use fge::{Pose3d, Skin3d}
    pub def preview(skin: Skin3d.Skin3d, seconds: Float64): Pose3d.Pose3d =
        Pose3d.compute(skin, Plugin.GaitMotion.sampleAt(Plugin.GaitMotion.Mode.Mix, seconds))

    pub def descend(skin: Skin3d.Skin3d, seconds: Float64): Pose3d.Pose3d =
        Pose3d.compute(skin, Plugin.GaitMotion.descentAt(seconds))
}
