// マス目と列の幅（行の高さ）の解き方と、子を置くマスの決め方。数だけを扱う。
// ゲームからは使わない（lint-forbid の app-internal が止める）。

pub mod Ui.Internal.Tracks {

    use Ui.Track
    use Ui.Internal.Arrange

    /// 子が取るマス。cols = 0 は場所を取らない子（none）。
    pub type alias Cell = { col = Int32, row = Int32, cols = Int32, rows = Int32 }

    /// 解く前の 1 本。weight > 0 は残りを分ける本で、lo と hi の間に収める。weight = 0 は size で固定。
    type alias Resolved = { weight = Float64, size = Float64, lo = Float64, hi = Float64 }

    /// spans = 子ごとの (横, 縦) のまたぎ（None は場所を取らない子）。左上から右へ置き、埋まったマスは飛ばし、前へは戻らない。
    pub def placed(cols: Int32, spans: List[Option[(Int32, Int32)]]): List[Cell] =
        placeFrom(cols, spans, 0, 0, Set.empty(), Nil)

    def placeFrom(cols: Int32, spans: List[Option[(Int32, Int32)]], row: Int32, col: Int32, used: Set[(Int32, Int32)],
                  acc: List[Cell]): List[Cell] =
        match spans {
            case Nil => List.reverse(acc)
            case None :: rest => placeFrom(cols, rest, row, col, used, { col = 0, row = 0, cols = 0, rows = 0 } :: acc)
            case Some((wide, tall)) :: rest =>
                let w = Int32.max(1, Int32.min(wide, cols));
                let h = Int32.max(1, tall);
                if (col + w > cols) placeFrom(cols, spans, row + 1, 0, used, acc)
                else match blockedAt(used, row, col, w, h, 0) {
                    case Some(past) => placeFrom(cols, spans, row, past, used, acc)
                    case None =>
                        placeFrom(cols, rest, row, col + w, filled(used, row, col, w, h, 0),
                            { col = col, row = row, cols = w, rows = h } :: acc)
                }
        }

    /// 重なるマスがあれば、その次の列。
    def blockedAt(used: Set[(Int32, Int32)], row: Int32, col: Int32, w: Int32, h: Int32, i: Int32): Option[Int32] =
        if (i >= w * h) None
        else {
            let c = col + Int32.modulo(i, w);
            if (Set.memberOf((row + i / w, c), used)) Some(c + 1)
            else blockedAt(used, row, col, w, h, i + 1)
        }

    def filled(used: Set[(Int32, Int32)], row: Int32, col: Int32, w: Int32, h: Int32, i: Int32): Set[(Int32, Int32)] =
        if (i >= w * h) used
        else filled(Set.insert((row + i / w, col + Int32.modulo(i, w)), used), row, col, w, h, i + 1)

    def resolved(t: Track, fit: Float64, digit: Float64): Resolved =
        let fixedAt = v -> { weight = 0.0, size = v, lo = 0.0, hi = 1000000.0 };
        match t {
            case Track.Px(v) => fixedAt(v)
            case Track.Digits(n) => fixedAt(digit * Int32.toFloat64(n))
            case Track.Fit => fixedAt(fit)
            case Track.Grow(g) => { weight = Float64.max(0.0, g), size = 0.0, lo = 0.0, hi = 1000000.0 }
            case Track.MinMax(lo, hi, inner) =>
                let r = resolved(inner, fit, digit);
                if (r#weight <= 0.0) fixedAt(Arrange.clamp(r#size, lo, hi))
                else { lo = Float64.max(lo, r#lo), hi = Float64.min(hi, r#hi) | r }
        }

    pub def isFit(t: Track): Bool = match t {
        case Track.Fit => true
        case Track.MinMax(_, _, inner) => isFit(inner)
        case Track.Px(_) => false
        case Track.Grow(_) => false
        case Track.Digits(_) => false
    }

    /// 中身を見ずに大きさが決まる本。
    pub def isFixed(t: Track): Bool = match t {
        case Track.Px(_) => true
        case Track.Digits(_) => true
        case Track.MinMax(_, _, inner) => isFixed(inner)
        case Track.Fit => false
        case Track.Grow(_) => false
    }

    /// room（間隔を除いた幅）を解いた各本の大きさ。fit は Fit の本の中身の大きさ。
    pub def solved(tracks: Vector[Track], fit: Vector[Float64], room: Float64, digit: Float64): Vector[Float64] =
        let rs = Vector.mapWithIndex((i, t) -> resolved(t, Vector.get(i, fit), digit), tracks);
        let fixedSum = Vector.foldLeft((a, r) -> if (r#weight > 0.0) a else a + r#size, 0.0, rs);
        let items = Vector.toList(rs) |> List.filterMap(r ->
            if (r#weight > 0.0) Some({ weight = r#weight, lo = r#lo, hi = r#hi }) else None);
        let shares =
            if (List.isEmpty(items)) Vector.empty()
            else List.toVector(Arrange.distribute(Float64.max(0.0, room - fixedSum), items));
        // k 本目の Grow が shares の何番目かを 1 巡で数える。
        let (_, out) = Vector.foldLeft((acc, r) -> {
            let (k, done) = acc;
            if (r#weight > 0.0) (k + 1, Vector.get(k, shares) :: done)
            else (k, r#size :: done)
        }, (0, Nil), rs);
        List.toVector(List.reverse(out))

    /// Fit の本の中身の大きさ。またがない子の最大に、またぐ子で足りない分を範囲内の Fit へ等分して足す。
    /// wants = (始まりの本, 本の数, 子の望む大きさ)。
    pub def fitted(tracks: Vector[Track], wants: List[(Int32, Int32, Float64)], gap: Float64, digit: Float64): Vector[Float64] = region rc {
        let n = Vector.length(tracks);
        let out = Array.repeat(rc, n, 0.0);
        wants |> List.forEach(w -> {
            let (start, span, want) = w;
            if (span == 1) Array.put(Float64.max(want, Array.get(start, out)), start, out) else ()
        });
        wants |> List.forEach(w -> {
            let (start, span, want) = w;
            if (span > 1) {
                let range = List.range(start, start + span);
                let parts = List.map(i -> resolved(Vector.get(i, tracks), Array.get(i, out), digit), range);
                let fits = List.filter(i -> isFit(Vector.get(i, tracks)), range);
                let isGrown = List.exists(r -> r#weight > 0.0, parts);
                let now = List.foldLeft((a, r) -> a + r#size, gap * Int32.toFloat64(span - 1), parts);
                if (not isGrown and want > now and not List.isEmpty(fits)) {
                    let more = (want - now) / Int32.toFloat64(List.length(fits));
                    fits |> List.forEach(i -> Array.put(Array.get(i, out) + more, i, out))
                } else ()
            } else ()
        });
        Array.toVector(out)
    }

    /// 親が中身の大きさを聞いた時の各本の大きさ。Grow は 1 重みあたりの大きさをそろえる。
    pub def natural(tracks: Vector[Track], wants: List[(Int32, Int32, Float64)], gap: Float64, digit: Float64): Vector[Float64] =
        let fit = fitted(tracks, wants, gap, digit);
        let rs = Vector.mapWithIndex((i, t) -> resolved(t, Vector.get(i, fit), digit), tracks);
        let weights = sumsOf(Vector.map(r -> r#weight, rs));
        let sizes = sumsOf(Vector.map(r -> r#size, rs));
        let unit = List.foldLeft((u, w) -> {
            let (start, span, want) = w;
            let weight = between(weights, start, span);
            if (weight <= 0.0) u
            else Float64.max(u, (want - between(sizes, start, span) - gap * Int32.toFloat64(span - 1)) / weight)
        }, 0.0, wants);
        Vector.map(r -> if (r#weight > 0.0) Arrange.clamp(r#weight * unit, r#lo, r#hi) else r#size, rs)

    /// 先頭からの和（長さは 1 つ多い）。
    pub def sumsOf(xs: Vector[Float64]): Vector[Float64] =
        let (_, out) = Vector.foldLeft((acc, x) -> {
            let (sum, done) = acc;
            (sum + x, (sum + x) :: done)
        }, (0.0, 0.0 :: Nil), xs);
        List.toVector(List.reverse(out))

    pub def between(sums: Vector[Float64], start: Int32, count: Int32): Float64 =
        Vector.get(start + count, sums) - Vector.get(start, sums)
}
