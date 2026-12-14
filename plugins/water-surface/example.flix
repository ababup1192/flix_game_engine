// Scenery.build のリストに WaterSurfaceExample.layer(center, size, settings) を追加。
// center は水面の中心、size は幅と奥行き。settings は Water3d.defaults() を元に色や波を選ぶ。
mod WaterSurfaceExample {
    use Plugin.WaterSurface
    use fge::{Log, Scene3d, Vec2, Vec3, Water3d}

    pub def layer(center: Vec3.Vec3, size: Vec2.Vec2, settings: Water3d.Settings): Scene3d.Scene3dCmd -> Scene3d.Scene3dCmd =
        match WaterSurface.build(center, size, settings) {
            case Ok(addWater) => addWater
            case Err(message) => Log.warnThen(message, scene -> scene)
        }
}
