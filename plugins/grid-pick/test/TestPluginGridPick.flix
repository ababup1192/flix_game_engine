// Plugin.GridPick の規則のテスト（ゲームの Mod を引かない。写したての骨組みに足しても緑になる）。
mod TestPluginGridPick {

    use Plugin.GridPick
    use fge::{Dir4, Grid, Vec2}

    def open(): Grid.Cell -> Bool = _ -> true

    /// x が 2 の列は壁（y が 0 の所だけ通れる）。
    def wallColumn(): Grid.Cell -> Bool = c -> c#x != 2 or c#y == 0

    def at(x: Int32, y: Int32): Grid.Cell = { x = x, y = y }

    def xy(c: Grid.Cell): (Int32, Int32) = (c#x, c#y)

    @Test
    def testCursorMovesOneCell(): Unit \ Assert =
        Assert.assertEq(expected = (2, 1), xy(GridPick.move(Dir4.Dir4.Right, 6, 6, GridPick.init(at(1, 1)))#cell))

    @Test
    def testCursorStopsAtTheLeftEdge(): Unit \ Assert =
        Assert.assertEq(expected = (0, 3), xy(GridPick.move(Dir4.Dir4.Left, 6, 6, GridPick.init(at(0, 3)))#cell))

    @Test
    def testCursorStopsAtTheBottomEdge(): Unit \ Assert =
        Assert.assertEq(expected = (3, 5), xy(GridPick.move(Dir4.Dir4.Down, 6, 6, GridPick.init(at(3, 5)))#cell))

    @Test
    def testMouseInsideTheBoardPicksItsCell(): Unit \ Assert =
        let picked = GridPick.cellUnder(32.0, { x = 100.0, y = 50.0 }, 6, 6, { x = 100.0 + 70.0, y = 50.0 + 40.0 });
        Assert.assertEq(expected = Some((2, 1)), Option.map(xy, picked))

    @Test
    def testMouseOutsideTheBoardPicksNothing(): Unit \ Assert =
        Assert.assertEq(expected = None, Option.map(xy, GridPick.cellUnder(32.0, { x = 100.0, y = 50.0 }, 6, 6, { x = 90.0, y = 60.0 })))

    @Test
    def testRangeStartsWithTheStartCell(): Unit \ Assert =
        Assert.assertEq(expected = Some((1, 1)), List.head(GridPick.range(open(), at(1, 1), 2)) |> Option.map(xy))

    @Test
    def testRangeOfTwoStepsInTheOpenIsThirteenCells(): Unit \ Assert =
        Assert.assertEq(expected = 13, List.length(GridPick.range(c -> Grid.inRectOf(c, 9, 9), at(4, 4), 2)))

    @Test
    def testRangeStopsAtTheStepLimit(): Unit \ Assert =
        Assert.assertEq(expected = false, GridPick.inRange(at(4, 1), GridPick.range(open(), at(1, 1), 2)))

    @Test
    def testRangeGoesAroundWalls(): Unit \ Assert =
        // 壁の列を越えるには y=0 の隙間を通る必要があり、1 歩では (3, 1) へ着けない。
        Assert.assertEq(expected = false, GridPick.inRange(at(3, 1), GridPick.range(wallColumn(), at(1, 1), 3)))

    @Test
    def testRangeReachesBeyondTheWallThroughTheGap(): Unit \ Assert =
        Assert.assertEq(expected = true, GridPick.inRange(at(3, 1), GridPick.range(wallColumn(), at(1, 1), 4)))

    @Test
    def testPathBeginsAtTheStart(): Unit \ Assert =
        Assert.assertEq(expected = Some((1, 1)), List.head(GridPick.pathTo(open(), at(1, 1), at(3, 1), 5)) |> Option.map(xy))

    @Test
    def testPathEndsAtTheGoal(): Unit \ Assert =
        Assert.assertEq(expected = Some((3, 1)), List.last(GridPick.pathTo(open(), at(1, 1), at(3, 1), 5)) |> Option.map(xy))

    @Test
    def testPathIsTheShortestOne(): Unit \ Assert =
        Assert.assertEq(expected = 5, List.length(GridPick.pathTo(open(), at(1, 1), at(3, 3), 6)))

    @Test
    def testPathAvoidsWalls(): Unit \ Assert =
        Assert.assertEq(expected = 5, List.length(GridPick.pathTo(wallColumn(), at(1, 1), at(3, 1), 6)))

    @Test
    def testPathIsEmptyWhenTooFar(): Unit \ Assert =
        Assert.assertEq(expected = 0, List.length(GridPick.pathTo(open(), at(1, 1), at(5, 5), 3)))

    @Test
    def testPathStartsEvenWhenTheStartCellIsBlocked(): Unit \ Assert =
        Assert.assertEq(expected = 3, List.length(GridPick.pathTo(c -> c#x != 1, at(1, 1), at(3, 1), 4)))
}
