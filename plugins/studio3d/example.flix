// メッシュの境界を Studio3d.subject でまとめ、カメラと照明に渡します。
mod Studio3dExample {
    use Plugin.Studio3d
    use fge::{Mat4, Mesh3d, Scene3d, Vec2}

    pub def preview(mesh: Mesh3d.Mesh3d, size: Vec2.Vec2, yaw: Float64): Option[Scene3d.Scene3dCmd] =
        let world = Mat4.identity();
        let view = { yaw = yaw, pitch = 0.4, fovY = 0.62 };
        let area = { x = size#x * 0.31, y = size#y * 0.06, width = size#x * 0.65, height = size#y * 0.88 };
        let brass = Studio3d.material(Studio3d.Finish.Brass);
        let part = Scene3d.meshInstance(mesh, world) |> Scene3d.withMaterial(brass);
        forM (s <- Studio3d.subject(List#{(Mesh3d.bounds(mesh), world)});
              c <- Studio3d.camera(s, size, area, view))
            yield Studio3d.lighting(s, { instances = List#{part} | Scene3d.scene(c, size) })
}
