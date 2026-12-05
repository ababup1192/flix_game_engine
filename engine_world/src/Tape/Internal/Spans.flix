// Tape.Internal.Spans — 画面に出ている物を「同じ物が続いた間」の行にまとめ、画面に対する割合にする（tape.json の objects）。
// ゲームの src と test から呼ばない（置き場の理由は Tape.Internal.Values）。
pub mod Tape.Internal.Spans {
    use Util.Json.Json
    use Tape.Internal.Values.{numJson, secondsAt}

    /// 同じ物が続いて出ていた間。startAt / endAt = 秒（tape.json の from / to。endAt のフレームにはもう出ていない）、rect = 画面に対する割合（左上が 0,0・小数 3 桁）。
    pub type alias Span = { id = String, name = String, startAt = Float64, endAt = Float64, rect = Fraction }

    /// 画面に対する割合の矩形。
    pub type alias Fraction = { x = Float64, y = Float64, w = Float64, h = Float64 }

    /// 出ている物を、同じ物（id・名前・割合の矩形が同じ）が続く間ごとに 1 行へまとめる（出た順）。画面の外だけにある物は載せない。
    pub def spansOf(fps: Float64, design: Vec2.Vec2, frames: List[List[Tape.ScreenObject]]): List[Span] =
        let keyed = frames |> List.map(objects -> objects |> List.filterMap(o ->
            fractionOf(design, o#rect) |> Option.map(r -> (o#id, o#name, (r#x, r#y, r#w, r#h)))) |> List.distinct);
        let (open, closed, _) = keyed |> List.zipWithIndex |> List.foldLeft((acc, pair) -> {
            let (opened, done, seq) = acc;
            let (i, now) = pair;
            let here = List.toSet(now);
            let ending = Map.filterWithKey((key, _) -> not Set.memberOf(key, here), opened);
            let starting = now |> List.filterMap(key -> if (Map.memberOf(key, opened)) None else Some(key)) |> List.zipWithIndex
                |> List.map(match (j, key) -> (key, (i, seq + j)));
            (Map.union(Map.filterWithKey((key, _) -> Set.memberOf(key, here), opened), List.toMap(starting)),
             List.append(Map.toList(ending) |> List.map(match (key, (since, order)) -> (key, since, i, order)), done),
             seq + List.length(starting))
        }, (Map.empty(), Nil, 0));
        let n = List.length(frames);
        List.append(Map.toList(open) |> List.map(match (key, (since, order)) -> (key, since, n, order)), closed)
            |> Sort.sortStableBy(match (_, _, _, order) -> order)
            |> List.map(match ((id, name, (x, y, w, h)), since, until, _) ->
                { id = id, name = name, startAt = secondsAt(fps, since), endAt = secondsAt(fps, until), rect = { x = x, y = y, w = w, h = h } })

    /// design の px の矩形を、画面に収めてから画面に対する割合（小数 3 桁）に。画面の外だけなら None。
    pub def fractionOf(design: Vec2.Vec2, r: Rect2.Rect2): Option[Fraction] =
        let clamp = v -> Float64.max(0.0, Float64.min(1.0, v));
        let round3 = v -> Float64.round(v * 1000.0) / 1000.0;
        let x0 = clamp(r#position#x / design#x);
        let y0 = clamp(r#position#y / design#y);
        let x1 = clamp((r#position#x + r#size#x) / design#x);
        let y1 = clamp((r#position#y + r#size#y) / design#y);
        let f = { x = round3(x0), y = round3(y0), w = round3(x1 - x0), h = round3(y1 - y0) };
        if (f#w <= 0.0 or f#h <= 0.0) None else Some(f)

    pub def spanJson(s: Span): Json =
        Json.JObject(Map#{ "id" => Json.JString(s#id), "name" => Json.JString(s#name), "from" => numJson(s#startAt), "to" => numJson(s#endAt),
                           "rect" => Json.JObject(Map#{ "x" => numJson(s#rect#x), "y" => numJson(s#rect#y),
                                                        "w" => numJson(s#rect#w), "h" => numJson(s#rect#h) }) })
}
