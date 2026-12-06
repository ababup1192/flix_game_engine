// 主人公のモデル（assets/flix_kun.glb）が Hero の部品になること。Blockbench でグループ名を替えると、ここで気づく。
mod TestHero {
    use fge::{HeadlessLoad, Sort}

    def load(): Result[String, List[Hero.Part]] \ IO = run { HeadlessLoad.handle(Hero.load) } with Fs.FileRead.runWithIO

    /// 歩き・瞬きが動かす 7 つの部品が全部あり、どれも形を持つ。
    @Test
    def testModelHasEveryPartWithShape(): Unit \ Assert + IO =
        let rows = load() |> Result.map(ps -> ps |> List.map(pt -> (pt#name, not List.isEmpty(pt#parts))) |> Sort.sortStable);
        let names = "armL" :: "armR" :: "body" :: "eyeL" :: "eyeR" :: "legL" :: "legR" :: Nil;
        Assert.assertEq(expected = Ok(names |> List.map(n -> (n, true))), rows)

    /// 左の腕は正面から見て右（+X ではなく -X。engine の座標）にある。
    @Test
    def testLeftSideIsOnTheViewersRight(): Unit \ Assert + IO =
        let xOf = (name: String) -> load() |> Result.map(ps -> ps |> List.find(pt -> pt#name == name) |> Option.map(pt -> pt#pivot#x));
        Assert.assertEq(expected = (true, true), (xOf("armL") |> Result.map(o -> Option.map(x -> x < 0.0, o) == Some(true)) == Ok(true),
                                                  xOf("legL") |> Result.map(o -> Option.map(x -> x < 0.0, o) == Some(true)) == Ok(true)))
}
