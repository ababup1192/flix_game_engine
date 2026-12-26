/// 大小の物を、重ねずにばらけて置く。石・草・敵・アイテムの場所と、石や板の輪郭、近くに同じ物を並べない種類の割り当て。
pub mod Plugin.Scatter {
    use fge::{Noise, PortableMath, Vec2}

    /// 置く面。左上が原点。
    /// size = 幅と奥行き・sizes = (半径, 量) を大きい順に（量 1.0 で、その半径だけで面をほぼ埋める）・
    /// spacing = 2 つの円の中心をどこまで近づけるか（半径の和に掛ける。1.0 で触れるだけ、0.75 で石積み、2.0 で間が空く）。
    pub type alias Area = { size = Vec2.Vec2, sizes = List[(Float64, Float64)], spacing = Float64, seed = Int32 }

    /// 置いた物。id は同じ Layout の中で重ならない番号（色や向きのばらつきの元に使う）。
    pub type alias Spot = { id = Int32, at = Vec2.Vec2, radius = Float64 }

    /// 輪郭の作り方。gap = 隣との目地・spread = 隣に物が無い側へ広がる限度（半径に掛ける）。
    pub type alias Edge = { gap = Float64, spread = Float64 }

    // spots = 置いた順・heads = 区画ごとの先頭の番号・nexts = 同じ区画の次の番号（無ければ -1）・cell = 区画の一辺・widest = 一番大きい半径。
    type alias Table = { area = Area, spots = Vector[Spot], heads = Vector[Int32], nexts = Vector[Int32], columns = Int32, rows = Int32, cell = Float64, widest = Float64 }

    enum Placed { case Placed(Table) }

    /// place の結果。
    pub type alias Layout = Placed

    // 半径のばらつき（元の半径に掛ける範囲）。
    def radiusLow(): Float64 = 0.86
    def radiusRange(): Float64 = 0.28

    /// 大きい物から順に置く。density は場所ごとの置きやすさ（0.0 = 置かない・1.0 = 必ず試す）。
    /// 起動時や場面の切り替えで 1 回だけ呼ぶ。同じ Area と density なら、いつも同じ結果。
    pub def place(density: Vec2.Vec2 -> Float64, area: Area): Layout = region rc {
        let width = area#size#x;
        let height = area#size#y;
        let widest = List.foldLeft((m, e) -> Float64.max(m, fst(e)), 0.0, area#sizes) * (radiusLow() + radiusRange());
        // WhyNot: 一番大きい半径だけで決めない。広い面に小さい物を少し置く時、区画の表だけでメモリを使い切る。
        let cell = Float64.max(1.0e-6, Float64.max(widest, Float64.max(width, height) / 512.0));
        let columns = countOf(width, cell);
        let rows = countOf(height, cell);
        let heads = Array.repeat(rc, columns * rows, -1);
        let spots = MutList.empty(rc);
        let nexts = MutList.empty(rc);
        def isFree(x, y, radius) = {
            let reach = (radius + widest) * area#spacing;
            let c1 = indexOf(x + reach, cell, columns);
            let r0 = indexOf(y - reach, cell, rows);
            let r1 = indexOf(y + reach, cell, rows);
            def follow(k) =
                if (k < 0) true
                else {
                    let other = MutList.get(k, spots);
                    let dx = other#at#x - x;
                    let dy = other#at#y - y;
                    let near = (radius + other#radius) * area#spacing;
                    if (dx * dx + dy * dy <= near * near) false else follow(MutList.get(k, nexts))
                };
            def scan(c, r) =
                if (c > c1) true
                else if (r > r1) scan(c + 1, r0)
                else if (follow(Array.get(r * columns + c, heads))) scan(c, r + 1)
                else false;
            scan(indexOf(x - reach, cell, columns), r0)
        };
        discard List.foldLeft((firstId, size) -> {
            let (base, amount) = size;
            let tries = if (base <= 0.0 or amount <= 0.0) 0 else floorOf(width * height / (base * base * 4.0) * amount * 2.2) + 1;
            def attempt(t) =
                if (t >= tries) ()
                else {
                    let id = firstId + t;
                    let x = Noise.hash2Unit(id, 1, area#seed) * width;
                    let y = Noise.hash2Unit(id, 2, area#seed) * height;
                    let chance = density(Vec2.v2(x, y));
                    if (chance >= 1.0 or (chance > 0.0 and Noise.hash2Unit(id, 4, area#seed) < chance)) {
                        let radius = base * (radiusLow() + radiusRange() * Noise.hash2Unit(id, 3, area#seed));
                        if (isFree(x, y, radius)) {
                            let at = indexOf(y, cell, rows) * columns + indexOf(x, cell, columns);
                            MutList.push(Array.get(at, heads), nexts);
                            Array.put(MutList.length(spots), at, heads);
                            MutList.push({ id = id, at = Vec2.v2(x, y), radius = radius }, spots)
                        } else ()
                    } else ();
                    attempt(t + 1)
                };
            attempt(0);
            firstId + tries
        }, 0, area#sizes);
        Placed.Placed({ area = area, spots = MutList.toVector(spots), heads = Array.toVector(heads), nexts = MutList.toVector(nexts), columns = columns, rows = rows, cell = cell, widest = widest })
    }

    /// 置いた物の全部（大きい物が先）。
    pub def spotsOf(layout: Layout): Vector[Spot] =
        let Placed.Placed(table) = layout;
        table#spots

    /// center から distance 以内に中心がある物。
    pub def near(center: Vec2.Vec2, distance: Float64, layout: Layout): List[Spot] =
        let Placed.Placed(table) = layout;
        foldNear((found, _, spot) -> if (distanceOf(center, spot#at) <= distance) spot :: found else found, Nil, center, distance, table)

    /// 物の輪郭（中心からの差・x から y への回り順）。隣との境目を大きさで重み付けして分けるので、輪郭どうしは重ならない。
    /// 石畳・石積み・ひび割れ・うろこ・陣地の境に使う。ずっと大きい物に囲まれて場所が残らない時は空。
    pub def outlineOf(edge: Edge, spot: Spot, layout: Layout): Vector[Vec2.Vec2] = region rc {
        let Placed.Placed(table) = layout;
        let seed = table#area#seed;
        let sides = 9;
        let s = { ax = Array.repeat(rc, capacity(), 0.0), ay = Array.repeat(rc, capacity(), 0.0), bx = Array.repeat(rc, capacity(), 0.0), by = Array.repeat(rc, capacity(), 0.0) };
        let phase = Noise.hash2Unit(spot#id, 5, seed) * 6.2831853;
        foreach (k <- List.range(0, sides)) {
            let angle = phase + Int32.toFloat64(k) / Int32.toFloat64(sides) * 6.2831853;
            let length = spot#radius * edge#spread * (0.86 + 0.28 * Noise.hash2Unit(spot#id, 20 + k, seed));
            Array.put(PortableMath.cos(angle) * length, k, s#ax);
            Array.put(PortableMath.sin(angle) * length, k, s#ay)
        };
        // 広がりの限度より遠い境目は、輪郭に届かない。
        let reach = (spot#radius + table#widest) * Float64.max(1.0, edge#spread * 1.14);
        let bounded = foldNear((count, _, other) -> {
            let dx = other#at#x - spot#at#x;
            let dy = other#at#y - spot#at#y;
            let distance = PortableMath.sqrt(dx * dx + dy * dy);
            if (other#id == spot#id or distance < 1.0e-9) count
            else clip(dx / distance, dy / distance, (distance * distance + spot#radius * spot#radius - other#radius * other#radius) / (2.0 * distance) - edge#gap * 0.5, count, s)
        }, sides, spot#at, reach, table);
        let top = clip(0.0, -1.0, spot#at#y, bounded, s);
        let bottom = clip(0.0, 1.0, table#area#size#y - spot#at#y, top, s);
        let left = clip(-1.0, 0.0, spot#at#x, bottom, s);
        let count = clip(1.0, 0.0, table#area#size#x - spot#at#x, left, s);
        if (count < 3) Vector.empty() else Vector.init(k -> Vec2.v2(Array.get(k, s#ax), Array.get(k, s#ay)), count)
    }

    /// 物ごとの種類（spotsOf と同じ順）。kinds = (出やすさ, 種類)。apart より近い所に同じ種類を並べない。
    /// 種類が足りず避けられない時は、同じ種類が一番遠い物を選ぶ。kinds が空か、出やすさが全部 0 以下なら空。
    pub def assignKinds(kinds: List[(Float64, a)], apart: Float64, layout: Layout): Vector[a] = region rc {
        let Placed.Placed(table) = layout;
        let choices = kinds |> List.filter(e -> fst(e) > 0.0) |> List.toVector;
        let count = Vector.length(choices);
        if (count == 0) Vector.empty()
        else {
            let chosen = Array.repeat(rc, Vector.length(table#spots), -1);
            table#spots |> Vector.forEachWithIndex((at, spot) -> {
                let nearest = Array.repeat(rc, count, apart);
                foldNear((_, k, other) -> {
                    let kind = Array.get(k, chosen);
                    let distance = distanceOf(spot#at, other#at);
                    if (k != at and kind >= 0 and distance < Array.get(kind, nearest)) Array.put(distance, kind, nearest) else ()
                }, (), spot#at, apart, table);
                Array.put(pick(Noise.hash2Unit(spot#id, 6, table#area#seed), choices, nearest, apart), at, chosen)
            });
            Array.toVector(chosen) |> Vector.map(k -> snd(Vector.get(k, choices)))
        }
    }

    // 近くに無い種類から重みで選ぶ。全部近くにあれば一番遠い種類。
    def pick(random: Float64, choices: Vector[(Float64, a)], nearest: Array[Float64, r], apart: Float64): Int32 \ Read[r] =
        let count = Vector.length(choices);
        def total(k, sum) = if (k >= count) sum else total(k + 1, if (Array.get(k, nearest) >= apart) sum + fst(Vector.get(k, choices)) else sum);
        def farthest(k, best) = if (k >= count) best else farthest(k + 1, if (Array.get(k, nearest) > Array.get(best, nearest)) k else best);
        // 端数で最後まで残った時に、最後に見た選べる種類を返す。
        def walk(k, rest, last) =
            if (k >= count) last
            else if (Array.get(k, nearest) < apart) walk(k + 1, rest, last)
            else {
                let left = rest - fst(Vector.get(k, choices));
                if (left < 0.0) k else walk(k + 1, left, k)
            };
        let sum = total(0, 0.0);
        if (sum <= 0.0) farthest(0, 0) else walk(0, random * sum, 0)

    // center から reach の範囲にかかる区画の物を順に渡す（reach より遠い物も混ざる）。
    def foldNear(f: (b, Int32, Spot) -> b \ ef, start: b, center: Vec2.Vec2, reach: Float64, table: Table): b \ ef =
        let c1 = indexOf(center#x + reach, table#cell, table#columns);
        let r0 = indexOf(center#y - reach, table#cell, table#rows);
        let r1 = indexOf(center#y + reach, table#cell, table#rows);
        def follow(k, acc) = if (k < 0) acc else follow(Vector.get(k, table#nexts), f(acc, k, Vector.get(k, table#spots)));
        def scan(c, r, acc) =
            if (c > c1) acc
            else if (r > r1) scan(c + 1, r0, acc)
            else scan(c, r + 1, follow(Vector.get(r * table#columns + c, table#heads), acc));
        scan(indexOf(center#x - reach, table#cell, table#columns), r0, start)

    // 輪郭の点の置き場（2 組。切った結果を b に書いて a へ戻す）。
    type alias Scratch[r: Region] = { ax = Array[Float64, r], ay = Array[Float64, r], bx = Array[Float64, r], by = Array[Float64, r] }

    def capacity(): Int32 = 64

    // 多角形を x·nx + y·ny <= d の側だけ残す。戻りは点の数。
    def clip(nx: Float64, ny: Float64, d: Float64, count: Int32, s: Scratch[r]): Int32 \ {Read[r], Write[r]} =
        def loop(k, out) =
            if (k >= count) out
            else {
                let x0 = Array.get(k, s#ax);
                let y0 = Array.get(k, s#ay);
                let next = if (k + 1 == count) 0 else k + 1;
                let x1 = Array.get(next, s#ax);
                let y1 = Array.get(next, s#ay);
                let d0 = x0 * nx + y0 * ny - d;
                let d1 = x1 * nx + y1 * ny - d;
                let kept = if (d0 <= 0.0) { Array.put(x0, out, s#bx); Array.put(y0, out, s#by); out + 1 } else out;
                let crossed =
                    if ((d0 < 0.0 and d1 > 0.0) or (d0 > 0.0 and d1 < 0.0)) {
                        let t = d0 / (d0 - d1);
                        Array.put(x0 + (x1 - x0) * t, kept, s#bx);
                        Array.put(y0 + (y1 - y0) * t, kept, s#by);
                        kept + 1
                    } else kept;
                loop(k + 1, crossed)
            };
        def copy(k, total) = if (k >= total) () else { Array.put(Array.get(k, s#bx), k, s#ax); Array.put(Array.get(k, s#by), k, s#ay); copy(k + 1, total) };
        // 1 回で増える点は 1 つだけ。置き場が尽きる前に切るのをやめる。
        if (count < 3 or count + 2 > capacity()) count
        else {
            let result = loop(0, 0);
            copy(0, result);
            result
        }

    def distanceOf(a: Vec2.Vec2, b: Vec2.Vec2): Float64 =
        let dx = a#x - b#x;
        let dy = a#y - b#y;
        PortableMath.sqrt(dx * dx + dy * dy)

    // WhyNot: Float64.tryToInt32 を使わない。呼ぶたびに Option を作り、ブラウザで目立って遅い。
    def floorOf(v: Float64): Int32 =
        let down = Float64.floor(v);
        if (down >= -2147483648.0 and down <= 2147483647.0) Float64.truncateToInt32(down) else 0

    def countOf(length: Float64, cell: Float64): Int32 = Int32.max(1, floorOf(length / cell) + 1)

    def indexOf(v: Float64, cell: Float64, count: Int32): Int32 = Int32.max(0, Int32.min(count - 1, floorOf(v / cell)))
}
