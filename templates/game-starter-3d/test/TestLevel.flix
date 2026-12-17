// 広場の形・当たり・カメラのテスト。壁の前でカメラが寄ることを確かめる（場所の Doc の点は TestShippedLevel）。
mod TestLevel {
    use Plugin.FollowCamera
    use fge::{CollisionShape3d, Vec3}

    /// 後ろに壁があるとカメラは壁の手前で止まり、無ければ決めた距離まで離れる。
    @Test
    def testCameraStopsInFrontOfAWall(): Unit \ Assert =
        let target = Vec3.v3(0.0, 1.0, 0.0);
        let wall = CollisionShape3d.box3d(Vec3.v3(0.0, 1.0, -2.0), Vec3.v3(3.0, 3.0, 0.2));
        let near = FollowCamera.follow(wall :: Nil, target, 0.0, 0.0, 4.5, 0.9)#eye#z;
        let open = FollowCamera.follow(Nil, target, 0.0, 0.0, 4.5, 0.9)#eye#z;
        Assert.assertEq(expected = (true, true), (near > -1.8, open < -4.4))
}
