// 場所の Doc の点が見える床の上にあること（出荷物の検査なので assets/ の JSON を読んでよい）。
mod TestShippedLevel {
    use fge::HeadlessLoad

    def docs(): Res.Res \ IO = run { HeadlessLoad.handle(Controls.loadDocs) } with Fs.FileRead.runWithIO

    /// 場所の Doc の点に立って 1 コマ進めると、足が床に着き、高さが点の高さのまま（点が空中や床の中だと変わる）。
    @Test
    def testEveryPlaceStandsOnTheFloor(): Unit \ Assert + Fs.FileRead + IO =
        let res = docs();
        let settled = PlacesDoc.placesOf(res#places) |> Map.map(spot -> {
            let w = World.step(res, { jump = false, forward = 0.0, strafe = 0.0, turn = 0.0, look = { x = 0.0, y = 0.0 } }, 0.05, World.placeAt(res, spot#at, 0.0, World.initial()));
            (World.isOnFloor(w), World.feetOf(w) |> Option.map(p -> Float64.round(p#y * 100.0)))
        });
        let expected = PlacesDoc.placesOf(res#places) |> Map.map(spot -> (true, Some(Float64.round(spot#at#y * 100.0))));
        Assert.assertEq(expected = expected, settled)
}
