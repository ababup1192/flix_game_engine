// 始まりの登録簿（Starts.all を App.startOrBug / App.buildStart で引く）と、引数との橋渡し。
mod TestStarts {
    use fge::{App, HeadlessLoad, Resources, Vec2}

    def feetOf(w: World.World): Option[(Float64, Float64, Float64)] = World.feetOf(w) |> Option.map(p -> (p#x, p#y, p#z))

    def app(): App.App[Resources.With[Res.Res, World.World], {}] \ IO = run { Game.app(HeadlessLoad.handle(Controls.loadDocs)) } with Fs.FileRead.runWithIO

    /// title は表紙のまま（主人公は出ていない）。
    @Test
    def testTitleKeepsTheHeroOut(): Unit \ Assert + Fs.FileRead + IO =
        let started = App.startOrBug(app(), "title", Map.empty());
        Assert.assertEq(expected = None, Resources.read((_, w) -> feetOf(w), started))

    /// at は主人公を x・y・z に置く。
    @Test
    def testAtPlacesTheHero(): Unit \ Assert + Fs.FileRead + IO =
        let started = App.startOrBug(app(), "at", Map#{"x" => "4", "y" => "0.6", "z" => "-2"});
        Assert.assertEq(expected = Some((4.0, 0.6, -2.0)), Resources.read((_, w) -> feetOf(w), started))

    /// 数でない座標は組まずに理由を返す。
    @Test
    def testAtRefusesANonNumber(): Unit \ Assert + Fs.FileRead + IO =
        Assert.assertEq(expected = Err("始まり 'at': x は数（'left'）"),
            App.buildStart(app(), Vec2.zero(), "at", Map#{"x" => "left"}) |> Result.map(Resources.read((_, w) -> feetOf(w))))

    /// place は場所の表（Doc）の名前の所に置く。
    @Test
    def testPlaceStandsAtTheNamedSpot(): Unit \ Assert + Fs.FileRead + IO =
        let started = App.startOrBug(app(), "place", Map#{"at" => "ramp_foot"});
        let spot = Map.get("ramp_foot", PlacesDoc.placesOf(PlacesDoc.load(PlacesDoc.path()))) |> Option.map(p -> (p#at#x, p#at#y, p#at#z));
        Assert.assertEq(expected = spot, Resources.read((_, w) -> feetOf(w), started))
}
