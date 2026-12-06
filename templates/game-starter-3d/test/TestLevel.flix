// 広場の形・当たり・カメラのテスト。場所の Doc の点が見える床の上にあること、壁の前でカメラが寄ることを確かめる。
mod TestLevel {
    use fge::{CollisionShape3d, HeadlessLoad, Vec3}

    def docs(): Res.Docs \ IO = run { HeadlessLoad.handle(Controls.loadDocs) } with Fs.FileRead.runWithIO

    /// 場所の Doc の点に立って 1 コマ進めると、足が床に着き、高さが点の高さのまま（点が空中や床の中だと変わる）。
    @Test
    def testEveryPlaceStandsOnTheFloor(): Unit \ Assert + Fs.FileRead + IO =
        let res = Res.build(docs());
        let settled = PlacesDoc.placesOf(res#places) |> Map.toList |> List.map(row -> {
            let (name, spot) = row;
            let w = World.step(res, { forward = 0.0, strafe = 0.0, turn = 0.0, look = { x = 0.0, y = 0.0 } }, 0.05, World.placeAt(res, spot#at, 0.0, World.initial()));
            (name, World.isOnFloor(w), World.feetOf(w) |> Option.map(p -> Float64.round(p#y * 100.0)))
        });
        let expected = PlacesDoc.placesOf(res#places) |> Map.toList |> List.map(row -> {
            let (name, spot) = row;
            (name, true, Some(Float64.round(spot#at#y * 100.0)))
        });
        Assert.assertEq(expected = expected, settled)

    /// 後ろに壁があるとカメラは壁の手前で止まり、無ければ決めた距離まで離れる。
    @Test
    def testCameraStopsInFrontOfAWall(): Unit \ Assert =
        let target = Vec3.v3(0.0, 1.0, 0.0);
        let wall = CollisionShape3d.box3d(Vec3.v3(0.0, 1.0, -2.0), Vec3.v3(3.0, 3.0, 0.2));
        let near = OrbitCamera.follow(wall :: Nil, target, 0.0, 0.0, 4.5, 0.9)#eye#z;
        let open = OrbitCamera.follow(Nil, target, 0.0, 0.0, 4.5, 0.9)#eye#z;
        Assert.assertEq(expected = (true, true), (near > -1.8, open < -4.4))
}
