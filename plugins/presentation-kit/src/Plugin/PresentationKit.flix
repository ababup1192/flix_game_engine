pub mod Plugin.PresentationKit {
    pub type alias Timing = { progress = Float64, arrived = Bool, elapsed = Float64,
        hold = Float64, finish = Float64, locked = Bool }

    pub def zoom(ease: Float64 -> Float64, t: Timing): Option[(Float64, Float64)] =
        if (t#elapsed >= t#finish or (t#progress <= 0.0 and not t#arrived)) None
        else {
            let exit = if (t#locked or t#finish <= t#hold) 0.0 else ease((t#elapsed - t#hold) / (t#finish - t#hold));
            let entry = if (t#arrived) 1.0 else ease(t#progress);
            Some((entry * (1.0 - exit), exit))
        }

    pub def gauge(value: Int32, earned: Int32, threshold: Int32, crossed: Bool, elapsed: Int32, duration: Int32): Int32 =
        let endValue = if (crossed) threshold else value;
        let start = value + (if (crossed) threshold else 0) - earned;
        if (duration <= 0 or elapsed >= duration) endValue
        else if (elapsed <= 0) start else start + (endValue - start) * elapsed / duration

    pub def waitForConfirm(remaining: Int32, rest: Int32, confirm: Bool): Int32 =
        if (remaining <= 0 or (remaining <= rest and confirm)) 0
        else if (remaining <= rest) remaining else remaining - 1
}
