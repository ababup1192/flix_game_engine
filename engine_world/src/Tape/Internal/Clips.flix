// Tape.Internal.Clips — フレームごとの時刻表と再生位置から、tape の秒の区間（Timeline.Clip）を作る。
// 置き場の理由は Tape.Internal.Values。
pub mod Tape.Internal.Clips {
    /// いま Active のクリップ 1 つ。since = 始まったフレーム、progress = 前のフレームの進み（戻ったら seek と見る）。
    type alias Open = { since = Int32, progress = Float64 }

    /// 流している間の持ち越し。open = Active 中の物、last = 前のフレームの状態、done = 出来た区間（新しい順）。
    type alias Walk[a] = { open = Map[a, Open], last = Map[a, Timeline.ClipState], done = List[Timeline.Clip[a]] }

    /// そのフレームの (クリップ, 状態) を tag で引ける形に（時刻表が無いフレームは空）。
    type alias Frame[a] = Map[a, (Timeline.Clip[a], Timeline.ClipState)]

    /// 区間を始まりの順に。長さ 0 と 1 フレーム未満のクリップも「前のフレームで Before・今のフレームで After」で 1 つ出す。
    pub def clipsOfFrames(fps: Float64, frames: List[Option[(Timeline.Timeline[a], Timeline.Playhead)]]): List[Timeline.Clip[a]] with Order[a] =
        let count = List.length(frames);
        let end = frames |> List.zipWithIndex |> List.foldLeft((walk, pair) -> {
            let (i, frame) = pair;
            advance(fps, i, frameOf(frame), walk)
        }, { open = Map.empty(), last = Map.empty(), done = Nil });
        let unfinished = Map.toList(end#open) |> List.map(match (tag, o) -> spanClip(fps, tag, o#since, count));
        List.append(List.reverse(end#done), unfinished) |> Sort.sortStableBy(c -> c#start)

    def frameOf(frame: Option[(Timeline.Timeline[a], Timeline.Playhead)]): Frame[a] with Order[a] =
        frame |> Option.map(match (tl, head) ->
            Timeline.clipsOf(tl) |> List.map(c -> (c#tag, (c, Timeline.stateOf(c#tag, head, tl)))) |> List.toMap)
            |> Option.getWithDefault(Map.empty())

    def activeProgress(state: Timeline.ClipState): Option[Float64] = match state {
        case Timeline.ClipState.Active(p) => Some(p)
        case _                            => None
    }

    def progressOf(now: Frame[a], tag: a): Option[Float64] with Order[a] =
        Map.get(tag, now) |> Option.flatMap(match (_, state) -> activeProgress(state))

    /// 前のフレームから続いているか（Active のままで、進みが戻っていない）。
    def continues(now: Frame[a], tag: a, o: Open): Bool with Order[a] =
        progressOf(now, tag) |> Option.map(p -> p >= o#progress) |> Option.getWithDefault(false)

    def spanClip(fps: Float64, tag: a, since: Int32, until: Int32): Timeline.Clip[a] =
        { tag = tag, start = Int32.toFloat64(since) / fps, dur = Int32.toFloat64(until - since) / fps }

    /// 前のフレームで Before だった物が今のフレームで After になった（Active のフレームが 1 つも無かった短いクリップ）。
    def skipped(before: Option[Timeline.ClipState], state: Timeline.ClipState): Bool =
        before == Some(Timeline.ClipState.Before) and state == Timeline.ClipState.After

    def advance(fps: Float64, i: Int32, now: Frame[a], walk: Walk[a]): Walk[a] with Order[a] =
        let kept = Map.filterWithKey((tag, o) -> continues(now, tag, o), walk#open)
            |> Map.mapWithKey((tag, o) -> { progress = progressOf(now, tag) |> Option.getWithDefault(o#progress) | o });
        let closed = Map.filterWithKey((tag, o) -> not continues(now, tag, o), walk#open) |> Map.toList
            |> List.map(match (tag, o) -> spanClip(fps, tag, o#since, i));
        let opened = Map.toList(now) |> List.filterMap(match (tag, (_, state)) ->
            if (Map.memberOf(tag, kept)) None
            else activeProgress(state) |> Option.map(p -> (tag, { since = i, progress = p }))) |> List.toMap;
        let short = Map.toList(now) |> List.filterMap(match (tag, (c, state)) ->
            if (skipped(Map.get(tag, walk#last), state)) Some({ tag = tag, start = Int32.toFloat64(i) / fps, dur = c#dur }) else None);
        { open = Map.union(kept, opened), last = Map.map(match (_, state) -> state, now),
          done = List.append(List.reverse(List.append(closed, short)), walk#done) }
}
