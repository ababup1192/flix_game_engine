/// マス目の間取りを作り、歩けるか調べる。重ならない部屋、部屋をつなぐ通路、広間のある洞窟、段差や一方通行のある経路。
pub mod Plugin.GridLevel {
    use fge::{Noise, PortableMath, Sort}

    /// マス（横, 縦）。左上が (0, 0)。
    pub type alias Cell = (Int32, Int32)

    /// マスの長方形。x, y = 左上のマス・width, height = マスの数。
    pub type alias Rect = { x = Int32, y = Int32, width = Int32, height = Int32 }

    /// 部屋の種類。count = 置く数・width, height = マスの数の範囲（両端を含む）。
    pub type alias RoomKind = { count = Int32, width = (Int32, Int32), height = (Int32, Int32) }

    /// 部屋の置き方。kinds = 大きい順・gap = 部屋どうしの間に空けるマス・border = 盤の端に残すマス。
    pub type alias RoomSettings = { columns = Int32, rows = Int32, kinds = List[RoomKind], gap = Int32, border = Int32, seed = Int32 }

    /// 洞窟の作り方。halls = 広間の数・hallRadius = 広間の半径の範囲・passage = 通路の幅・
    /// loops = 行き止まりを減らす近道の数・roughness = 壁のゆがみ（0.0 = なめらか・1.0 = 自然な岩）。長さの単位はマス。
    pub type alias CaveSettings = { columns = Int32, rows = Int32, halls = Int32, hallRadius = (Float64, Float64), passage = Float64, loops = Int32, roughness = Float64, seed = Int32 }

    /// 洞窟の広間。center は必ず床。
    pub type alias Hall = { center = Cell, radius = Float64 }

    // open, field = 行優先・field = マスの中心での壁までの距離（床の側が負）。
    enum Carved { case Carved({ columns = Int32, rows = Int32, open = Vector[Bool], field = Vector[Float64], halls = List[Hall] }) }

    /// buildCave の結果。
    pub type alias Cave = Carved

    /// 歩き方。canStep(今のマス, 隣のマス) = 移れるか。盤の外は渡らない。隣は上下左右の 4 つ。
    pub type alias Steps = { columns = Int32, rows = Int32, canStep = (Cell, Cell) -> Bool }

    // parents = 1 つ前のマスの番号（始点は自分・着かない所は -1）・distances = 歩数（着かない所は -1）・last = 一番遠いマス。
    enum Explored { case Explored({ columns = Int32, rows = Int32, parents = Vector[Int32], distances = Vector[Int32], last = Cell }) }

    /// exploreFrom の結果。
    pub type alias Reach = Explored

    /// 着けないと困る場所。needsReturn = 始点へ戻れることも要るか。
    pub type alias Required = { cell = Cell, needsReturn = Bool }

    pub enum Problem with Eq, ToString {
        /// 始点から着けない。
        case Unreachable(Cell)
        /// 着けるが、始点へ戻れない。
        case NoWayBack(Cell)
    }

    // 床のマスの中心から壁の線までに、必ず空ける広さ（マス）。
    def wallRoom(): Float64 = 0.35

    // 1 種類の部屋を置くのをあきらめるまでの回数。
    def attempts(): Int32 = 900

    /// 重ならない部屋を置く（後から置いた物が先頭）。盤が狭いと count の合計より少なくなるので、数を確かめて使う。
    pub def placeRooms(s: RoomSettings): List[Rect] =
        def place(kind, t, rest, count, rooms) =
            if (rest <= 0 or count <= 0) (t, rooms)
            else {
                let width = between(kind#width, t, 1, s#seed);
                let height = between(kind#height, t, 2, s#seed);
                let freeX = s#columns - 2 * s#border - width;
                let freeY = s#rows - 2 * s#border - height;
                let room = { x = s#border + pick(freeX, t, 3, s#seed), y = s#border + pick(freeY, t, 4, s#seed), width = width, height = height };
                if (width <= 0 or height <= 0 or freeX < 0 or freeY < 0 or List.exists(isTooClose(s#gap, room), rooms)) place(kind, t + 1, rest - 1, count, rooms)
                else place(kind, t + 1, rest - 1, count - 1, room :: rooms)
            };
        List.foldLeft((acc, kind) -> { let (t, rooms) = acc; place(kind, t, attempts(), kind#count, rooms) }, (0, Nil), s#kinds) |> snd

    def isTooClose(gap: Int32, a: Rect, b: Rect): Bool =
        a#x < b#x + b#width + gap and b#x < a#x + a#width + gap and a#y < b#y + b#height + gap and b#y < a#y + a#height + gap

    /// 長方形の真ん中のマス。
    pub def centerOf(r: Rect): Cell = (r#x + r#width / 2, r#y + r#height / 2)

    /// 長方形の中のマスの全部。
    pub def cellsOf(r: Rect): List[Cell] =
        List.range(r#y, r#y + r#height) |> List.flatMap(y -> List.range(r#x, r#x + r#width) |> List.map(x -> (x, y)))

    /// 点をつなぐ組（points の番号）。近い所から順に全部をつなぎ、つないでいない近い組を loops 本足す。
    pub def linksOf(loops: Int32, points: Vector[Cell]): List[(Int32, Int32)] = region rc {
        let n = Vector.length(points);
        let distance = (a, b) -> {
            let (ax, ay) = Vector.get(a, points);
            let (bx, by) = Vector.get(b, points);
            Int32.abs(ax - bx) + Int32.abs(ay - by)
        };
        // nearest = つながった側で一番近い点（自分がつながったら -1）。
        let nearest = Array.repeat(rc, n, 0);
        let joined = MutList.empty(rc);
        def closest(k, best) =
            if (k >= n) best
            else {
                let origin = Array.get(k, nearest);
                if (origin < 0) closest(k + 1, best)
                else {
                    let found = (distance(origin, k), origin, k);
                    closest(k + 1, match best { case Some(b) if b < found => best case _ => Some(found) })
                }
            };
        def grow() = match closest(0, None) {
            case None => ()
            case Some((_, a, b)) =>
                MutList.push((a, b), joined);
                Array.put(-1, b, nearest);
                foreach (k <- List.range(0, n)) {
                    let origin = Array.get(k, nearest);
                    if (origin >= 0 and (distance(b, k), b) < (distance(origin, k), origin)) Array.put(b, k, nearest) else ()
                };
                grow()
        };
        if (n > 0) Array.put(-1, 0, nearest) else ();
        grow();
        let tree = MutList.toList(joined);
        let used = tree |> List.map(e -> { let (a, b) = e; (Int32.min(a, b), Int32.max(a, b)) }) |> List.toSet;
        let extra =
            if (loops <= 0) Nil
            else List.range(0, n) |> List.flatMap(a -> List.range(a + 1, n) |> List.filter(b -> not Set.memberOf((a, b), used)) |> List.map(b -> (distance(a, b), a, b)))
                |> Sort.sortStable |> List.take(loops) |> List.map(e -> { let (_, a, b) = e; (a, b) });
        List.append(tree, extra)
    }

    /// a から b への、直角に 1 回曲がる通路（2 つの長方形）。width = 通路の幅・horizontalFirst = 先に横へ進むか。
    pub def corridorOf(width: Int32, horizontalFirst: Bool, a: Cell, b: Cell): List[Rect] =
        let (ax, ay) = a;
        let (bx, by) = b;
        let side = (width - 1) / 2;
        let line = (x0, y0, x1, y1) -> { x = Int32.min(x0, x1) - side, y = Int32.min(y0, y1) - side, width = Int32.abs(x0 - x1) + width, height = Int32.abs(y0 - y1) + width };
        if (horizontalFirst) line(ax, ay, bx, ay) :: line(bx, ay, bx, by) :: Nil
        else line(ax, ay, ax, by) :: line(ax, by, bx, by) :: Nil

    /// よく使う洞窟の設定。広間の数は盤の広さに合わせる。
    pub def caveSettings(columns: Int32, rows: Int32, seed: Int32): CaveSettings =
        { columns = columns, rows = rows, halls = Int32.max(3, columns * rows / 220), hallRadius = (3.4, 6.8), passage = 2.8, loops = 2, roughness = 1.0, seed = seed }

    // 通路の 1 区間（ax, ay → bx, by）。half = 幅の半分。
    type alias Segment = { ax = Float64, ay = Float64, bx = Float64, by = Float64, half = Float64 }

    // 円。広間は 3 つの円を重ねた形にする。
    type alias Disc = { x = Float64, y = Float64, radius = Float64 }

    /// 広間と、曲がった通路でできた洞窟。床は必ず 1 つにつながる。盤の端の 2 マスは岩のまま残す。
    /// 盤が狭いと広間は halls より少なくなるので、hallsOf の数を確かめて使う。
    pub def buildCave(s: CaveSettings): Cave = region rc {
        let halls = placeHalls(s);
        let centers = halls |> List.map(h -> (floorOf(h#x), floorOf(h#y))) |> List.toVector;
        let segments = linksOf(s#loops, centers) |> List.flatMap(e -> { let (a, b) = e; passageOf(s, a, b, Vector.get(a, centers), Vector.get(b, centers)) });
        let discs = halls |> List.zipWithIndex |> List.flatMap(e -> { let (k, h) = e; lobesOf(k, h, s#seed) }) |> List.toVector;
        let lines = List.toVector(segments);
        let total = s#columns * s#rows;
        let field = Array.init(rc, at -> shapeAt(s, discs, lines, Int32.toFloat64(Int32.remainder(at, s#columns)) + 0.5, Int32.toFloat64(at / s#columns) + 0.5), total);
        let isInside = (x, y) -> x >= 2 and y >= 2 and x < s#columns - 2 and y < s#rows - 2;
        let open = Array.init(rc, at -> isInside(Int32.remainder(at, s#columns), at / s#columns) and Array.get(at, field) < 0.0, total);
        // WhyNot: ゆがみを足した形だけに任せない。通路が細い所で切れて、奥の広間へ行けなくなる。
        segments |> List.forEach(q -> {
            let steps = 1 + floorOf(4.0 * lengthOf(q#bx - q#ax, q#by - q#ay));
            foreach (k <- List.range(0, steps + 1)) {
                let t = Int32.toFloat64(k) / Int32.toFloat64(steps);
                let x = floorOf(q#ax + (q#bx - q#ax) * t);
                let y = floorOf(q#ay + (q#by - q#ay) * t);
                foreach (dy <- List.range(0, 2); dx <- List.range(0, 2)) if (isInside(x + dx, y + dy)) Array.put(true, (y + dy) * s#columns + x + dx, open) else ()
            }
        });
        smooth(s#columns, s#rows, open);
        smooth(s#columns, s#rows, open);
        centers |> Vector.forEach(c -> Array.put(true, snd(c) * s#columns + fst(c), open));
        let shaped = Array.toVector(open);
        let isFloor = c -> Vector.get(snd(c) * s#columns + fst(c), shaped);
        let connected = if (Vector.isEmpty(centers)) Vector.map(_ -> false, shaped) else {
            let Explored.Explored(e) = exploreFrom({ columns = s#columns, rows = s#rows, canStep = (_, to) -> isFloor(to) }, Vector.get(0, centers));
            Vector.map(d -> d >= 0, e#distances)
        };
        let isConnected = (x, y) -> x >= 0 and y >= 0 and x < s#columns and y < s#rows and Vector.get(y * s#columns + x, connected);
        let isBesideFloor = at -> {
            let x = Int32.remainder(at, s#columns);
            let y = at / s#columns;
            let isRowConnected = row -> isConnected(x - 1, row) or isConnected(x, row) or isConnected(x + 1, row);
            isRowConnected(y - 1) or isRowConnected(y) or isRowConnected(y + 1)
        };
        // 床と岩の分かれ方に、距離の正負を合わせる。
        // WhyNot: 正負だけを合わせない。壁の線が床の中心のすぐ横を通り、道の上を歩く人が壁に引っかかる。
        let signed = Vector.init(at -> {
            let v = Array.get(at, field);
            if (Vector.get(at, connected)) Float64.min(0.0 - wallRoom(), v)
            else if (isBesideFloor(at)) Float64.max(0.1, Float64.min(1.0 - wallRoom(), v))
            else Float64.max(0.1, v)
        }, total);
        Carved.Carved({ columns = s#columns, rows = s#rows, open = connected, field = signed,
                        halls = List.zip(Vector.toList(centers), halls) |> List.map(e -> { center = fst(e), radius = snd(e)#radius }) })
    }

    /// 洞窟のマスが床か（盤の外は岩）。
    pub def isOpen(cell: Cell, cave: Cave): Bool =
        let Carved.Carved(c) = cave;
        let (x, y) = cell;
        x >= 0 and y >= 0 and x < c#columns and y < c#rows and Vector.get(y * c#columns + x, c#open)

    /// 広間（1 つ目と 2 つ目が大きい）。始点・宝・敵の置き場に使う。
    pub def hallsOf(cave: Cave): List[Hall] =
        let Carved.Carved(c) = cave;
        c#halls

    /// 壁までのおよその距離（マス）。床の側が負、岩の側が正、壁の線が 0。x, y はマスの単位で、マス (2, 3) の中心は (2.5, 3.5)。
    /// 床のマスの中心と、隣り合う中心を結ぶ線は、壁の線から 0.35 マス以上離れている。体の半径がそれより小さければ、pathTo の道をそのまま歩ける。
    /// 壁ぎわの色や高さ、小物を壁から離すのに使う。壁の線そのものは outlineOf で引く。
    pub def signedDistanceAt(x: Float64, y: Float64, cave: Cave): Float64 =
        let Carved.Carved(c) = cave;
        let i = floorOf(x - 0.5);
        let j = floorOf(y - 0.5);
        let s = Float64.max(0.0, Float64.min(1.0, x - 0.5 - Int32.toFloat64(i)));
        let t = Float64.max(0.0, Float64.min(1.0, y - 0.5 - Int32.toFloat64(j)));
        let x0 = clampTo(i, c#columns);
        let x1 = clampTo(i + 1, c#columns);
        let y0 = clampTo(j, c#rows) * c#columns;
        let y1 = clampTo(j + 1, c#rows) * c#columns;
        (Vector.get(y0 + x0, c#field) * (1.0 - s) + Vector.get(y0 + x1, c#field) * s) * (1.0 - t) +
            (Vector.get(y1 + x0, c#field) * (1.0 - s) + Vector.get(y1 + x1, c#field) * s) * t

    /// 点（マスの単位）。
    pub type alias Point = (Float64, Float64)

    /// 壁の線の 1 本。a から b へ進む時、床はいつも同じ側にある。outward = 床から岩へ向かう向き（長さ 1）。
    pub type alias Wall = { a = Point, b = Point, outward = Point }

    /// 洞窟を上から見た形。floor, rock = 床と岩を分けた多角形（重ならず、すき間も無い）・walls = その境目。
    pub type alias Outline = { floor = List[List[Point]], rock = List[List[Point]], walls = List[Wall] }

    /// 壁の線（signedDistanceAt が 0 の所）をなぞって、床・岩の多角形と壁の線を返す。1 マスを縦横 divisions 個に分けて調べる（2 で十分なめらか）。
    /// 2D は多角形をそのまま塗る。3D は floor を床、walls を立てて壁の面と当たり、rock を持ち上げて岩の上の面にする。
    /// 隣り合う線の端の点は同じ値なので、点ごとに高さやゆがみを決めれば、面の間にすき間は出ない。
    pub def outlineOf(divisions: Int32, cave: Cave): Outline =
        let Carved.Carved(c) = cave;
        let n = Int32.max(1, divisions);
        let width = c#columns * n;
        let height = c#rows * n;
        let at = k -> Int32.toFloat64(k) / Int32.toFloat64(n);
        let samples = Vector.init(k -> signedDistanceAt(at(Int32.remainder(k, width + 1)), at(k / (width + 1)), cave), (width + 1) * (height + 1));
        let corner = (i, j) -> ((at(i), at(j)), Vector.get(j * (width + 1) + i, samples));
        List.range(0, width * height) |> List.foldLeft((whole, k) -> {
            let i = Int32.remainder(k, width);
            let j = k / width;
            let square = squareOf(Vector#{corner(i, j), corner(i + 1, j), corner(i + 1, j + 1), corner(i, j + 1)});
            { floor = List.append(square#floor, whole#floor), rock = List.append(square#rock, whole#rock), walls = List.append(square#walls, whole#walls) }
        }, { floor = Nil, rock = Nil, walls = Nil })

    // 四角 1 つ分の床・岩・壁の線。corners は 1 周の順。
    // WhyNot: 床の角が斜めに向かい合う時、床の方をつなげない。人が通れない細いすき間ができる。
    def squareOf(corners: Vector[(Point, Float64)]): Outline =
        let corner = k -> Vector.get(Int32.modulo(k, 4), corners);
        let isFloor = k -> snd(corner(k)) < 0.0;
        // 角 k - 1 と角 k の間で、壁の線が横切る点。
        let crossing = k -> if (isFloor(k)) crossingOf(corner(k), corner(k - 1)) else crossingOf(corner(k - 1), corner(k));
        let starts = List.range(0, 4) |> List.filter(k -> isFloor(k) and not isFloor(k - 1));
        // 床の角が続く数だけ進んだ、次の岩の角。
        let endOf = k -> if (not isFloor(k + 1)) k + 1 else if (not isFloor(k + 2)) k + 2 else k + 3;
        let whole = List.range(0, 4) |> List.map(k -> fst(corner(k)));
        let floor =
            if (List.isEmpty(starts)) (if (isFloor(0)) whole :: Nil else Nil)
            else starts |> List.map(k -> crossing(k) :: List.append(List.range(k, endOf(k)) |> List.map(m -> fst(corner(m))), crossing(endOf(k)) :: Nil));
        let rock = List.range(0, 4) |> List.flatMap(k ->
            List.append(if (isFloor(k) != isFloor(k - 1)) crossing(k) :: Nil else Nil, if (isFloor(k)) Nil else fst(corner(k)) :: Nil));
        { floor = floor, rock = if (List.isEmpty(rock)) Nil else rock :: Nil, walls = starts |> List.filterMap(k -> wallOf(crossing(endOf(k)), crossing(k))) }

    // WhyNot: 渡された順に混ぜない。隣の四角と逆の順に計算すると端の点が少しずれ、面の間にすき間が出る。
    def crossingOf(floor: (Point, Float64), rock: (Point, Float64)): Point =
        let ((fx, fy), fd) = floor;
        let ((rx, ry), rd) = rock;
        let t = fd / (fd - rd);
        (fx + (rx - fx) * t, fy + (ry - fy) * t)

    def wallOf(a: Point, b: Point): Option[Wall] =
        let dx = fst(b) - fst(a);
        let dy = snd(b) - snd(a);
        let length = lengthOf(dx, dy);
        if (length <= 0.0) None else Some({ a = a, b = b, outward = (dy / length, (0.0 - dx) / length) })

    // 前の 3 分の 1 は大きい広間、残りは小さい広間。
    def placeHalls(s: CaveSettings): List[Disc] =
        let (low, high) = s#hallRadius;
        let border = 2.5;
        // misses = 続けて置けなかった回数。場所が無い時は、広間を少しずつ小さくして試す。
        def loop(t, misses, count, halls) =
            if (t >= attempts() or count >= s#halls) List.reverse(halls)
            else {
                let share = if (count < Int32.max(1, s#halls / 3)) 0.7 + 0.3 * random(t, 1, s#seed) else 0.55 * random(t, 1, s#seed);
                let radius = Float64.max(low * 0.8, (low + (high - low) * share) * (1.0 - 0.003 * Int32.toFloat64(misses)));
                let freeX = Int32.toFloat64(s#columns) - 2.0 * (radius + border);
                let freeY = Int32.toFloat64(s#rows) - 2.0 * (radius + border);
                let hall = { x = border + radius + freeX * random(t, 2, s#seed), y = border + radius + freeY * random(t, 3, s#seed), radius = radius };
                let isFree = List.forAll(h -> lengthOf(h#x - hall#x, h#y - hall#y) > h#radius + radius + 1.6, halls);
                if (freeX < 0.0 or freeY < 0.0 or not isFree) loop(t + 1, misses + 1, count, halls) else loop(t + 1, 0, count + 1, hall :: halls)
            };
        loop(0, 0, 0, Nil)

    // WhyNot: 広間を 1 つの円にしない。ゆがめても丸い部屋に見える。
    def lobesOf(k: Int32, hall: Disc, seed: Int32): List[Disc] =
        let lobe = (n, share) -> {
            let dx = random(k, 20 + n, seed) - 0.5;
            let dy = random(k, 30 + n, seed) - 0.5;
            let length = Float64.max(0.001, lengthOf(dx, dy));
            let away = hall#radius * (1.0 - share);
            { x = hall#x + dx / length * away, y = hall#y + dy / length * away, radius = hall#radius * share }
        };
        { radius = hall#radius * 0.62 | hall } :: lobe(1, 0.52 + 0.1 * random(k, 11, seed)) :: lobe(2, 0.38 + 0.14 * random(k, 12, seed)) :: Nil

    // 途中の 2 点を横へずらした、曲がった通路。
    def passageOf(s: CaveSettings, a: Int32, b: Int32, origin: Cell, to: Cell): List[Segment] =
        let ax = Int32.toFloat64(fst(origin)) + 0.5;
        let ay = Int32.toFloat64(snd(origin)) + 0.5;
        let bx = Int32.toFloat64(fst(to)) + 0.5;
        let by = Int32.toFloat64(snd(to)) + 0.5;
        let key = a * 131 + b;
        let bend = n -> 0.44 * (random(key, 40 + n, s#seed) - 0.5);
        let middle = (n, t) -> (ax + (bx - ax) * t - (by - ay) * bend(n), ay + (by - ay) * t + (bx - ax) * bend(n));
        let points = (ax, ay) :: middle(1, 0.34) :: middle(2, 0.67) :: (bx, by) :: Nil;
        List.zip(points, List.drop(1, points)) |> List.zipWithIndex |> List.map(e -> {
            let (n, ((px, py), (qx, qy))) = e;
            { ax = px, ay = py, bx = qx, by = qy, half = s#passage * 0.5 * (0.75 + 0.6 * random(key, 50 + n, s#seed)) }
        })

    // 広間と通路までの距離に、ゆがみを足した値（負 = 床）。
    def shapeAt(s: CaveSettings, discs: Vector[Disc], segments: Vector[Segment], x: Float64, y: Float64): Float64 =
        let wave = (scale, offset, k) -> Noise.fbm(x * scale + offset, y * scale, 2, s#seed + k) - 0.5;
        let warpX = x + s#roughness * 3.6 * wave(0.15, 0.0, 101);
        let warpY = y + s#roughness * 3.6 * wave(0.15, 40.0, 102);
        let halls = Vector.foldLeft((d, c) -> smoothMin(d, lengthOf(warpX - c#x, warpY - c#y) - c#radius, 1.1), 99.0, discs);
        let all = Vector.foldLeft((d, q) -> smoothMin(d, distanceToSegment(warpX, warpY, q) - q#half, 0.9), halls, segments);
        all + s#roughness * (2.4 * wave(0.27, 80.0, 103) + 1.1 * wave(0.62, 120.0, 104))

    // 小さい方。差が k より小さい所は、角を付けずにつなぐ。
    def smoothMin(a: Float64, b: Float64, k: Float64): Float64 =
        let h = Float64.max(0.0, k - Float64.abs(a - b)) / k;
        Float64.min(a, b) - h * h * k * 0.25

    def distanceToSegment(x: Float64, y: Float64, q: Segment): Float64 =
        let dx = q#bx - q#ax;
        let dy = q#by - q#ay;
        let squared = Float64.max(1.0e-9, dx * dx + dy * dy);
        let t = Float64.max(0.0, Float64.min(1.0, ((x - q#ax) * dx + (y - q#ay) * dy) / squared));
        lengthOf(x - q#ax - dx * t, y - q#ay - dy * t)

    // 1 マスだけの柱を床に、1 マスだけの穴を岩にする。
    def smooth(columns: Int32, rows: Int32, open: Array[Bool, r]): Unit \ {Read[r], Write[r]} =
        let before = Array.toVector(open);
        foreach (y <- List.range(2, rows - 2); x <- List.range(2, columns - 2)) {
            let at = y * columns + x;
            let row = start -> bit(before, start) + bit(before, start + 1) + bit(before, start + 2);
            let count = row(at - columns - 1) + row(at - 1) + row(at + columns - 1);
            if (count >= 6) Array.put(true, at, open) else if (count <= 2) Array.put(false, at, open) else ()
        }

    def bit(cells: Vector[Bool], at: Int32): Int32 = if (Vector.get(at, cells)) 1 else 0

    /// start から歩ける所を全部調べる。1 回調べれば、距離も道も Reach から引ける。
    pub def exploreFrom(steps: Steps, start: Cell): Reach = explore(steps#columns, steps#rows, steps#canStep, start)

    def explore(columns: Int32, rows: Int32, canStep: (Cell, Cell) -> Bool, start: Cell): Reach = region rc {
        let total = Int32.max(0, columns) * Int32.max(0, rows);
        let parents = Array.repeat(rc, total, -1);
        let distances = Array.repeat(rc, total, -1);
        let queue = Array.repeat(rc, total, 0);
        let isIn = (x, y) -> x >= 0 and y >= 0 and x < columns and y < rows;
        let cellOf = at -> (Int32.remainder(at, columns), at / columns);
        def visit(head, tail) =
            if (head >= tail) tail
            else {
                let at = Array.get(head, queue);
                let here = cellOf(at);
                let (x, y) = here;
                let step = (count, nx, ny) -> {
                    let next = ny * columns + nx;
                    if (isIn(nx, ny) and Array.get(next, parents) < 0 and canStep(here, (nx, ny))) {
                        Array.put(at, next, parents);
                        Array.put(Array.get(at, distances) + 1, next, distances);
                        Array.put(next, count, queue);
                        count + 1
                    } else count
                };
                visit(head + 1, step(step(step(step(tail, x + 1, y), x - 1, y), x, y + 1), x, y - 1))
            };
        let last =
            if (not isIn(fst(start), snd(start))) start
            else {
                let at = snd(start) * columns + fst(start);
                Array.put(at, at, parents);
                Array.put(0, at, distances);
                Array.put(at, 0, queue);
                cellOf(Array.get(visit(0, 1) - 1, queue))
            };
        Explored.Explored({ columns = columns, rows = rows, parents = Array.toVector(parents), distances = Array.toVector(distances), last = last })
    }

    /// 始点からの歩数。着けない所は None。
    pub def distanceTo(cell: Cell, reach: Reach): Option[Int32] =
        let Explored.Explored(e) = reach;
        let (x, y) = cell;
        if (x < 0 or y < 0 or x >= e#columns or y >= e#rows) None
        else {
            let d = Vector.get(y * e#columns + x, e#distances);
            if (d < 0) None else Some(d)
        }

    /// 始点から cell までの一番短い道（両端を含む）。着けない所は None。
    pub def pathTo(cell: Cell, reach: Reach): Option[List[Cell]] =
        let Explored.Explored(e) = reach;
        def back(at, acc) = {
            let path = (Int32.remainder(at, e#columns), at / e#columns) :: acc;
            let previous = Vector.get(at, e#parents);
            if (previous == at) path else back(previous, path)
        };
        distanceTo(cell, reach) |> Option.map(_ -> back(snd(cell) * e#columns + fst(cell), Nil))

    /// 始点から一番遠いマス。出口や宝の置き場に使う。
    pub def farthestOf(reach: Reach): Cell =
        let Explored.Explored(e) = reach;
        e#last

    /// 間取りの問題の一覧（空なら遊べる）。required の順に並ぶ。
    pub def check(steps: Steps, start: Cell, required: List[Required]): List[Problem] =
        let out = exploreFrom(steps, start);
        let back = explore(steps#columns, steps#rows, (to, origin) -> steps#canStep(origin, to), start);
        required |> List.filterMap(r ->
            if (Option.isEmpty(distanceTo(r#cell, out))) Some(Problem.Unreachable(r#cell))
            else if (r#needsReturn and Option.isEmpty(distanceTo(r#cell, back))) Some(Problem.NoWayBack(r#cell))
            else None)

    def between(range: (Int32, Int32), a: Int32, b: Int32, seed: Int32): Int32 =
        let (low, high) = range;
        low + pick(high - low + 1, a, b, seed)

    // 0 以上 count 未満。count が 0 以下なら 0。
    def pick(count: Int32, a: Int32, b: Int32, seed: Int32): Int32 = if (count <= 0) 0 else floorOf(Noise.hash2Unit(a, b, seed) * Int32.toFloat64(count))

    def random(a: Int32, b: Int32, seed: Int32): Float64 = Noise.hash2Unit(a, b, seed)

    def lengthOf(x: Float64, y: Float64): Float64 = PortableMath.sqrt(x * x + y * y)

    def clampTo(v: Int32, count: Int32): Int32 = Int32.max(0, Int32.min(count - 1, v))

    // WhyNot: Float64.tryToInt32 を使わない。呼ぶたびに Option を作り、ブラウザで目立って遅い。
    def floorOf(v: Float64): Int32 =
        let down = Float64.floor(v);
        if (down >= -2147483648.0 and down <= 2147483647.0) Float64.truncateToInt32(down) else 0
}
