// Plugin.GridMove の規則のテスト（ゲームの Mod を引かない。写したての骨組みに足しても緑になる）。
mod TestPluginGridMove {

    use Plugin.GridMove
    use fge::{Curve, Dir4, Grid}

    def open(): Grid.Cell -> Bool = _ -> true

    def wallAt(x: Int32, y: Int32): Grid.Cell -> Bool = c -> c#x == x and c#y == y

    def start(): GridMove.Mover = GridMove.init({ x = 2, y = 2 })

    def boxAt(x: Int32, y: Int32): List[Grid.Cell] = { x = x, y = y } :: Nil

    @Test
    def testStepTowardAnOpenCellStartsWalking(): Unit \ Assert =
        Assert.assertEq(expected = (3, 2, true), (GridMove.tryStep(open(), Dir4.Dir4.Right, start())#cell#x, GridMove.tryStep(open(), Dir4.Dir4.Right, start())#cell#y, GridMove.isMoving(GridMove.tryStep(open(), Dir4.Dir4.Right, start()))))

    @Test
    def testStepIntoAWallOnlyTurns(): Unit \ Assert =
        Assert.assertEq(expected = (2, 2, false), (GridMove.tryStep(_ -> false, Dir4.Dir4.Up, start())#cell#x, GridMove.tryStep(_ -> false, Dir4.Dir4.Up, start())#cell#y, GridMove.isMoving(GridMove.tryStep(_ -> false, Dir4.Dir4.Up, start()))))

    @Test
    def testStepIntoAWallTurnsToThatDirection(): Unit \ Assert =
        Assert.assertEq(expected = Dir4.Dir4.Up, GridMove.tryStep(_ -> false, Dir4.Dir4.Up, start())#dir)

    @Test
    def testStepWhileWalkingIsIgnored(): Unit \ Assert =
        let walking = GridMove.tryStep(open(), Dir4.Dir4.Right, start());
        Assert.assertEq(expected = 3, GridMove.tryStep(open(), Dir4.Dir4.Down, walking)#cell#x)

    @Test
    def testAdvanceHalfwayIsHalfProgress(): Unit \ Assert =
        let walking = GridMove.tryStep(open(), Dir4.Dir4.Right, start());
        Assert.assertEq(expected = 0.5, GridMove.advance(0.1, 0.2, walking)#progress)

    @Test
    def testAdvanceArrivesAndStops(): Unit \ Assert =
        let walking = GridMove.tryStep(open(), Dir4.Dir4.Right, start());
        Assert.assertEq(expected = false, GridMove.isMoving(GridMove.advance(0.5, 0.2, walking)))

    @Test
    def testPositionHalfwayIsBetweenTheCenters(): Unit \ Assert =
        let walking = GridMove.advance(0.1, 0.2, GridMove.tryStep(open(), Dir4.Dir4.Right, start()));
        Assert.assertEq(expected = 2.5 * 16.0 + 8.0, GridMove.posOf(16.0, Curve.Ease.Linear, walking)#x)

    @Test
    def testPositionWhenStoppedIsTheCellCenter(): Unit \ Assert =
        Assert.assertEq(expected = (40.0, 40.0), (GridMove.posOf(16.0, Curve.Ease.Linear, start())#x, GridMove.posOf(16.0, Curve.Ease.Linear, start())#y))

    @Test
    def testPushMovesTheBoxOneCell(): Unit \ Assert =
        let (_, boxes, _) = GridMove.push(_ -> false, boxAt(3, 2), Dir4.Dir4.Right, start());
        Assert.assertEq(expected = true, GridMove.hasCell({ x = 4, y = 2 }, boxes))

    @Test
    def testPushReportsTheBoxBeforeAndAfter(): Unit \ Assert =
        let (_, _, pushed) = GridMove.push(_ -> false, boxAt(3, 2), Dir4.Dir4.Right, start());
        Assert.assertEq(expected = Some(((3, 2), (4, 2))), Option.map(p -> ((p#before#x, p#before#y), (p#after#x, p#after#y)), pushed))

    @Test
    def testPushAdvancesThePusher(): Unit \ Assert =
        let (m, _, _) = GridMove.push(_ -> false, boxAt(3, 2), Dir4.Dir4.Right, start());
        Assert.assertEq(expected = 3, m#cell#x)

    @Test
    def testPushAgainstAWallDoesNotMove(): Unit \ Assert =
        let (m, boxes, pushed) = GridMove.push(wallAt(4, 2), boxAt(3, 2), Dir4.Dir4.Right, start());
        Assert.assertEq(expected = (2, true, true), (m#cell#x, GridMove.hasCell({ x = 3, y = 2 }, boxes), Option.isEmpty(pushed)))

    @Test
    def testPushTwoBoxesDoesNotMove(): Unit \ Assert =
        let both = { x = 3, y = 2 } :: { x = 4, y = 2 } :: Nil;
        let (m, _, pushed) = GridMove.push(_ -> false, both, Dir4.Dir4.Right, start());
        Assert.assertEq(expected = (2, true), (m#cell#x, Option.isEmpty(pushed)))

    @Test
    def testWalkIntoAWallWithoutABoxOnlyTurns(): Unit \ Assert =
        let (m, _, _) = GridMove.push(wallAt(3, 2), Nil, Dir4.Dir4.Right, start());
        Assert.assertEq(expected = (2, false), (m#cell#x, GridMove.isMoving(m)))
}
