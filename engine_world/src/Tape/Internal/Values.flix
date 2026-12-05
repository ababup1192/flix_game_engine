// Tape.Internal.Values — tape.json の値の小物（秒・数・問いの値を JSON に・値が変わったフレームだけを残す）。
// 芯（Tape）が欄を組む時にだけ使う。ゲームの src と test から呼ばない。
// WhyNot: 非 pub にしない — Flix では親（Tape）から子の関数を呼ぶには pub が要り、パッケージの中だけで見える pub が無い。
pub mod Tape.Internal.Values {
    use Util.Json.Json

    /// i フレーム目の秒（小数 3 桁に丸める）。
    pub def secondsAt(fps: Float64, i: Int32): Float64 = roundSeconds(Int32.toFloat64(i) / fps)

    /// 秒を小数 3 桁に丸める（芯の欄もトラックも同じ丸め）。
    pub def roundSeconds(seconds: Float64): Float64 = Float64.round(seconds * 1000.0) / 1000.0

    pub def intJson(n: Int32): Json = Json.JNumber(JsonCodec.intToBd(n))

    /// 整数の値は整数（3 → 3）、それ以外は小数 4 桁まで。
    pub def numJson(x: Float64): Json =
        if (Float64.floor(x) == x) Float64.tryToInt32(x) |> Option.map(intJson) |> Option.getWithDefault(Json.JNumber(JsonCodec.floatToBd(x)))
        else Json.JNumber(JsonCodec.floatToBd(Float64.round(x * 10000.0) / 10000.0))

    /// 数は整数なら整数で書く。
    pub def valueJson(v: Flow.Value): Json = match v {
        case Flow.Value.Num(x)  => numJson(x)
        case Flow.Value.Text(s) => Json.JString(s)
        case Flow.Value.Flag(b) => Json.JBool(b)
    }

    /// flow の問いを、World から値を読む関数に。
    pub def probeValue(read: Flow.Probe[w]): w -> Flow.Value = h -> match read {
        case Flow.Probe.Num(f)  => Flow.Value.Num(f(h))
        case Flow.Probe.Text(f) => Flow.Value.Text(f(h))
        case Flow.Probe.Flag(f) => Flow.Value.Flag(f(h))
    }

    /// [秒, 値] の組。
    pub def pairJson(t: Float64, v: Json): Json = Json.JArray(Vector#{ numJson(t), v })

    /// 値が変わったフレームだけ（先頭のフレームは必ず載る）。
    pub def changesOf(values: List[a]): List[(Int32, a)] with Eq[a] =
        let (kept, _) = values |> List.zipWithIndex |> List.foldLeft((acc, pair) -> {
            let (out, prev) = acc;
            let (i, v) = pair;
            if (prev == Some(v)) (out, prev) else ((i, v) :: out, Some(v))
        }, (Nil, None));
        List.reverse(kept)
}
