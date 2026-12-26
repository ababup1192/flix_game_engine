mod TestPluginGridLevel {
    use Plugin.GridLevel

    def seeds(): List[Int32] = List.range(1, 201)

    def roomSettings(seed: Int32): GridLevel.RoomSettings =
        { columns = 40, rows = 40, kinds = { count = 2, width = (8, 11), height = (8, 10) } :: { count = 5, width = (5, 7), height = (4, 6) } :: Nil, gap = 2, border = 1, seed = seed }

    // 図の . と文字がマス。# は壁。
    def cellAt(rows: List[String], c: GridLevel.Cell): Char =
        rows |> List.drop(snd(c)) |> List.head |> Option.map(String.charAt(fst(c))) |> Option.getWithDefault('#')

    def stepsOn(rows: List[String]): GridLevel.Steps =
        { columns = rows |> List.head |> Option.map(String.length) |> Option.getWithDefault(0), rows = List.length(rows), canStep = (_, to) -> cellAt(rows, to) != '#' }

    // 失敗した seed の一覧。空なら全部合格。
    def failing(isGood: Int32 -> Bool): List[Int32] = List.filter(seed -> not isGood(seed), seeds())

    @Test
    def testPlacesTheAskedNumberOfRooms(): Unit \ Assert =
        Assert.assertEq(expected = Nil, failing(seed -> List.length(GridLevel.placeRooms(roomSettings(seed))) == 7))

    @Test
    def testRoomsKeepTheGap(): Unit \ Assert =
        let widened = (r: GridLevel.Rect) -> GridLevel.cellsOf({ x = r#x - 2, y = r#y - 2, width = r#width + 4, height = r#height + 4 }) |> List.toSet;
        let isApart = rooms -> rooms |> List.forAll(a -> rooms |> List.forAll(b -> GridLevel.centerOf(a) == GridLevel.centerOf(b) or List.forAll(c -> not Set.memberOf(c, widened(a)), GridLevel.cellsOf(b))));
        Assert.assertEq(expected = Nil, List.range(1, 11) |> List.filter(seed -> not isApart(GridLevel.placeRooms(roomSettings(seed)))))

    @Test
    def testRoomsStayInsideTheBorder(): Unit \ Assert =
        let isIn = (r: GridLevel.Rect) -> r#x >= 1 and r#y >= 1 and r#x + r#width <= 39 and r#y + r#height <= 39;
        Assert.assertEq(expected = Nil, failing(seed -> List.forAll(isIn, GridLevel.placeRooms(roomSettings(seed)))))

    @Test
    def testTooSmallBoardGivesFewerRooms(): Unit \ Assert =
        Assert.assertEq(expected = (true, 0), (List.length(GridLevel.placeRooms({ columns = 12, rows = 12 | roomSettings(1) })) < 7, List.length(GridLevel.placeRooms({ columns = 5, rows = 5 | roomSettings(1) }))))

    @Test
    def testLinksJoinTheNearestFirst(): Unit \ Assert =
        let points = Vector#{(0, 0), (10, 0), (3, 0), (10, 4)};
        Assert.assertEq(expected = (0, 2) :: (2, 1) :: (1, 3) :: Nil, GridLevel.linksOf(0, points))

    @Test
    def testLoopsAddTheShortestUnusedLink(): Unit \ Assert =
        let points = Vector#{(0, 0), (10, 0), (3, 0), (10, 4)};
        Assert.assertEq(expected = (0, 1) :: Nil, GridLevel.linksOf(1, points) |> List.drop(3))

    @Test
    def testCorridorCoversBothEndsAndTheCorner(): Unit \ Assert =
        let cells = GridLevel.corridorOf(1, true, (1, 1), (3, 2)) |> List.flatMap(GridLevel.cellsOf) |> List.toSet;
        Assert.assertEq(expected = Set#{(1, 1), (2, 1), (3, 1), (3, 2)}, cells)

    @Test
    def testCorridorOfWidthThreeIsCentered(): Unit \ Assert =
        let cells = GridLevel.corridorOf(3, true, (5, 5), (8, 5)) |> List.flatMap(GridLevel.cellsOf);
        Assert.assertEq(expected = (Some(4), Some(6)), (cells |> List.map(snd) |> List.minimum, cells |> List.map(snd) |> List.maximum))

    /// 部屋を通路でつなぐと、全部の部屋へ行って戻れる。
    @Test
    def testLinkedRoomsAreAllReachable(): Unit \ Assert =
        Assert.assertEq(expected = Nil, failing(seed -> {
            let rooms = GridLevel.placeRooms(roomSettings(seed));
            let centers = rooms |> List.map(GridLevel.centerOf) |> List.toVector;
            let corridors = GridLevel.linksOf(1, centers) |> List.flatMap(e -> GridLevel.corridorOf(1, true, Vector.get(fst(e), centers), Vector.get(snd(e), centers)));
            let open = List.append(rooms, corridors) |> List.flatMap(GridLevel.cellsOf) |> List.toSet;
            let steps = { columns = 40, rows = 40, canStep = (_, to) -> Set.memberOf(to, open) };
            let required = Vector.toList(centers) |> List.map(c -> { cell = c, needsReturn = true });
            List.isEmpty(GridLevel.check(steps, Vector.get(0, centers), required))
        }))

    def cave(seed: Int32): GridLevel.Cave = GridLevel.buildCave(GridLevel.caveSettings(40, 40, seed))

    def cells(): List[GridLevel.Cell] = GridLevel.cellsOf({ x = 0, y = 0, width = 40, height = 40 })

    def floorOf(built: GridLevel.Cave): List[GridLevel.Cell] = cells() |> List.filter(c -> GridLevel.isOpen(c, built))

    /// 200 個の種で、広間が指定の数だけあり、床が盤の 25% 以上で、全部の床へ歩ける。
    @Test
    def testCavesAreWideAndConnected(): Unit \ Assert =
        Assert.assertEq(expected = Nil, failing(seed -> {
            let built = cave(seed);
            let floor = floorOf(built);
            let steps = { columns = 40, rows = 40, canStep = (_, to) -> GridLevel.isOpen(to, built) };
            match GridLevel.hallsOf(built) {
                case first :: _ =>
                    let required = floor |> List.map(c -> { cell = c, needsReturn = true });
                    List.length(GridLevel.hallsOf(built)) == 7 and List.length(floor) >= 400 and List.isEmpty(GridLevel.check(steps, first#center, required))
                case Nil => false
            }
        }))

    @Test
    def testCaveKeepsRockAtTheEdge(): Unit \ Assert =
        let isEdge = c -> fst(c) < 2 or snd(c) < 2 or fst(c) >= 38 or snd(c) >= 38;
        Assert.assertEq(expected = Nil, List.range(1, 41) |> List.filter(seed -> List.exists(isEdge, floorOf(cave(seed)))))

    @Test
    def testDistanceIsNegativeExactlyOnTheFloor(): Unit \ Assert =
        let built = cave(3);
        let isMatching = c -> (GridLevel.signedDistanceAt(Int32.toFloat64(fst(c)) + 0.5, Int32.toFloat64(snd(c)) + 0.5, built) < 0.0) == GridLevel.isOpen(c, built);
        Assert.assertEq(expected = true, List.forAll(isMatching, cells()))

    /// 床の中心を結ぶ道から、上下左右へ 0.34 マスずれても壁に当たらない。
    @Test
    def testWallLineLeavesRoomAroundThePath(): Unit \ Assert =
        let hasRoom = built -> {
            let start = GridLevel.hallsOf(built) |> List.head |> Option.map(h -> h#center) |> Option.getWithDefault((0, 0));
            let reach = GridLevel.exploreFrom({ columns = 40, rows = 40, canStep = (_, to) -> GridLevel.isOpen(to, built) }, start);
            floorOf(built) |> List.forAll(c -> {
                let x = Int32.toFloat64(fst(c)) + 0.5;
                let y = Int32.toFloat64(snd(c)) + 0.5;
                let isFree = (px, py) -> ((0.34, 0.0) :: (-0.34, 0.0) :: (0.0, 0.34) :: (0.0, -0.34) :: Nil) |> List.forAll(d -> GridLevel.signedDistanceAt(px + fst(d), py + snd(d), built) < 0.0);
                let midway = match GridLevel.pathTo(c, reach) |> Option.map(List.reverse) {
                    case Some(_ :: previous :: _) => isFree((x + Int32.toFloat64(fst(previous)) + 0.5) / 2.0, (y + Int32.toFloat64(snd(previous)) + 0.5) / 2.0)
                    case _ => true
                };
                isFree(x, y) and midway
            })
        };
        Assert.assertEq(expected = Nil, List.range(1, 41) |> List.filter(seed -> not hasRoom(cave(seed))))

    @Test
    def testSameSeedSameCave(): Unit \ Assert =
        Assert.assertEq(expected = (true, false), (floorOf(cave(5)) == floorOf(cave(5)), floorOf(cave(5)) == floorOf(cave(6))))

    @Test
    def testTooSmallBoardHasNoCave(): Unit \ Assert =
        let built = GridLevel.buildCave(GridLevel.caveSettings(6, 6, 1));
        Assert.assertEq(expected = (0, false), (List.length(GridLevel.hallsOf(built)), GridLevel.isOpen((3, 3), built)))

    @Test
    def testPathGoesAroundTheWall(): Unit \ Assert =
        let reach = GridLevel.exploreFrom(stepsOn("..." :: ".#." :: ".#." :: Nil), (0, 2));
        Assert.assertEq(expected = Some((0, 2) :: (0, 1) :: (0, 0) :: (1, 0) :: (2, 0) :: (2, 1) :: (2, 2) :: Nil), GridLevel.pathTo((2, 2), reach))

    @Test
    def testDistancesCountSteps(): Unit \ Assert =
        let reach = GridLevel.exploreFrom(stepsOn("..#." :: Nil), (0, 0));
        Assert.assertEq(expected = (Some(0), Some(1), None, None), (GridLevel.distanceTo((0, 0), reach), GridLevel.distanceTo((1, 0), reach), GridLevel.distanceTo((3, 0), reach), GridLevel.distanceTo((9, 9), reach)))

    @Test
    def testFarthestIsTheDeepestCell(): Unit \ Assert =
        Assert.assertEq(expected = (3, 1), GridLevel.farthestOf(GridLevel.exploreFrom(stepsOn("...." :: "###." :: Nil), (0, 0))))

    @Test
    def testStartOutsideTheBoardReachesNothing(): Unit \ Assert =
        Assert.assertEq(expected = GridLevel.Problem.Unreachable((0, 0)) :: Nil, GridLevel.check(stepsOn(".." :: Nil), (5, 5), { cell = (0, 0), needsReturn = false } :: Nil))

    /// 右へだけ進める段差。戻れなくてよい所は問題に数えない。
    @Test
    def testOneWayDropIsAProblemOnlyWhenReturnIsNeeded(): Unit \ Assert =
        let steps = { columns = 4, rows = 1, canStep = (origin, to) -> not (fst(origin) == 2 and fst(to) == 1) };
        let problems = needsReturn -> GridLevel.check(steps, (0, 0), { cell = (3, 0), needsReturn = needsReturn } :: Nil);
        Assert.assertEq(expected = (GridLevel.Problem.NoWayBack((3, 0)) :: Nil, Nil), (problems(true), problems(false)))

    // ── 壁の線 ──

    def areaOf(polygon: List[GridLevel.Point]): Float64 =
        List.zip(polygon, List.append(List.drop(1, polygon), List.take(1, polygon)))
            |> List.foldLeft((sum, e) -> { let ((ax, ay), (bx, by)) = e; sum + (ax * by - bx * ay) / 2.0 }, 0.0)

    /// 床と岩の多角形を合わせると、盤の広さとちょうど同じになる（重なりもすき間も無い）。
    @Test
    def testFloorAndRockFillTheBoard(): Unit \ Assert =
        let outline = GridLevel.outlineOf(2, cave(7));
        let areas = List.append(outline#floor, outline#rock) |> List.map(areaOf);
        Assert.assertEq(expected = (true, true), (List.forAll(a -> a >= 0.0, areas), Float64.abs(List.foldLeft((a, b) -> a + b, 0.0, areas) - 1600.0) < 1.0e-6))

    /// 壁の線はどこも途切れず、輪になって閉じる。
    @Test
    def testWallsCloseIntoLoops(): Unit \ Assert =
        let isClosed = seed -> {
            let walls = GridLevel.outlineOf(2, cave(seed))#walls;
            (walls |> List.map(w -> w#a) |> List.toSet) == (walls |> List.map(w -> w#b) |> List.toSet)
        };
        Assert.assertEq(expected = Nil, List.range(1, 21) |> List.filter(seed -> not isClosed(seed)))

    /// outward は岩の側を向く。
    @Test
    def testOutwardPointsIntoTheRock(): Unit \ Assert =
        let built = cave(7);
        let isRight = (w: GridLevel.Wall) -> {
            let middle = side -> (fst(w#a) + fst(w#b)) / 2.0 + side * fst(w#outward);
            let across = side -> (snd(w#a) + snd(w#b)) / 2.0 + side * snd(w#outward);
            GridLevel.signedDistanceAt(middle(0.1), across(0.1), built) > GridLevel.signedDistanceAt(middle(-0.1), across(-0.1), built)
        };
        Assert.assertEq(expected = 0, GridLevel.outlineOf(2, built)#walls |> List.count(w -> not isRight(w)))
}
