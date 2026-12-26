// use Plugin.GridLevel。間取りは初期化時に 1 回作り、結果を World か Res に持つ。
// 部屋と通路のダンジョンは GridLevelExample.dungeon(columns, rows, seed)、洞窟は GridLevelExample.cave(columns, rows, seed)。
// 返る floor にあるマスが床。壁・水・草の見た目と当たりはゲームで決める。
mod GridLevelExample {
    use Plugin.GridLevel

    /// floor = 床のマス・start, goal = 始めと終わり・route = その間の一番短い道・treasures = 宝や敵を置く場所。
    pub type alias Level = { floor = Set[GridLevel.Cell], start = GridLevel.Cell, goal = GridLevel.Cell, route = List[GridLevel.Cell], treasures = List[GridLevel.Cell] }

    /// 部屋を幅 2 の通路でつないだダンジョン。盤が狭くて作れない時は None。
    pub def dungeon(columns: Int32, rows: Int32, seed: Int32): Option[Level] = firstGood(20, seed, k -> {
        let kinds = { count = 2, width = (8, 11), height = (7, 9) } :: { count = 5, width = (5, 7), height = (4, 6) } :: Nil;
        let rooms = GridLevel.placeRooms({ columns = columns, rows = rows, kinds = kinds, gap = 2, border = 1, seed = k });
        let centers = rooms |> List.map(GridLevel.centerOf) |> List.toVector;
        let corridors = GridLevel.linksOf(1, centers) |> List.zipWithIndex |> List.flatMap(e -> {
            let (at, (a, b)) = e;
            GridLevel.corridorOf(2, Int32.remainder(at, 2) == 0, Vector.get(a, centers), Vector.get(b, centers))
        });
        let floor = List.append(rooms, corridors) |> List.flatMap(GridLevel.cellsOf) |> List.toSet;
        if (List.length(rooms) < 5) None else levelOf(columns, rows, floor, Vector.toList(centers))
    })

    /// 広間のある洞窟。
    pub def cave(columns: Int32, rows: Int32, seed: Int32): Option[Level] = firstGood(20, seed, k -> {
        let built = GridLevel.buildCave(GridLevel.caveSettings(columns, rows, k));
        let floor = GridLevel.cellsOf({ x = 0, y = 0, width = columns, height = rows }) |> List.filter(c -> GridLevel.isOpen(c, built)) |> List.toSet;
        if (List.length(GridLevel.hallsOf(built)) < 3) None else levelOf(columns, rows, floor, GridLevel.hallsOf(built) |> List.map(h -> h#center))
    })

    // 1 つ目の場所から始め、一番遠い所を終わりにする。
    def levelOf(columns: Int32, rows: Int32, floor: Set[GridLevel.Cell], places: List[GridLevel.Cell]): Option[Level] =
        List.head(places) |> Option.flatMap(start -> {
            // 段差や一方通行があるゲームは、canStep で今のマスの高さと隣のマスの高さを比べる。
            let steps = { columns = columns, rows = rows, canStep = (_, next) -> Set.memberOf(next, floor) };
            let reach = GridLevel.exploreFrom(steps, start);
            let goal = GridLevel.farthestOf(reach);
            let problems = GridLevel.check(steps, start, places |> List.map(c -> { cell = c, needsReturn = true }));
            if (not List.isEmpty(problems)) None
            else GridLevel.pathTo(goal, reach) |> Option.map(route -> { floor = floor, start = start, goal = goal, route = route, treasures = List.drop(1, places) })
        })

    // 条件を満たすまで seed を 1 ずつずらす。
    def firstGood(tries: Int32, seed: Int32, build: Int32 -> Option[Level]): Option[Level] =
        if (tries <= 0) None
        else match build(seed) {
            case Some(level) => Some(level)
            case None => firstGood(tries - 1, seed + 1, build)
        }
}
