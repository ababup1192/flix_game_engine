// SyncTrack — 3D の場面（Scene3d）の部品。座標の約束は scene3d/Scene3d.flix の頭。

/// クリップの中の「そろえたい時刻」（足が着く時刻など）の列。歩きと走りのように長さの違うクリップを、同じ足で混ぜるのに使う。
/// ループ = クリップ 1 回ぶん。サイクル = 同じ並びのくり返し 1 つ（2 本足なら左右 1 歩ずつ）。1 ループに 1 つ以上のサイクルが入る。
///
/// 位相は整数が印 first の所。1 サイクルに印が m 個あれば、j 個目は k + j / m。位相はゲームが State に持つ。
/// 使い方（歩き walk と走り sprint を k で混ぜる。k は 0〜1・dt は体を動かすのと同じ、0.25 秒以下に収めた物）:
///   let next = SyncTrack.advance(gait, (1.0 - k) :: k :: Nil, dt, phase);
///   let (w0, w1) = SyncTrack.timeSpanAt(walk, phase, next);
///   let (r0, r1) = SyncTrack.timeSpanAt(sprint, phase, next);
///   let pose = Pose3d.blend(AnimationClip3d.sample(skin, walkClip, w1, true), AnimationClip3d.sample(skin, sprintClip, r1, true), k);
///   let moved = RootMotion.blend(RootMotion.between(walkRoot, w0, w1, true), RootMotion.between(sprintRoot, r0, r1, true), k);
///   体の速さは RootMotion.worldOffset(heading, moved) を dt で割った物・動いた後の向きは heading + moved#yaw。
/// 立ちには要らない（立ちの姿勢は秒で引き、歩きとは Pose3d.blend で混ぜる）。
pub mod SyncTrack {

    /// times・names は first から始まる 1 ループぶん。times は終わりをまたいだ所から duration を足してあり、いつも増える順。
    type alias TrackRec = { duration = Float64, perCycle = Int32, names = Vector[String], times = Vector[Float64] }

    enum TrackData { case TrackData(TrackRec) }

    pub type alias SyncTrack = TrackData

    enum GroupData { case GroupData(SyncTrack, List[SyncTrack]) }

    /// 混ぜるクリップの組。1 サイクルの印の並びがそろった物だけ（group が確かめる）。
    pub type alias SyncGroup = GroupData

    def recOf(t: SyncTrack): TrackRec = let TrackData.TrackData(r) = t; r

    /// 印どうしの一番短い間（秒）。
    def minGap(): Float64 = 0.001

    /// duration = ループの長さ（秒。AnimationClip3d.duration(clip) を渡す）。markers = (名前, 秒) の列。秒は増える順で 0 以上 duration 未満（終わりちょうどの印は 0 秒と書く）。
    /// first = 位相の整数に置く印の名前。cycles = 1 ループに入るサイクルの数。
    /// Err: 長さや秒が有限でない・範囲の外・0.001 秒より近い・印が cycles で割り切れない・サイクルごとに並びが違う・first が 1 サイクルにちょうど 1 つでない。
    /// 同じ足が 1 サイクルに 2 回着く動きは、left・left2 のように名前を分ける。
    // WhyNot: 一番早い印を位相 0 にしない — 実測の歩きは半分が右足から始まり、組にすると左右が逆に混ざる。
    pub def make(spec: { duration = Float64, cycles = Int32, first = String, markers = List[(String, Float64)] }): Result[String, SyncTrack] =
        let markers = List.toVector(spec#markers);
        let count = Vector.length(markers);
        let duration = spec#duration;
        let timeOf = i -> snd(Vector.get(i, markers));
        if (not (Float64.isFinite(duration) and duration > 0.0)) Err("SyncTrack: duration が正の数でない（${duration}）")
        else if (spec#cycles < 1) Err("SyncTrack: cycles が 1 未満（${spec#cycles}）")
        else if (count == 0) Err("SyncTrack: 印が空")
        else if (Int32.modulo(count, spec#cycles) != 0) Err("SyncTrack: 印の数 ${count} が cycles ${spec#cycles} で割り切れない")
        else if (not Vector.forAll(match (_, t) -> Float64.isFinite(t) and t >= 0.0 and t < duration, markers)) Err("SyncTrack: 印の秒が 0 以上 ${duration} 未満でない")
        else if (not (Vector.range(1, count) |> Vector.forAll(i -> timeOf(i) - timeOf(i - 1) >= minGap()))) Err("SyncTrack: 印の秒が増える順でないか、${minGap()} 秒より近い")
        else if (timeOf(0) + duration - timeOf(count - 1) < minGap()) Err("SyncTrack: 最後の印と次のループの最初の印が ${minGap()} 秒より近い")
        else match Vector.findIndexOfLeft(match (n, _) -> n == spec#first, markers) {
            case None        => Err("SyncTrack: 印 ${spec#first} が無い")
            case Some(start) =>
                let perCycle = count / spec#cycles;
                let turned = Vector.range(start, start + count) |> Vector.map(i ->
                    if (i < count) Vector.get(i, markers) else { let (n, t) = Vector.get(i - count, markers); (n, t + duration) });
                let names = Vector.map(fst, turned);
                if (Vector.range(0, count) |> Vector.exists(i -> Vector.get(i, names) != Vector.get(Int32.modulo(i, perCycle), names))) Err("SyncTrack: サイクルごとに印の並びが違う（${orderText(names)}）")
                else if (Vector.range(1, perCycle) |> Vector.exists(i -> Vector.get(i, names) == spec#first)) Err("SyncTrack: 印 ${spec#first} が 1 サイクルに 2 つ以上ある（名前を分ける）")
                else Ok(TrackData.TrackData({ duration = duration, perCycle = perCycle, names = names, times = Vector.map(snd, turned) }))
        }

    def orderText(names: Vector[String]): String = Vector.toList(names) |> List.join(" ")

    def cycleNames(t: SyncTrack): Vector[String] = let r = recOf(t); Vector.take(r#perCycle, r#names)

    /// 混ぜるクリップの組を作る。1 サイクルの印の並びが 1 本でも違えば Err。サイクルの数は違ってよい。読み込みで 1 回作る。
    // WhyNot: そろわない物を advance で黙って止めない — 足が固まったまま体だけが滑る。
    pub def group(tracks: List[SyncTrack]): Result[String, SyncGroup] = match tracks {
        case Nil           => Err("SyncTrack: 組が空")
        case head :: rest =>
            match rest |> List.find(t -> cycleNames(t) != cycleNames(head)) {
                case Some(t) => Err("SyncTrack: 印の並びがそろわない（${orderText(cycleNames(head))} と ${orderText(cycleNames(t))}）")
                case None    => Ok(GroupData.GroupData(head, rest))
            }
    }

    /// weights の割合で混ぜた時の、dt 秒後の位相。weights は group に渡した順（足りない分は 0・余りは捨てる）。
    /// 1 本だけの重みなら、そのクリップは元の速さで進む。1 回 1 秒以内なら、dt を分けて呼んでも同じ位相になる（丸めを除く）。
    /// dt は 0〜1 秒に収める（NaN は 0）。負や有限でない重みは 0。重みの和が 0 か有限でなければ組の最初のクリップで進める。
    /// 有限でない位相・絶対値が 1e9 を超える位相は 0 と読む。
    pub def advance(g: SyncGroup, weights: List[Float64], dt: Float64, phase: Float64): Float64 =
        let GroupData.GroupData(head, rest) = g;
        let weighted = weightedOf(head :: rest, weights);
        let total = weighted |> List.foldLeft((a, x) -> a + snd(x), 0.0);
        let mixed = if (total > 0.0 and Float64.isFinite(total)) weighted |> List.map(match (t, w) -> (t, w / total)) else (head, 1.0) :: Nil;
        let perCycle = Int32.toFloat64(recOf(head)#perCycle);
        let at = readablePhase(phase) * perCycle;
        let left = if (Float64.isNan(dt)) 0.0 else Num.clamp(0.0, 1.0, dt);
        advanceMarkers(mixed, Float64.floor(at), at - Float64.floor(at), left) / perCycle

    // WhyNot: 大きい位相をそのまま使わない — 1 を足しても値が変わらず、印の番号が進まない。
    def readablePhase(phase: Float64): Float64 = if (Float64.isFinite(phase) and Float64.abs(phase) <= 1.0e9) phase else 0.0

    def weightedOf(tracks: List[SyncTrack], weights: List[Float64]): List[(SyncTrack, Float64)] = match (tracks, weights) {
        case (t :: ts, w :: ws) => (t, if (Float64.isFinite(w)) Float64.max(0.0, w) else 0.0) :: weightedOf(ts, ws)
        case _                  => Nil
    }

    /// 印の番号 index から先へ frac 進んだ所（次の印までを 1 とする）から、left 秒進めた所。
    def advanceMarkers(mixed: List[(SyncTrack, Float64)], index: Float64, frac: Float64, left: Float64): Float64 =
        let gap = mixed |> List.foldLeft((a, x) -> { let (t, w) = x; a + w * (markerAt(t, index + 1.0) - markerAt(t, index)) }, 0.0);
        let rest = (1.0 - frac) * gap;
        // gap は minGap 以上のはずだが、0 や NaN なら次の印へ進んでも left が減らず、再帰が終わらない。
        if (not (gap > 0.0)) index + frac
        else if (left < rest) index + frac + left / gap
        else advanceMarkers(mixed, index + 1.0, 0.0, left - rest)

    /// index 番目の印の秒。ループをまたいだ分は duration を足し続ける。
    def markerAt(t: SyncTrack, index: Float64): Float64 =
        let r = recOf(t);
        let count = Int32.toFloat64(Vector.length(r#times));
        let loops = Float64.floor(index / count);
        let k = Float64.tryToInt32(index - loops * count) |> Option.getWithDefault(0);
        Vector.get(Num.clampInt(0, Vector.length(r#times) - 1, k), r#times) + loops * r#duration

    def unwrappedTimeAt(t: SyncTrack, phase: Float64): Float64 =
        let at = phase * Int32.toFloat64(recOf(t)#perCycle);
        let index = Float64.floor(at);
        let start = markerAt(t, index);
        start + (at - index) * (markerAt(t, index + 1.0) - start)

    /// 位相 phase から next までの、クリップの時刻の組 (t0, t1)。t0 は 0 以上 duration 未満。
    /// t1 は折り返さない（ループの終わりをまたげば duration を超える）。姿勢は loop = true で引き、移動は RootMotion.between へそのまま渡す。
    /// next が phase より前なら (t0, t0)。位相の読み方は advance と同じ。
    pub def timeSpanAt(t: SyncTrack, phase: Float64, next: Float64): (Float64, Float64) =
        let duration = recOf(t)#duration;
        let start = readablePhase(phase);
        let end = readablePhase(next);
        let raw = unwrappedTimeAt(t, start);
        let folded = raw - Float64.floor(raw / duration) * duration;
        let t0 = if (folded >= duration) 0.0 else Float64.max(0.0, folded);
        if (end > start) (t0, t0 + (unwrappedTimeAt(t, end) - raw)) else (t0, t0)

    /// 印 name の位相（0 以上 1 未満）。動作の終わりで着いている足から歩き出す時などに、位相の始まりへ使う。同じ名前が 2 つあれば前の物。
    pub def phaseOf(t: SyncTrack, name: String): Option[Float64] =
        cycleNames(t) |> Vector.findIndexOfLeft(n -> n == name) |> Option.map(j -> Int32.toFloat64(j) / Int32.toFloat64(recOf(t)#perCycle))
}
