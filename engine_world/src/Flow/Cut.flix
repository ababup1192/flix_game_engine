// Flow.Cut — flow の mark in_<名前> / out_<名前> の区間（segment）を切り出す計算（純粋）。動画の入口が使う。
//
//   mark in_walk       この先を撮る（等倍）
//   mark in_wait@4     この先を 4 倍速で撮る（2 以上の整数。out_ 側には書かない）
//   mark out_walk      ここまで
//
// in_ / out_ の組が 1 つも無い flow は全体を 1 区間にする。
pub mod Flow.Cut {

    /// 区間。startAt から endAt の手前までのフレーム。speed = 倍速（1 = 等倍）・number = 区間の番号（始まりの順・0 から）。
    pub type alias Segment = { startAt = Int32, endAt = Int32, speed = Int32, number = Int32 }

    /// 区間の一覧。whole = in_ / out_ の組が無く、全体を 1 区間にした。
    pub type alias Plan = { segments = List[Segment], whole = Bool }

    /// 切り出した結果。played = 区間のフレーム全部（間引かない）・painted = 描くコマ・
    /// heard = 音に混ぜるフレームと（聞こえるか・区間の番号）。倍速の区間は speed 個ごとに 1 つで聞こえない。
    pub type alias Cut[a] = { played = List[a], painted = List[a], heard = List[(a, Bool, Int32)] }

    /// 出力先の mp4 と、コマの速さ。
    pub type alias ClipSpec = { path = String, fps = Int32 }

    /// FLOW_CLIP（出力の mp4）があれば区間を mp4 に撮る。FLOW_FPS は 1 以上の整数で、読めなければ 30。
    // WhyNot: 入口を足さず環境変数にした — 入口 FlowVideo.play は全ゲームが既に持つので、足すと全ゲームの編集が要る。
    pub def clipOf(env: Map[String, String]): Option[ClipSpec] =
        match Map.get("FLOW_CLIP", env) {
            case Some(path) if path != "" =>
                let fps = Map.get("FLOW_FPS", env) |> Option.flatMap(Int32.fromString) |> Option.filter(n -> n >= 1) |> Option.getWithDefault(30);
                Some({ path = path, fps = fps })
            case _ => None
        }

    /// 描くコマの間隔（flow のフレーム何個ごとに 1 コマか）。
    pub def strideOf(playFps: Float64, fps: Int32): Int32 =
        let ratio = Float64.round(playFps / Int32.toFloat64(Int32.max(1, fps)));
        Int32.max(1, Float64.tryToInt32(ratio) |> Option.getWithDefault(1))

    /// marks（名前 → その時までのフレーム数）から区間を、始まりのフレームの順に。total = フレームの総数。
    // WhyNot: 対の無い印・逆向きの組を黙って落とさない — 動画が短くなったことに気付けない。
    pub def segmentsOf(marks: Map[String, Int32], total: Int32): Result[String, Plan] =
        let names = Map.keysOf(marks) |> Set.toList;
        let ins = names |> List.filterMap(n -> String.stripPrefix(substr = "in_", n)) |> List.map(inOf);
        let outs = names |> List.filterMap(n -> String.stripPrefix(substr = "out_", n));
        let inErrs = ins |> List.filterMap(r -> match r {
            case Err(why) => Some(why)
            case Ok(_)    => None
        });
        let inNames = ins |> List.filterMap(r -> match r {
            case Ok((n, _)) => Some(n)
            case Err(_)     => None
        });
        let outErrs = outs |> List.filter(n -> String.contains(substr = "@", n)) |> List.map(n -> "out_${n} に @ は書けない（倍速は in_ 側）");
        let outSet = List.toSet(outs);
        let inSet = List.toSet(inNames);
        let lonely = List.append(inNames |> List.filter(n -> not Set.memberOf(n, outSet)) |> List.map(n -> "in_${n}"),
                                 outs |> List.filter(n -> not Set.memberOf(n, inSet)) |> List.map(n -> "out_${n}"));
        match List.append(inErrs, outErrs) {
            case why :: _ => Err(why)
            case Nil      =>
                if (not List.isEmpty(lonely)) Err("対の無い印 ${List.join(", ", lonely)}")
                else {
                    let pairs = ins |> List.filterMap(r -> match r {
                        case Ok((n, speed)) => Some({ startAt = Map.getWithDefault(rawIn(n, speed), 0, marks), endAt = Map.getWithDefault("out_${n}", 0, marks),
                                                      speed = speed, number = 0 })
                        case Err(_)         => None
                    });
                    if (List.isEmpty(pairs)) Ok({ segments = { startAt = 0, endAt = total, speed = 1, number = 0 } :: Nil, whole = true })
                    else if (List.exists(p -> p#endAt <= p#startAt, pairs)) Err("終わりが始まりより前の組がある")
                    else Ok({ segments = Sort.sortStableBy(p -> p#startAt, pairs) |> List.zipWithIndex |> List.map(p -> { number = fst(p) | snd(p) }), whole = false })
                }
        }

    /// in_ の後ろ（`walk` か `walk@4`）を (名前, 倍速) に。
    def inOf(rest: String): Result[String, (String, Int32)] =
        match String.splitOn({substr = "@"}, rest) {
            case name :: Nil => Ok((name, 1))
            case name :: n :: Nil =>
                match Int32.fromString(n) {
                    case Some(k) if k >= 2 => Ok((name, k))
                    case _                 => Err("in_${rest} の倍速は 2 以上の整数")
                }
            case _ => Err("in_${rest} の @ は 1 つだけ")
        }

    def rawIn(name: String, speed: Int32): String =
        if (speed == 1) "in_${name}" else "in_${name}@${Int32.toString(speed)}"

    /// frames から区間を切り出す。stride = 描くコマの間隔（等倍の区間。倍速は stride × 倍速）。
    pub def cutOf(frames: List[a], segments: List[Segment], stride: Int32): Cut[a] =
        let slices = segments |> List.map(seg ->
            (seg, frames |> List.drop(seg#startAt) |> List.take(seg#endAt - seg#startAt) |> List.zipWithIndex));
        let played = slices |> List.flatMap(s -> snd(s) |> List.map(snd));
        let painted = slices |> List.flatMap(s -> snd(s)
            |> List.filter(p -> Int32.modulo(fst(p), stride * fst(s)#speed) == 0) |> List.map(snd));
        let heard = slices |> List.flatMap(s -> snd(s)
            |> List.filter(p -> fst(s)#speed == 1 or Int32.modulo(fst(p), fst(s)#speed) == 0)
            |> List.map(p -> (snd(p), fst(s)#speed == 1, fst(s)#number)));
        { played = played, painted = painted, heard = heard }

    /// heard の中で、区間の番号か聞こえる／聞こえないが前と変わる位置（heard の添字）。
    pub def boundariesOf(heard: List[(a, Bool, Int32)]): List[Int32] =
        let keys = heard |> List.map(h -> match h { case (_, audible, number) => (audible, number) });
        List.zip(keys, List.drop(1, keys)) |> List.zipWithIndex
            |> List.filter(p -> fst(snd(p)) != snd(snd(p))) |> List.map(p -> fst(p) + 1)

    /// 標本の位置 → 掛ける値。つなぎ目（標本の位置）の前後 width 個を、つなぎ目で 0 になる三角に。
    // WhyNot: 音の混ぜ（AudioMixdown）の中でやらない — 区間のつなぎ目は動画の切り出しの都合で、ミキサーは区間を知らない。
    pub def fadeGainsOf(boundaries: List[Int32], width: Int32): Map[Int32, Float64] =
        boundaries |> List.foldLeft((acc, b) ->
            List.range(1 - width, width) |> List.foldLeft((m, k) -> {
                let i = b + k;
                let gain = Int32.toFloat64(Int32.abs(k)) / Int32.toFloat64(width);
                if (i < 0) m else Map.insert(i, Float64.min(gain, Map.getWithDefault(i, 1.0, m)), m)
            }, acc), Map.empty())
}
