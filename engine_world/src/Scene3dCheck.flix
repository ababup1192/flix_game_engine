// Scene3dCheck — 3D の部屋の見た目（置いた物）と当たり（CollisionWorld3d）の食い違いと、外への抜け穴を調べる（純粋）。
// ゲームのテストが `Assert.assertEq(expected = Nil, Scene3dCheck.check(..))` の 1 行で呼び、置き直すたびに止まる。
// 体が当たりに掛かるかは、歩く時と同じ CharacterBody3d.overlapDepth（カプセル × 向きのある箱・段の高さより下は見ない）で見る。
// WhyNot: lint にしない — 配置は Doc の値からコードで作るので、ソースを読む検査には見えない。
// WhyNot: 重なり・浮きを拾わない — 見た目の磨きで、遊べなくなる不具合（見えない壁・通れる柵・抜け穴）とは重さが違う。
pub mod Scene3dCheck {

    /// 見つけた食い違い 1 つ（座標は m・0.01 に丸める）。
    /// InvisibleWall = 見た目の三角形がどれも掛からない当たりの箱（箱の真ん中）・
    /// PassableVisual = 立つ床の上で体の高さに掛かる見た目なのに、足元のどこかに体が当たりに掛からずに立てる物（置いた物の名前・名前が無ければ "#<渡した列の番号>"）・
    /// EscapeHole = start から体が歩いて当たりの箱の集まりの外へ出られる所（外へ出る手前の升の真ん中・高さは start。当たりの箱が 1 つも無ければ start）。
    pub enum Problem with Eq, Order, ToString {
        case InvisibleWall(Float64, Float64, Float64)
        case PassableVisual(String)
        case EscapeHole(Float64, Float64, Float64)
    }

    /// visible（見た目）と world（当たり）と body（歩く体）と start（体の足の位置）を照らした食い違い。
    /// 並びは InvisibleWall（箱の来た順）→ PassableVisual（物の来た順・同じ名前は 1 つ）→ EscapeHole（最初に見つけた 1 つ）。
    /// 抜け穴は start の高さの 1 階分を見る（段の高さを超える所は上らない）。start が当たりの箱に埋まっている時は EscapeHole(start)（遊び始めに動けない配置を緑にしない）。
    pub def check(visible: List[Scene3d.Instance3d], world: CollisionWorld3d.CollisionWorld3d, body: CharacterBody3d.Settings, start: Vec3.Vec3): List[Problem] =
        let boxes = CollisionWorld3d.boxes(world) |> List.map(b -> (b, aabbOfBox(b)));
        if (List.isEmpty(boxes)) (if (List.isEmpty(visible)) Nil else escapeAt(start) :: Nil)
        else List.flatten(invisibleWalls(visible, boxes) :: passableVisuals(visible, world, boxes, body) :: escapeHoles(world, boxes, body, start) :: Nil)

    // ── 箱の形 ──

    /// 軸にそろった箱 (min, max)。
    type alias Aabb = { min = Vec3.Vec3, max = Vec3.Vec3 }

    def aabbOfBox(b: CollisionShape3d.Box3d): Aabb = aabbOfPoints(CollisionShape3d.cornersOfBox(b))

    def aabbOfPoints(ps: List[Vec3.Vec3]): Aabb =
        let bounds = Mesh3d.boundsOfPoints(ps);
        { min = bounds#min, max = bounds#max }

    def overlaps(a: Aabb, b: Aabb): Bool =
        a#min#x <= b#max#x and b#min#x <= a#max#x and a#min#y <= b#max#y and b#min#y <= a#max#y and a#min#z <= b#max#z and b#min#z <= a#max#z

    def grown(a: Aabb, d: Float64): Aabb =
        { min = Vec3.v3(a#min#x - d, a#min#y - d, a#min#z - d), max = Vec3.v3(a#max#x + d, a#max#y + d, a#max#z + d) }

    /// 0.01 m に丸める（-0.0 は 0.0 に）。
    def round2(x: Float64): Float64 = Float64.round(x * 100.0) / 100.0 + 0.0

    def escapeAt(p: Vec3.Vec3): Problem = Problem.EscapeHole(round2(p#x), round2(p#y), round2(p#z))

    /// 体（足が feet の高さ）を p の xz に立たせると、段の高さより上で当たりの箱に食い込むか。
    def isBlocked(world: CollisionWorld3d.CollisionWorld3d, body: CharacterBody3d.Settings, feet: Float64, p: Vec3.Vec3): Bool =
        CharacterBody3d.overlapDepth(world, Nil, body, CharacterBody3d.bodyAt(Vec3.v3(p#x, feet, p#z))) > 0.0

    // ── 見えない壁 ──

    /// 三角形の索引の升の幅（m）。
    def triangleCell(): Float64 = 1.0

    /// 箱と三角形が掛かるとみなす隙間（m）。
    // WhyNot: 隙間を 0 にしない — 壁の箱を見た目の面とぴったり同じ所に置くと、丸めで掛からない側に落ちる。
    def touchGap(): Float64 = 0.02

    /// world の三角形 1 枚（頂点 3 つ・面の向き（長さ 1。外から見て時計回りが表）・AABB）。
    type alias Triangle = { a = Vec3.Vec3, b = Vec3.Vec3, c = Vec3.Vec3, normal = Vec3.Vec3, bounds = Aabb }

    def invisibleWalls(visible: List[Scene3d.Instance3d], boxes: List[(CollisionShape3d.Box3d, Aabb)]): List[Problem] = region rc {
        let cells: MutMap[(Int32, Int32), MutList[Triangle, rc], rc] = MutMap.empty(rc);
        visible |> List.forEach(i -> List.forEach(addTriangle(rc, cells), trianglesOf(i)));
        boxes |> List.filterMap(match (b, a) -> if (isCovered(cells, a)) None
                                                else Some(Problem.InvisibleWall(round2(b#center#x), round2(b#center#y), round2(b#center#z))))
    }

    /// i の world の三角形（骨つきは姿勢を当てない形のまま）。
    def trianglesOf(i: Scene3d.Instance3d): List[Triangle] =
        let f = Scene3d.instanceFieldsOf(i);
        let p = Mesh3d.positions(f#mesh);
        let ix = Mesh3d.indices(f#mesh);
        let at = (k: Int32) -> { let v = Vector.get(k, ix) * 3; Mat4.apply(f#world, Vec3.v3(Vector.get(v, p), Vector.get(v + 1, p), Vector.get(v + 2, p))) };
        List.range(0, Vector.length(ix) / 3) |> List.map(t -> {
            let (a, b, c) = (at(t * 3), at(t * 3 + 1), at(t * 3 + 2));
            { a = a, b = b, c = c, normal = Vec3.normalized(Vec3.cross(Vec3.sub(b, a), Vec3.sub(c, a))), bounds = aabbOfPoints(a :: b :: c :: Nil) }
        })

    def cellIndexOf(x: Float64): Int32 = Float64.floor(x / triangleCell()) |> Float64.tryToInt32 |> Option.getWithDefault(0)

    def addTriangle(rc: Region[r], cells: MutMap[(Int32, Int32), MutList[Triangle, r], r], t: Triangle): Unit \ Read[r] + Write[r] =
        foreach (ix <- List.range(cellIndexOf(t#bounds#min#x), cellIndexOf(t#bounds#max#x) + 1); iz <- List.range(cellIndexOf(t#bounds#min#z), cellIndexOf(t#bounds#max#z) + 1)) {
            let list = MutMap.getOrElsePut((ix, iz), MutList.empty(rc), cells);
            MutList.push(t, list)
        }

    /// 箱 a に見た目が掛かるか: 中を通る三角形か、箱の面の上で外を向く三角形が 1 枚でもある。
    // WhyNot: 三角形の AABB が掛かるだけで見えるとしない — 床の大きな三角形は、床に置いた見えない箱の底の面に必ず触れる。
    // WhyNot: 面の上の三角形が面に収まるかで見ない — 20 m の壁の 1 枚の四角を戸で切った壁の箱に当てると、どの箱の面にも収まらない。
    def isCovered(cells: MutMap[(Int32, Int32), MutList[Triangle, r], r], a: Aabb): Bool \ Read[r] + Write[r] =
        let outer = grown(a, touchGap());
        let inner = grown(a, 0.0 - touchGap());
        let hits = (t: Triangle) -> overlaps(t#bounds, outer) and (crossesInside(t, inner) or isOnOutwardFace(t, a));
        cellsOver(outer) |> List.exists(cell -> MutMap.get(cell, cells) |> Option.exists(MutList.exists(hits)))

    def cellsOver(a: Aabb): List[(Int32, Int32)] =
        List.range(cellIndexOf(a#min#x), cellIndexOf(a#max#x) + 1) |> List.flatMap(ix ->
            List.range(cellIndexOf(a#min#z), cellIndexOf(a#max#z) + 1) |> List.map(iz -> (ix, iz)))

    /// t の面が箱 a の中を通るか（a の角が面の両側にある）。床のように横たわる三角形は数えない（上と下の面の上で外を向く時だけ isOnOutwardFace で数える）。
    // WhyNot: 横たわる三角形を数えない — 床へ少し沈めて置いた見えない箱を、床の面（大きな 1 枚でもタイルでも）が横切るので見えると取り違える。
    def crossesInside(t: Triangle, a: Aabb): Bool =
        let empty = a#min#x > a#max#x or a#min#y > a#max#y or a#min#z > a#max#z;
        let lying = Float64.abs(t#normal#y) > 0.9;
        let sides = cornersOf(a) |> List.map(p -> Vec3.dot(t#normal, Vec3.sub(p, t#a)));
        not empty and overlaps(t#bounds, a) and not lying and List.exists(s -> s > 0.0, sides) and List.exists(s -> s < 0.0, sides)

    def cornersOf(a: Aabb): List[Vec3.Vec3] = Mesh3d.cornersOf({ min = a#min, max = a#max })

    /// t が箱 a の 6 つの面のどれかの上にあり（頂点が全部、面から touchGap の内）、その面の外を向くか。
    def isOnOutwardFace(t: Triangle, a: Aabb): Bool =
        let near = (v: Float64, plane: Float64) -> Float64.abs(v - plane) <= touchGap();
        let onX = (plane: Float64) -> near(t#a#x, plane) and near(t#b#x, plane) and near(t#c#x, plane);
        let onY = (plane: Float64) -> near(t#a#y, plane) and near(t#b#y, plane) and near(t#c#y, plane);
        let onZ = (plane: Float64) -> near(t#a#z, plane) and near(t#b#z, plane) and near(t#c#z, plane);
        (onX(a#max#x) and t#normal#x > 0.9) or (onX(a#min#x) and t#normal#x < -0.9)
            or (onY(a#max#y) and t#normal#y > 0.9) or (onY(a#min#y) and t#normal#y < -0.9)
            or (onZ(a#max#z) and t#normal#z > 0.9) or (onZ(a#min#z) and t#normal#z < -0.9)

    // ── 見えるのに通れる物 ──

    /// 同じ名前の物（glb の 1 つのノードの部品）は 1 つにまとめる（初めに見つけた順）。
    def passableVisuals(visible: List[Scene3d.Instance3d], world: CollisionWorld3d.CollisionWorld3d, boxes: List[(CollisionShape3d.Box3d, Aabb)], body: CharacterBody3d.Settings): List[Problem] = region rc {
        let byFloor: MutMap[Float64, BodyBoxes, rc] = MutMap.empty(rc);
        let boxesAt = (floor: Float64) -> match MutMap.get(floor, byFloor) {
            case Some(bb) => bb
            case None => { let bb = bodyBoxesOf(boxes, body, floor); MutMap.put(floor, bb, byFloor); bb }
        };
        visible |> List.mapWithIndex((k, i) -> (k, i)) |> List.filterMap(match (k, i) ->
            Scene3d.worldBoundsOf(i) |> Option.filter(b -> isPassable(world, boxesAt, body, i, { min = b#min, max = b#max })) |> Option.map(_ -> keyOf(k, i)))
            |> List.foldLeft((acc, key) -> if (Set.memberOf(key, fst(acc))) acc else (Set.insert(key, fst(acc)), key :: snd(acc)), (Set.empty(), Nil))
            |> snd |> List.reverse |> List.map(Problem.PassableVisual)
    }

    def keyOf(k: Int32, i: Scene3d.Instance3d): String =
        let name = Scene3d.instanceFieldsOf(i)#name;
        if (name == "") "#${k}" else name

    /// i（world の境界 b）が立つ床の上で体の高さ（段の上から頭まで）に掛かり、体の高さに i の三角形がある升のどこかに、体が当たりの箱に食い込まずに立てるか。
    def isPassable(world: CollisionWorld3d.CollisionWorld3d, boxesAt: Float64 -> BodyBoxes \ ef, body: CharacterBody3d.Settings, i: Scene3d.Instance3d, b: Aabb): Bool \ ef =
        let mid = Vec3.mul(Vec3.add(b#min, b#max), 0.5);
        let near = CollisionWorld3d.boxesNear(world, mid, Float64.max(b#max#x - b#min#x, b#max#z - b#min#z) / 2.0) |> List.map(aabbOfBox);
        floorUnder(near, mid, b#min#y, body) |> Option.exists(floor ->
            b#max#y > floor + body#stepHeight and b#min#y < floor + body#height and hasFreeSpot(boxesAt(floor), body, floor, i))

    /// 体の高さ（floor から段の上〜頭）に掛かる i の三角形の下の升のどこかに、体が立てるか。
    // WhyNot: 物の境界の箱の全体に足元を並べない — 部屋の壁を 1 つのノードにまとめた glb は、境界の真ん中の空いた所で通れると取り違える。
    def hasFreeSpot(bb: BodyBoxes, body: CharacterBody3d.Settings, floor: Float64, i: Scene3d.Instance3d): Bool =
        let step = gridStepOf(body);
        let band = (t: Triangle) -> t#bounds#max#y > floor + body#stepHeight and t#bounds#min#y < floor + body#height;
        let cells = trianglesOf(i) |> List.filter(band) |> List.flatMap(t -> footCellsOf(step, t#bounds)) |> List.toSet;
        cells |> Set.toList |> List.exists(match (x, z) -> not isBlockedIn(bb, body, Vec3.v3((Int32.toFloat64(x) + 0.5) * step, floor, (Int32.toFloat64(z) + 0.5) * step)))

    /// AABB a の xz に掛かる、幅 step の升の番号。
    def footCellsOf(step: Float64, a: Aabb): List[(Int32, Int32)] =
        List.range(cellOf(a#min#x, 0.0, step), cellOf(a#max#x, 0.0, step) + 1) |> List.flatMap(ix ->
            List.range(cellOf(a#min#z, 0.0, step), cellOf(a#max#z, 0.0, step) + 1) |> List.map(iz -> (ix, iz)))

    /// 足元の点と抜け穴の升の幅（体の半径の半分・細かすぎる時は 0.05 m）。
    // WhyNot: 体の半径の幅にしない — 升の真ん中が体の通れる切れ目の内に来るのは幅が 3 倍以上の時だけで、直径ちょうどの戸を見落とす。
    def gridStepOf(body: CharacterBody3d.Settings): Float64 = Float64.max(0.05, body#radius / 2.0)

    /// 点 mid の真下で、上の面が bottom + 段の高さ以下の、体が乗れる広さ（縦横とも体の直径以上）の箱の一番高い上の面（無ければ None）。
    // WhyNot: 狭い箱の上を床にしない — 窓の下の腰壁や戸の上の鴨居の上を床と見ると、窓の障子や吊った灯りが体の高さに入って通れる物に見える。
    def floorUnder(near: List[Aabb], mid: Vec3.Vec3, bottom: Float64, body: CharacterBody3d.Settings): Option[Float64] =
        let standable = (a: Aabb) -> a#max#x - a#min#x >= 2.0 * body#radius and a#max#z - a#min#z >= 2.0 * body#radius;
        near |> List.filter(a -> a#min#x <= mid#x and mid#x <= a#max#x and a#min#z <= mid#z and mid#z <= a#max#z and a#max#y <= bottom + body#stepHeight and standable(a))
             |> List.map(a -> a#max#y) |> List.maximum

    // ── 抜け穴 ──

    def escapeHoles(world: CollisionWorld3d.CollisionWorld3d, boxes: List[(CollisionShape3d.Box3d, Aabb)], body: CharacterBody3d.Settings, start: Vec3.Vec3): List[Problem] =
        boxes |> List.map(snd) |> List.reduceLeft(union) |> Option.flatMap(all -> {
            let g = gridOf(all, body, start);
            escapeFrom(world, g, bodyBoxesOf(boxes, body, g#feet), body, start)
        }) |> Option.toList

    /// 体の高さ（足が feet）に掛かる箱を、xz の升（幅 bodyCell）ごとに分けた物。箱は体の半径だけ広げた範囲の升に入る。
    type alias BodyBoxes = { cells = Map[(Int32, Int32), List[CollisionShape3d.Box3d]], feet = Float64 }

    def bodyCell(): Float64 = 1.0

    /// 升ごとに体が箱に食い込むかを見るための、足の高さ feet の体に掛かる箱の索引。
    // WhyNot: 升ごとに CharacterBody3d.overlapDepth を呼ばない — 毎回 (直径 + 1 m) の範囲の箱と広い床の箱を全部引き、校舎の広さの升の数だけ繰り返すと遅い（体の高さに掛からない箱と半径より離れた箱は食い込まないので、外しても答えは同じ）。
    def bodyBoxesOf(boxes: List[(CollisionShape3d.Box3d, Aabb)], body: CharacterBody3d.Settings, feet: Float64): BodyBoxes =
        let cap = CharacterBody3d.capsuleAt(body, 0.0, feet, 0.0);
        let (lo, hi) = (cap#feet#y - touchGap(), cap#feet#y + cap#height + touchGap());
        let reach = Float64.max(0.0, cap#radius) + touchGap();
        let cells = boxes |> List.filter(match (_, a) -> a#max#y >= lo and a#min#y <= hi) |> List.foldLeft((m, entry) -> {
            let (b, a) = entry;
            let keys = List.range(cellOf(a#min#x - reach, 0.0, bodyCell()), cellOf(a#max#x + reach, 0.0, bodyCell()) + 1) |> List.flatMap(ix ->
                List.range(cellOf(a#min#z - reach, 0.0, bodyCell()), cellOf(a#max#z + reach, 0.0, bodyCell()) + 1) |> List.map(iz -> (ix, iz)));
            keys |> List.foldLeft((acc, k) -> Map.insertWith((fresh, old) -> List.append(fresh, old), k, b :: Nil, acc), m)
        }, Map.empty());
        { cells = cells, feet = feet }

    /// 体（足が bb#feet の高さ）を p の xz に立たせると、段の高さより上で当たりの箱に食い込むか（isBlocked と同じ答え）。
    def isBlockedIn(bb: BodyBoxes, body: CharacterBody3d.Settings, p: Vec3.Vec3): Bool =
        let cap = CharacterBody3d.capsuleAt(body, p#x, bb#feet, p#z);
        Map.getWithDefault((cellOf(p#x, 0.0, bodyCell()), cellOf(p#z, 0.0, bodyCell())), Nil, bb#cells)
            |> List.exists(b -> CollisionShape3d.penetration(b, cap) > 0.0)

    def union(a: Aabb, b: Aabb): Aabb =
        { min = Vec3.v3(Float64.min(a#min#x, b#min#x), Float64.min(a#min#y, b#min#y), Float64.min(a#min#z, b#min#z)),
          max = Vec3.v3(Float64.max(a#max#x, b#max#x), Float64.max(a#max#y, b#max#y), Float64.max(a#max#z, b#max#z)) }

    /// 体をたどる升の並び。x0・z0 = 升 (0, 0) の角・step = 升の幅・nx・nz = 升の数（外周の 1 列は当たりの箱の集まりの外）・feet = 体の足の高さ。
    type alias Grid = { x0 = Float64, z0 = Float64, step = Float64, nx = Int32, nz = Int32, feet = Float64 }

    /// 当たりの箱の集まり all を外周 1 列の升で囲んだ升の並び。
    def gridOf(all: Aabb, body: CharacterBody3d.Settings, start: Vec3.Vec3): Grid =
        let step = gridStepOf(body);
        let (x0, z0) = (all#min#x - step, all#min#z - step);
        { x0 = x0, z0 = z0, step = step, nx = cellOf(all#max#x + step, x0, step) + 1, nz = cellOf(all#max#z + step, z0, step) + 1, feet = start#y }

    def cellOf(v: Float64, origin: Float64, step: Float64): Int32 = Float64.floor((v - origin) / step) |> Float64.tryToInt32 |> Option.getWithDefault(0)

    def centerOf(g: Grid, c: (Int32, Int32)): Vec3.Vec3 =
        let (x, z) = c;
        Vec3.v3(g#x0 + (Int32.toFloat64(x) + 0.5) * g#step, g#feet, g#z0 + (Int32.toFloat64(z) + 0.5) * g#step)

    def isOutside(g: Grid, c: (Int32, Int32)): Bool =
        let (x, z) = c;
        x <= 0 or z <= 0 or x >= g#nx - 1 or z >= g#nz - 1

    /// start の升から、体の立てる升を 4 方向にたどり、外周の升に着いたら、その手前の升の真ん中。
    // WhyNot: 升の数に上限を置かない — 当たりの箱の集まりの広さで決まり、ゲームのテストが 1 回流すだけの検査。
    def escapeFrom(world: CollisionWorld3d.CollisionWorld3d, g: Grid, bb: BodyBoxes, body: CharacterBody3d.Settings, start: Vec3.Vec3): Option[Problem] = region rc {
        let seen: MutSet[(Int32, Int32), rc] = MutSet.empty(rc);
        let queue: MutDeque[((Int32, Int32), (Int32, Int32)), rc] = MutDeque.empty(rc);
        let first = (cellOf(start#x, g#x0, g#step), cellOf(start#z, g#z0, g#step));
        MutSet.add(first, seen);
        if (isBlocked(world, body, g#feet, start)) Some(escapeAt(start))
        else {
            MutDeque.pushBack((first, first), queue);
            floodFrom(g, bb, body, seen, queue)
        }
    }

    def floodFrom(g: Grid, bb: BodyBoxes, body: CharacterBody3d.Settings,
                  seen: MutSet[(Int32, Int32), r], queue: MutDeque[((Int32, Int32), (Int32, Int32)), r]): Option[Problem] \ Read[r] + Write[r] =
        match MutDeque.popFront(queue) {
            case None => None
            case Some((c, prev)) if isOutside(g, c) => Some(escapeAt(centerOf(g, prev)))
            case Some((c, _)) =>
                let (x, z) = c;
                ((x + 1, z) :: (x - 1, z) :: (x, z + 1) :: (x, z - 1) :: Nil) |> List.forEach(n ->
                    if (MutSet.memberOf(n, seen) or isBlockedIn(bb, body, centerOf(g, n))) ()
                    else { MutSet.add(n, seen); MutDeque.pushBack((n, c), queue) });
                floodFrom(g, bb, body, seen, queue)
        }
}
