// 初期化時にケーブルの両端と途中の点、正の半径、色を渡します。
// 生成したポリゴンはメッシュにまとめて再利用します。
pub mod SplineSweepExample {
    use fge::{Vec3, Color, Mesh3d}

    pub def cable(start: Vec3.Vec3, middle: Vec3.Vec3, endPoint: Vec3.Vec3, radius: Float64, color: Color): List[Mesh3d.Polygon] =
        let path = (start, radius) :: (middle, radius) :: (endPoint, radius) :: Nil;
        Plugin.Sweep.tube(path, 4, 12, color)
}
