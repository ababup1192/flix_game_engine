/// 各時間は秒。左右で開始時刻や長さを別々に指定できる。
pub mod Plugin.Blink {
    use fge::{Num}

    pub type alias Timing = { closing = Float64, hold = Float64, opening = Float64 }

    pub def defaults(): Timing = { closing = 0.075, hold = 0.045, opening = 0.120 }

    def ease(t: Float64): Float64 =
        let x = Num.clamp(0.0, 1.0, t);
        x*x*(3.0 - 2.0*x)

    /// 閉じ切った瞬間を 0 秒とする。長さが 0 以下の区間は飛ばす。
    pub def pulse(timing: Timing, t: Float64): Float64 =
        let hold = Float64.max(0.0, timing#hold);
        if (t < 0.0)
            if (timing#closing <= 0.0) 0.0 else ease(1.0 + t / timing#closing)
        else if (t <= hold) 1.0
        else if (timing#opening <= 0.0) 0.0
        else 1.0 - ease((t - hold) / timing#opening)
}
